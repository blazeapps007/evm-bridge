#!/usr/bin/env bash
# Mainnet launch rehearsal: a copy of today's mainnet state with 13 validators at today's stakes, the settings of
# ../../mainnet/config.json and a local copy of BNB Chain (chain ID 56). Nothing connects to SteemVM's network, and no
# transaction leaves this computer. Keys live in $BASE, outside the repo.
#
# In the order of the launch: build, create, up, bnb, tool deploy, tool minter, image, oracles 1 2 3 … The oracles get no
# bridge settings: the image knows the hub, as a release does.
#
#   ./rehearsal.sh build            the testnet node and the tool
#   ./rehearsal.sh create           keys, compose file and chain, from the volume svm-rehearsal-snapshot (../snapshot.sh)
#   ./rehearsal.sh bnb              the local copy of BNB Chain, with Chainlink's price feed
#   ./rehearsal.sh up               the nodes
#   ./rehearsal.sh tool <command>…  the deployment tool
#   ./rehearsal.sh image            the oracle image from this source, with published.json of the contracts just deployed
#   ./rehearsal.sh oracles <n>…     (re)start oracles
#   ./rehearsal.sh cli <n> …        an operator command in oracle n, as validators run it
#   ./rehearsal.sh dc …             docker compose
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "$0")" && pwd)
win() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
REPO=$(win "$(cd "$HERE/../../../.." && pwd)")
BASE=$(win "${REHEARSAL_DIR:-$HOME/steemvm-bridge-rehearsal}")
OUT=$(win "${REHEARSAL_OUT:-$REPO/contracts/evm-bridge/out}") # the compiled contracts
NODES=13
CHAIN=SteemVM-Testnet-81631
IMG=steemblazer/steemvmd:v0.0.9
ORACLE=${REHEARSAL_ORACLE:-svm-rehearsal-oracle:local} # `image` makes it; or a published one
FOUNDRY=ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46
GOIMG=golang:1.26.12-trixie
BNB_RPC=${BNB_RPC:-https://bsc-rpc.publicnode.com}
P=svm-rehearsal
dc() { docker compose -p $P -f "$BASE/docker-compose.yml" "$@"; }
box() { docker run --rm -v $P-bin:/bin-testnet:ro "$@"; }

case "${1:-help}" in
build)
  docker volume create $P-bin >/dev/null
  docker run --rm -v "$REPO:/src:ro" -w /src -v svm-gomod:/go/pkg/mod -v svm-gobuild:/root/.cache/go-build -v $P-bin:/out $GOIMG sh -c '
    go build -buildvcs=false -tags bridgetestnet -ldflags "-X github.com/cosmos/cosmos-sdk/version.Name=steemvm -X github.com/cosmos/cosmos-sdk/version.AppName=steemvmd -X github.com/cosmos/cosmos-sdk/version.Version=0.0.9-bridge-testnet" -o /out/steemvmd ./cmd/steemvmd &
    go build -buildvcs=false -o /out/bridgetool ./contracts/evm-bridge/tool & wait; ls -la /out' ;;
