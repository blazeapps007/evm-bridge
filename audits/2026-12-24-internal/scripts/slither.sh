#!/usr/bin/env bash
# Every Slither detector, the auditor printers, the proxy checks and the ERC checks. Works on a copy in the container.
R=/repo/contracts/evm-bridge/audits/2026-12-24-internal/raw; W=/sl/contracts/evm-bridge
mkdir -p $W && cd /repo/contracts/evm-bridge && cp -r src lib foundry.toml $W/ && cd $W
F="lib/openzeppelin|lib/forge-std|test/"
slither --version > $R/slither-version.txt
slither . --filter-paths "$F" --json $R/slither.json > $R/slither.txt 2>&1
slither . --filter-paths "$F" --checklist > $R/slither-checklist.md 2>/dev/null
for p in human-summary vars-and-auth entry-points modifiers inheritance variable-order contract-summary require function-id; do
  slither . --filter-paths "lib/openzeppelin|lib/forge-std" --print $p > $R/slither-print-$p.txt 2>&1
done
slither-check-erc . WrappedToken --erc ERC20 > $R/slither-check-erc20.txt 2>&1
slither-check-erc . WrappedToken --erc ERC2612 > $R/slither-check-erc2612.txt 2>&1
: > $R/slither-check-upgradeability.txt
for c in SvmBridgeHub SvmBridgeCustody SvmBridgeVotes SvmBridgeSets SvmBridgeRpcs SvmBridgeTokens SvmBridgeFees BridgeMinter BridgeVault; do
  echo "=== $c behind BridgeProxy" >> $R/slither-check-upgradeability.txt
  slither-check-upgradeability . $c --proxy-name BridgeProxy >> $R/slither-check-upgradeability.txt 2>&1
done
echo done > $R/slither-done.txt
