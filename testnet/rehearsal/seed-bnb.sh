#!/bin/sh
# Runs INSIDE the Foundry image. Copies three real contracts from BNB Chain to the local chain, each with its code and the
# storage these reads need: Chainlink's BNB/USD feed, USDC and WBNB. So the oracles and the bridge work with the real ones.
# Reads only on BNB Chain.
set -eu
FROM=$1 TO=$2
copy() { # <address> <call data>...
  A=$1; shift
  for data in "$@"; do
    cast rpc --rpc-url "$FROM" eth_createAccessList "{\"to\":\"$A\",\"data\":\"$data\"}" latest
  done | tr ',' '\n' | grep -oE '"0x[0-9a-fA-F]{64}"|"address":"0x[0-9a-fA-F]{40}"' | tr -d '"' > /tmp/list || true
  at=$A
  { echo "address:$A"; cat /tmp/list; } | while read -r x; do
    case "$x" in
    address:*) at=${x#address:}; : > /tmp/code
      for _ in 1 2 3 4 5; do # a free node sometimes answers "no code"
        cast code --rpc-url "$FROM" "$at" > /tmp/code || true
        [ "$(wc -c < /tmp/code)" -le 4 ] || break; sleep 1
      done
      [ "$(wc -c < /tmp/code)" -gt 4 ] || { echo "no code for $at from $FROM"; exit 1; }
      cast rpc --rpc-url "$TO" anvil_setCode "$at" "$(cat /tmp/code)" >/dev/null; echo "code of $at: $(($(wc -c < /tmp/code) / 2)) bytes" ;;
    *) cast rpc --rpc-url "$TO" anvil_setStorageAt "$at" "$x" "$(cast storage --rpc-url "$FROM" "$at" "$x")" >/dev/null ;;
    esac
  done
}
F=0x0567F2323251f0Aab15c8dFb1967E4e8A7D42aeE
copy "$(cast call --rpc-url "$FROM" $F 'aggregator()(address)')"
copy $F 0xfeaf968c 0x313ce567 # latestRoundData(), decimals()
echo "BNB/USD on the copy:"; cast call --rpc-url "$TO" $F 'latestRoundData()(uint80,int256,uint256,uint256,uint80)'
for T in 0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c; do
  copy $T 0x06fdde03 0x95d89b41 0x313ce567 0x18160ddd 0x893d20e8 # name, symbol, decimals, totalSupply, getOwner
  echo "$(cast call --rpc-url "$TO" $T 'symbol()(string)'): $(cast call --rpc-url "$TO" $T 'decimals()(uint8)') decimals"
done