create)
  mkdir -p "$BASE"
  # The launch settings, with what only a test network needs.
  node -e '
    const fs = require("fs"), c = JSON.parse(fs.readFileSync(process.argv[1]));
    Object.assign(c, { mainnet: false, local_rpc: "http://node1:8545", remote_rpc: "http://bnb-a:8545", contracts: "/out",
      gifts: [{ token: "0x6103286f7e807a9E582EDB35c503D0ee7851DE58", from: "0x424194011f1b0a5e953d5aba7b32408fd092f9b7", amount: "10000000" }],
      stakes: ["32347.612","30316.2","15598.257","15192.54","12098.9128","12098.8787","7098.9398","5100.29","2499.993","1500","635","635","634.7142"] });
    fs.writeFileSync(process.argv[2], JSON.stringify(c, null, 2));' "$REPO/contracts/evm-bridge/mainnet/config.json" "$BASE/config.json"
  [ -f "$BASE/deployer.env" ] || docker run --rm --entrypoint sh $FOUNDRY -c 'cast wallet new | sed -n "s/^Private key: */TESTNET_DEPLOYER_KEY=/p"' > "$BASE/deployer.env"
  [ -f "$BASE/keys.json" ] || box --env-file "$BASE/deployer.env" -v "$BASE:/base" --entrypoint /bin-testnet/bridgetool $IMG keys /base
  for n in $(seq $NODES); do mkdir -p "$BASE/state$n"; sed -i '/^ORACLE_BRIDGE_KEY=/d' "$BASE/oracle$n.env"; touch "$BASE/extra$n.env"; done # each oracle makes its bridge key itself
  touch "$BASE/bridge.env"
  { cat <<Y
services:
  prices: { image: "busybox:1.37", command: ["httpd","-f","-p","8080","-h","/www"], volumes: ["$BASE/prices:/www:ro"] }
  bnb:
    image: $FOUNDRY
    user: root
    # The loop holds the gas price at BNB Chain's 0.05 gwei.
    entrypoint: ["sh","-c","anvil --host 0.0.0.0 --chain-id 56 --block-time 1 --slots-in-an-epoch 2 --number 141499470 --disable-min-priority-fee & while sleep 0.4; do cast rpc anvil_setNextBlockBaseFeePerGas 50000000 >/dev/null 2>&1; done"]
    networks: { default: { aliases: [bnb-a, bnb-b] } }
    ports: ["127.0.0.1:29546:8545"]
Y
  for n in $(seq $NODES); do cat <<Y
  node$n:
    image: $IMG
    entrypoint: ["/bin-testnet/steemvmd","start","--home","/root/.steemvm"]
    restart: unless-stopped
    volumes: ["$P-bin:/bin-testnet:ro","node$n:/root/.steemvm"]
    logging: { driver: json-file, options: { max-size: 20m, max-file: "1" } }
$([ $n != 1 ] || echo '    ports: ["127.0.0.1:29545:8545","127.0.0.1:29657:26657"]')
  oracle$n:
    image: $ORACLE
    restart: unless-stopped
    env_file: ["$BASE/oracle$n.env","$BASE/common.env","$BASE/bridge.env","$BASE/extra$n.env"]
    volumes: ["$BASE/state$n:/oracle-data"]
    logging: { driver: json-file, options: { max-size: 20m, max-file: "1" } }
Y
  done
  echo "volumes:"; echo "  $P-bin: { external: true }"; for n in $(seq $NODES); do echo "  node$n:"; done; } > "$BASE/docker-compose.yml"
  dc create $(for n in $(seq $NODES); do echo node$n; done) >/dev/null
  sed -n "/<<'I'$/,/^I$/p" "$HERE/../testnet.sh" | sed '1d;$d' > "$BASE/init.sh"
  docker run --rm -v $P-snapshot:/snap:ro -v ${P}_node1:/h -v "$BASE:/base:ro" --entrypoint sh $IMG /base/init.sh 1 /snap
  docker rm -f $P-boot >/dev/null 2>&1 || true
  docker run -d --name $P-boot -v $P-bin:/bin-testnet:ro -v ${P}_node1:/root/.steemvm -v "$BASE:/base:ro" --entrypoint /bin-testnet/steemvmd $IMG \
    in-place-testnet $CHAIN "$(cat "$BASE/valoper1")" --testnet-plan /base/plan.json --skip-confirmation --mempool.max-txs -1 --home /root/.steemvm >/dev/null
  last=""
  for _ in $(seq 8); do
    sleep 4
    docker inspect -f '{{.State.Running}}' $P-boot | grep -q true || { docker logs --tail 40 $P-boot; exit 1; }
    now=$(docker exec $P-boot sh -c "curl -fsS localhost:26657/status | jq -r .result.sync_info.latest_block_height" 2>/dev/null || true)
    [ -z "$now" ] || { echo "height $now"; [ "$now" != "$last" ] || [ "$now" = 0 ] || break; last=$now; }
    sleep 5
  done
  docker stop -t 30 $P-boot >/dev/null; docker rm $P-boot >/dev/null
  for n in $(seq 2 $NODES); do docker run --rm -v ${P}_node1:/first:ro -v ${P}_node$n:/h -v "$BASE:/base:ro" --entrypoint sh $IMG /base/init.sh $n /first & done; wait
  for n in $(seq $NODES); do box -v ${P}_node$n:/h --entrypoint /bin-testnet/bridgetool $IMG rename /h & done; wait ;;
