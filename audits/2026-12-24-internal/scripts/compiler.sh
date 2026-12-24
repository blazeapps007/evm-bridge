#!/usr/bin/env bash
# The whole test suite with four compiler settings, plus sizes, storage layouts and coverage. compiler.sh <real|noopt|new|newnoopt|cov|covir>
S=/repo/contracts/evm-bridge/audits/2026-12-24-internal; R=$S/raw; k=$1
case $k in noopt|cov|newnoopt) export FAST=1;; esac
. $S/scripts/setup-work.sh /c-$k
rm -f test/audit/Formal.t.sol test/audit/Halmos.t.sol # proofs hold no forge tests
case $k in new*) sed -i 's/solc_version = "0.8.28"/solc_version = "0.8.39"/' foundry.toml;; esac
clean() { grep -vE "^note|^  *-->|^ *\||help:|^[0-9 ]* \||^warning|^ *$"; }
case $k in
# Two tests need the published code or the build folder, which a coverage run hasn't got; forge prints no table when a test fails.
cov) timeout 1500 forge coverage --no-match-test "publishedCode|noNameTwice" --report summary 2>&1 | grep -E "^\| |tests passed|^Error|FAIL" > $R/coverage.txt
  timeout 1500 forge coverage --no-match-test "publishedCode|noNameTwice" --report lcov > /dev/null 2>&1 # what no test reaches:
  awk -F'[:,]' '/^SF/{f=$2} /^DA/&&$3==0{print f":"$2" line"} /^BRDA/&&($5==0||$5=="-"){print f":"$2" branch "$4}' lcov.info | grep ^src > $R/coverage-missing.txt; exit;;
covir) timeout 1500 forge coverage --ir-minimum --report summary 2>&1 | clean | tail -60 > $R/coverage-ir-minimum.txt; exit;;
esac
{ grep -E "solc|optim|via_ir|evm" foundry.toml; forge build --sizes 2>&1 | grep -E '^\| (Contract|Bridge|SvmBridge|Wrapped)|^Error|^Compiler' ; } > $R/build-$k.txt
bash check-storage.sh > $R/storage-$k.txt 2>&1
for n in out/SvmBridge*.sol/*.json out/Bridge*.sol/*.json; do jq -r --arg n "$(basename $n .json)" '.storageLayout.storage[]? | "\($n) \(.slot)/\(.offset) \(.label) \(.type)"' $n; done | sed -E 's/\)[0-9]+/)/g' | sort > $R/layout-$k.txt
timeout 2400 forge test 2>&1 | clean > $R/forge-$k.txt
