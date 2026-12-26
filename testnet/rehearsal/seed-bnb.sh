#!/bin/sh
# Runs INSIDE the Foundry image. Copies Chainlink's BNB/USD feed (code, and the storage a price needs) from BNB Chain to
# the local chain, so the oracles read the real contract. Reads only on BNB Chain.
set -eu
FROM=$1 TO=$2
F=0x0567F2323251f0Aab15c8dFb1967E4e8A7D42aeE
A=$(cast call --rpc-url "$FROM" $F 'aggregator()(address)')
for data in 0xfeaf968c 0x313ce567; do # latestRoundData(), decimals()
  cast rpc --rpc-url "$FROM" eth_createAccessList "{\"to\":\"$F\",\"data\":\"$data\"}" latest
done | tr ',' '\n' | grep -oE '"0x[0-9a-fA-F]{64}"|"address":"0x[0-9a-fA-F]{40}"' | tr -d '"' > /tmp/list || true
at=""
{ echo "address:$F"; echo "address:$A"; cat /tmp/list; } | while read -r x; do
  case "$x" in
  address:*) at=${x#address:}; cast code --rpc-url "$FROM" "$at" > /tmp/code
    cast rpc --rpc-url "$TO" anvil_setCode "$at" "$(cat /tmp/code)" >/dev/null; echo "code of $at: $(($(wc -c < /tmp/code) / 2)) bytes" ;;
  *) cast rpc --rpc-url "$TO" anvil_setStorageAt "$at" "$x" "$(cast storage --rpc-url "$FROM" "$at" "$x")" >/dev/null ;;
  esac
done
echo "BNB/USD on the copy:"; cast call --rpc-url "$TO" $F 'latestRoundData()(uint80,int256,uint256,uint256,uint80)'