bnb)
  dc up -d bnb; sleep 3
  docker run --rm --network ${P}_default -v "$REPO/contracts/evm-bridge/testnet/rehearsal:/s:ro" --entrypoint sh $FOUNDRY /s/seed-bnb.sh "$BNB_RPC" http://bnb-a:8545
  docker run --rm --network ${P}_default --env-file "$BASE/deployer.env" --entrypoint sh $FOUNDRY -c \
    'cast rpc --rpc-url http://bnb-a:8545 anvil_setBalance "$(cast wallet address "$TESTNET_DEPLOYER_KEY")" 0x2386f26fc10000' ;; # 0.01 BNB
give) # <0x address>: 5,000 USDC, minted by its owner on the copy, and 3 WBNB with 0.05 BNB for gas
  docker run --rm --network ${P}_default --entrypoint sh $FOUNDRY -ec '
    export ETH_RPC_URL=http://bnb-a:8545; U=$1 USDC=0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d WBNB=0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c
    O=$(cast call $USDC "getOwner()(address)")
    for x in $O $U; do cast rpc anvil_impersonateAccount $x; cast rpc anvil_setBalance $x 0x2a5a058fc295ed0000; done >/dev/null
    cast send --unlocked --from $O $USDC "mint(uint256)" 5000000000000000000000 >/dev/null
    cast send --unlocked --from $O $USDC "transfer(address,uint256)" $U 5000000000000000000000 >/dev/null
    cast send --unlocked --from $U $WBNB "deposit()" --value 3ether >/dev/null
    cast rpc anvil_setBalance $U 0xb1a2bc2ec50000 >/dev/null
    cast call $USDC "balanceOf(address)(uint256)" $U; cast call $WBNB "balanceOf(address)(uint256)" $U' sh "$2" ;;
up) dc up -d prices $(for n in $(seq $NODES); do echo node$n; done) ;;
tool)
  shift; cmd=$1; shift
  box --name $P-tool-$$ --network ${P}_default --env-file "$BASE/deployer.env" -v "$BASE:/base" -v "$OUT:/out:ro" --entrypoint /bin-testnet/bridgetool $IMG "$cmd" /base "$@" ;;
image)
  mkdir -p "$BASE/image"
  echo '{"Replace":{"/src/oracle/evmbridge/published.json":"/base/published.json"}}' > "$BASE/image/overlay.json"
  docker run --rm -v "$REPO:/src:ro" -w /src -v "$BASE:/base" -v svm-gomod:/go/pkg/mod -v svm-gobuild:/root/.cache/go-build $GOIMG \
    go build -buildvcs=false -overlay /base/image/overlay.json -o /base/image/steem-oracle-go ./oracle/go
  printf 'FROM debian:trixie-slim\nRUN apt-get update && apt-get install -y --no-install-recommends ca-certificates\nCOPY steem-oracle-go /usr/local/bin/\nENTRYPOINT ["steem-oracle-go"]\n' |
    docker build -q -t $ORACLE -f - "$BASE/image" ;;
oracles) shift; dc up -d --force-recreate --no-deps $(for n in "$@"; do echo oracle$n; done) ;;
cli) n=$2; shift 2; dc exec -T oracle$n steem-oracle-go bridge "$@" ;;
dc) shift; dc "$@" ;;
*) sed -n '2,20p' "$0" ;;
esac
