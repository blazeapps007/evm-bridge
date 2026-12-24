#!/usr/bin/env bash
# Mutation testing in a container with forge and python3. Usage, from contracts/evm-bridge:
#   audits/2026-12-24-internal/scripts/mutation.sh <image> [workers]
# Fast pass over all mutants, then the survivors again with every test compiled against the mutant.
set -euo pipefail
cd "$(dirname "$0")/../../.."
ROOT="$(cd ../.. && (pwd -W 2>/dev/null || pwd))"
MSYS_NO_PATHCONV=1 exec docker run --rm -v "$ROOT:/repo:ro" -v "$ROOT/contracts/evm-bridge/audits/2026-12-24-internal/raw:/raw" --entrypoint bash "$1" -c '
set -e; S=/repo/contracts/evm-bridge/audits/2026-12-24-internal/scripts
mkdir -p /w/contracts /w/oracle; cp -r /repo/contracts/evm-bridge /w/contracts/; cp -r /repo/oracle/evmbridge /w/oracle/
rm -f /w/contracts/evm-bridge/test/audit/{Missing,Retest}.t.sol # written after this run, for what it found
python3 $S/prepare.py
python3 $S/mutate.py run /raw/mutants-fast.jsonl '"${2:-4}"' - - /f
python3 $S/mutate.py survivors /raw/mutants-fast.jsonl /tmp/ids.json
python3 $S/mutate.py run /raw/mutants-slow.jsonl '"${2:-4}"' /tmp/ids.json - /w'
