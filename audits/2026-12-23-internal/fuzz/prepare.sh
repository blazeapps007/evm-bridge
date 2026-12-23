#!/usr/bin/env bash
# Copies the contracts into src/gen for the harness, optionally with one bug injected.
#   ./prepare.sh                 the real contracts
#   ./prepare.sh mutants/01-*.sh with that bug
# One change is always made: Echidna has no cheatcode for the chain ID, and both chains live in one EVM, so
# BridgeMinter reads the constant 56 where the original reads block.chainid (two places). Nothing else differs.
set -euo pipefail
cd "$(dirname "$0")"
rm -rf src/gen
mkdir -p src/gen
cp -r ../../../src/. src/gen/
[ "$(grep -c 'block\.chainid' src/gen/BridgeMinter.sol)" = 2 ]
sed -i 's/block\.chainid/uint256(56)/' src/gen/BridgeMinter.sol
if [ $# -gt 0 ]; then
  cp -r src/gen /tmp/before.$$
  (cd src/gen && bash "../../$1")
  diff -r /tmp/before.$$ src/gen && { echo "the mutant changed nothing" >&2; exit 1; } || true
  rm -rf /tmp/before.$$
fi
# One build for all tools; they read out/build-info and don't compile again.
rm -rf out/build-info
forge build --build-info --skip test --force
