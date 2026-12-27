#!/usr/bin/env bash
# The launch on mainnet, one step at a time. Every step can be repeated: what's done already is skipped.
#
#   ./mainnet/launch.sh build     the contracts and the tool, and whether both are what this release publishes
#   ./mainnet/launch.sh check     the wallet, the chains and the settings. Sends nothing
#   ./mainnet/launch.sh deploy    the contracts on SteemVM, and validator set 1 from the stake at that moment
#   ./mainnet/launch.sh minter    the contracts on BNB Chain. Then published.json is ready for the oracle release
#   ./mainnet/launch.sh verify    the source code on BscScan
#   ./mainnet/launch.sh verify-svm    the source code on evmscan.steemvmscan.com, the SteemVM explorer. Needs no key
#
# Keys come from .deploy-env in the main repository, which git and Docker ignore:
#   Deploy-Key=…   an account that sends nothing else until `minter` is done: the addresses depend on it
#   Etherscan-API=…
# The deployer keeps no rights over the contracts. Records are kept in $LAUNCH_DIR.
set -euo pipefail
export MSYS_NO_PATHCONV=1
HERE=$(cd "$(dirname "$0")" && pwd)
win() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }
REPO=$(win "$(cd "$HERE/../../.." && pwd)")
SRC=$REPO/contracts/evm-bridge
KEYS=${DEPLOY_ENV:-$REPO/.deploy-env}
DIR=$(win "${LAUNCH_DIR:-$HOME/steemvm-bridge-mainnet}")
NODE=${NODE_CONTAINER:-steemvm-rpc} # the container of your own SteemVM node: its 127.0.0.1:8545 is used
IMG=steemblazer/steemvmd:v0.0.9
GOIMG=golang:1.26.12-trixie
FOUNDRY=ghcr.io/foundry-rs/foundry@sha256:043752653d5be351c71709091b3db97c4421c907eb40ea294195e7f532aadf46
mkdir -p "$DIR/std"

# value <name>: one setting of the key file, without quotes, spaces or a Windows line end
VALUE='value() { sed -n "s/^[[:space:]]*\(export \)\{0,1\}$1[[:space:]]*=//p" /keys | tail -1 | tr -d "\"'"'"' \r\n"; }'
[ -s "$KEYS" ] || { [ "${1:-help}" = build ] || { echo "$KEYS is empty: add the keys and save it"; exit 1; }; }

tool() { # the key goes from the file into the container's memory and nowhere else
  cp "$SRC/mainnet/config.json" "$DIR/config.json"
  docker run --rm --network "container:$NODE" --tmpfs /run/key:mode=700 -v "$KEYS:/keys:ro" -v "$DIR:/base" -v "$SRC/out:/out:ro" -v svm-bridge-mainnet-bin:/tool:ro -w / \
    -e DEPLOYER_KEY_FILE=/run/key/k --entrypoint sh $IMG -c "$VALUE"'; umask 077; value Deploy-Key > /run/key/k; [ -s /run/key/k ] || { echo "Deploy-Key is missing"; exit 1; }; exec /tool/bridgetool "$0" /base' "$1"
}

case "${1:-help}" in
build)
  [ -z "$(git -C "$SRC" status --porcelain -- src foundry.toml lib)" ] || { echo "the contracts have changes that aren't committed"; exit 1; }
  (cd "$SRC"; ./forge.sh build >"$DIR/build.log" 2>&1; cp "$REPO/oracle/evmbridge/code.json" "$DIR/code.before"; ./export-abi.sh
    cmp "$DIR/code.before" "$REPO/oracle/evmbridge/code.json" && echo "contracts: the code the oracle release knows")
  docker volume create svm-bridge-mainnet-bin >/dev/null
  docker run --rm -v "$REPO:/src:ro" -w /src -v svm-gomod:/go/pkg/mod -v svm-gobuild:/root/.cache/go-build -v svm-bridge-mainnet-bin:/out $GOIMG go build -buildvcs=false -o /out/bridgetool ./contracts/evm-bridge/tool
  for c in BridgeMinter BridgeVault BridgeProxy WrappedToken SvmBridge{Custody,Fees,Hub,Rpcs,Sets,Tokens,Votes}; do
    (cd "$SRC"; ./forge.sh verify-contract --show-standard-json-input 0x0000000000000000000000000000000000000001 "src/$c.sol:$c") | sed -n '/^{/,$p' > "$DIR/std/$c.json"
  done
  echo "ready" ;;
check) tool check ;;
deploy|minter) tool "$1"; ls -la "$DIR"/deploy.json ;;
verify)
  docker run --rm -v "$KEYS:/keys:ro" -v "$DIR:/base:ro" -v "$SRC/out:/out:ro" -v "$SRC/mainnet/verify.js:/verify.js:ro" --entrypoint sh node:24-alpine -c "$VALUE"'
    ETHERSCAN_API_KEY=$(value Etherscan-API) exec node /verify.js 56 /base/deploy.json /base/config.json /base/std /out https://bsc-dataseed.bnbchain.org' ;;
verify-svm)
  docker run --rm --network "container:$NODE" -v "$DIR:/base:ro" -v "$SRC/out:/out:ro" -v "$SRC/mainnet/verify-svm.js:/verify.js:ro" node:24-alpine \
    node /verify.js /base/deploy.json /base/config.json /base/std /out http://127.0.0.1:8545 ${2:+"$2"} ;;
*) sed -n '2,15p' "$0" ;;
esac
