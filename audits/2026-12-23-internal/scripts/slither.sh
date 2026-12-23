#!/usr/bin/env bash
# Every Slither detector and the auditor printers. Works on a copy, so out/ of the repo isn't touched.
R=/repo/audit/raw; W=/w/contracts/evm-bridge
mkdir -p $W && cd /repo/contracts/evm-bridge && cp -r src lib foundry.toml $W/ && cd $W
slither --version > $R/slither-version.txt
slither . --filter-paths "lib/openzeppelin|lib/forge-std|test/" --json $R/slither.json > $R/slither.txt 2>&1
slither . --filter-paths "lib/openzeppelin|lib/forge-std|test/" --checklist > $R/slither-checklist.md 2>$R/slither-checklist.err
for p in human-summary vars-and-auth function-summary entry-points modifiers inheritance variable-order contract-summary require; do
  slither . --filter-paths "lib/openzeppelin|lib/forge-std" --print $p > $R/slither-print-$p.txt 2>&1
done
slither-check-erc . WrappedToken --erc ERC20 > $R/slither-check-erc20.txt 2>&1
slither-check-erc . WrappedToken --erc ERC2612 > $R/slither-check-erc2612.txt 2>&1
echo done
