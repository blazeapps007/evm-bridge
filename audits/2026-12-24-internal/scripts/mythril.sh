#!/usr/bin/env bash
# Mythril on the runtime code of the contracts it can cope with, compiled by forge with the real settings. mythril.sh <dir with out/> <seconds each>
R=/repo/contracts/evm-bridge/audits/2026-12-24-internal/raw; o=$R/mythril.txt; : > $o; export HOME=/tmp/mh; mkdir -p $HOME/.mythril
for c in BridgeProxy BridgeVault SvmBridgeFees SvmBridgeRpcs WrappedToken SvmBridgeCustody; do
  jq -r .deployedBytecode.object $1/$c.json | sed 's/^0x//' > /tmp/$c.bin
  echo "=== $c ($(( $(wc -c < /tmp/$c.bin) / 2 )) bytes)" >> $o; s=$(date +%s)
  timeout -k 5 $(( $2 + 90 )) /opt/myth/bin/myth analyze --bin-runtime -f /tmp/$c.bin --no-onchain-data --execution-timeout $2 -t 2 --solver-timeout 10000 --parallel-solving >> $o 2>&1
  echo "exit $? after $(( $(date +%s) - s )) s" >> $o
done
