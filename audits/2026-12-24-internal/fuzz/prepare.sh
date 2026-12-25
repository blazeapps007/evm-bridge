#!/usr/bin/env bash
# Copies the contracts into src/gen for the harness, optionally with one bug injected.
#   ./prepare.sh                 the real contracts
#   ./prepare.sh mutants/01-*.sh with that bug
#   FAST=1 ./prepare.sh ...      without optimizer: seconds instead of many minutes. For mutants and quick tries only
# Two changes are always made. Echidna has no cheatcode for the chain ID, and both chains live in one EVM, so
# BridgeMinter reads the constant 56 where the original reads block.chainid (three places). And the waits
# are the ones of the main chains (isMainnet), or a validator set signed by two thirds would wait 30 minutes instead of 28 days.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf src/gen
mkdir -p src/gen
cp -r ../../../src/. src/gen/
[ "$(grep -c 'block\.chainid' src/gen/BridgeMinter.sol)" = 3 ]
sed -i 's/block\.chainid/uint256(56)/' src/gen/BridgeMinter.sol
grep -q 'return block.chainid == 81630 || block.chainid == 56;' src/gen/lib/BridgeTypes.sol
sed -i 's/return block.chainid == 81630 || block.chainid == 56;/return true;/; s/function isMainnet() internal view/function isMainnet() internal pure/' src/gen/lib/BridgeTypes.sol
if [ $# -gt 0 ]; then
  cp -r src/gen /tmp/before.$$
  (cd src/gen && bash "../../$1")
  diff -r /tmp/before.$$ src/gen && { echo "the mutant changed nothing" >&2; exit 1; } || true
  rm -rf /tmp/before.$$
fi
# One build for all tools; they read out/build-info and don't compile again.
rm -rf out/build-info
[ -n "${FAST:-}" ] && export FOUNDRY_VIA_IR=false FOUNDRY_OPTIMIZER=false
forge build --build-info --skip test --force
