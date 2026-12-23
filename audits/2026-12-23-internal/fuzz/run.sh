#!/usr/bin/env bash
# Runs one fuzzer on the harness, inside a container that has forge, crytic-compile, echidna and medusa.
#   ./run.sh echidna [contract] [seconds]
#   SEED=1234 CALLS=50000 ./run.sh echidna [contract]    Echidna takes a seed only with a number of calls
#   ./run.sh medusa  [contract] [seconds]
# contract: BridgeFuzz (default), BridgeFuzzKnown or BridgeFuzzReach. Corpus, coverage and log go to corpus/<tool>-<contract>.
# Call ./prepare.sh first. BridgeFuzzKnown is checked with one combined property (`all_…`), the others one by one.
set -euo pipefail
cd "$(dirname "$0")"
tool=$1 contract=${2:-BridgeFuzz} seconds=${3:-1500}
prefix=echidna_
[ "$contract" = BridgeFuzzKnown ] && prefix=all_
shrink=
# Only the claims, hardly shrunk: they are all supposed to break, and shrinking takes the time away from fuzzing.
[ "$contract" = BridgeFuzzReach ] && prefix=echidna_never_ && shrink=20
name=${CORPUS:-$tool-$contract}
work=/tmp/corpus-$name # a container's own disk is much faster than a mounted folder
rm -rf "$work"
mkdir -p corpus "$work"
[ -d "corpus/$name" ] && cp -r "corpus/$name/." "$work/"
if [ "$tool" = echidna ]; then
  limit=(--timeout "$seconds")
  [ -n "${SEED:-}" ] && limit=(--seed "$SEED" --test-limit "${CALLS:?set CALLS with SEED}")
  drop=${SEED:+timeout} # the configuration sets one too
  sed "s/^prefix: .*/prefix: $prefix/${shrink:+; s/^shrinkLimit: .*/shrinkLimit: $shrink/}; /^${drop:-none}:/d" echidna.yaml >/tmp/echidna.yaml
  echidna . --contract "$contract" --config /tmp/echidna.yaml "${limit[@]}" --corpus-dir "$work" --format text >"$work/log.txt" 2>&1 || true
else
  sed "s/\"echidna_\"/\"$prefix\"/${shrink:+; s/\"shrinkLimit\": [0-9]*/\"shrinkLimit\": $shrink/}; s#\"exportDirectory\": \"\"#\"exportDirectory\": \"crytic-export/$name\"#" medusa.json >"medusa-run-$name.json"
  medusa fuzz --config "medusa-run-$name.json" --target-contracts "$contract" --timeout "$seconds" --corpus-dir "$work" \
    >"$work/log.txt" 2>&1 || true
fi
mkdir -p "corpus/$name"
cp -r "$work/." "corpus/$name/"
# Echidna's last "Total calls" falls back to 0 when it ends while shrinking; the highest count is the real one.
[ "$tool" = echidna ] && echo "Calls: $(grep -oE 'fuzzing: [0-9]+' "$work/log.txt" | awk '{print $2}' | sort -n | tail -1)"
[ "$tool" = medusa ] && grep -oE 'elapsed: +[0-9hms]+, calls: +[0-9]+' "$work/log.txt" | tail -1
grep -E 'FAILED|PASSED|: (passing|failed)|Unique|Seed:|Corpus size|Test summary' "$work/log.txt" || {
  echo "$tool did not start:" >&2
  tail -20 "$work/log.txt" >&2
  exit 1
}
