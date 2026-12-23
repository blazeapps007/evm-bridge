#!/usr/bin/env bash
# Proves that the properties catch bugs: injects one bug at a time and runs a fuzzer until a property fails.
#   ./mutants.sh medusa 300                             every mutant, at most 300 seconds each
#   ./mutants.sh echidna 300 mutants/01-*.sh ...
# Uses BridgeFuzzKnown, which has no failures on the real contracts. Works on a copy, so src/gen stays as it is.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool=$1 seconds=$2
shift 2
[ $# -gt 0 ] || set -- "$here"/mutants/*.sh
mkdir -p "$here/corpus"
for m in "$@"; do
  name=$(basename "$m" .sh)
  work=$here/../fuzz-$name
  mkdir -p "$work"
  cp -r "$here"/{foundry.toml,prepare.sh,run.sh,echidna.yaml,medusa.json,src,mutants} "$work/"
  cd "$work"
  # Compile only what is run.
  : >src/BridgeFuzzReach.sol
  sed -i 's/^contract BridgeFuzz is/abstract contract BridgeFuzz is/' src/BridgeFuzz.sol
  sed -i 's/"stopOnFailedTest": false/"stopOnFailedTest": true/; s/"shrinkLimit": 3000/"shrinkLimit": 100/' medusa.json
  sed -i 's/^shrinkLimit: .*/shrinkLimit: 100/; /BridgeFuzz\.\|BridgeFuzzReach\./d' echidna.yaml
  sed -i 's/prefix=all_/prefix=echidna_/' run.sh # one by one, so that the result names the property
  if ./prepare.sh "mutants/$name.sh" >build.log 2>&1; then
    fresh=$tool-$(date +%s)
    CORPUS=$fresh ./run.sh "$tool" BridgeFuzzKnown "$seconds" >/dev/null 2>&1
    log=corpus/$fresh/log.txt
    # A bug only counts as caught if a named property failed after real calls; a run that didn't start is not a catch.
    hit=$(grep -E 'FAILED|: failed|falsified' "$log" | grep -oE 'echidna_[a-z0-9_]+' | sort -u | tr '\n' ' ')
    if [ "$tool" = medusa ]; then
      # The counter is only printed every 3 seconds, so the length of the first failing sequences is given too.
      took="$(grep -oE 'calls: +[0-9]+' "$log" | tail -1 | tr -s ' '), found by sequences of $(grep -oE 'with [0-9]+ call' "$log" |
        grep -oE '[0-9]+' | tr '\n' ' ')calls"
    else
      # Echidna's final "Total calls" goes back to 0 once it only shrinks, so take the highest count it showed.
      took="calls: $(grep -oE 'fuzzing: [0-9]+' "$log" | awk '{print $2}' | sort -n | tail -1)"
    fi
    if [ -n "$hit" ]; then verdict=CAUGHT
    elif grep -qE 'PASSED|passing' "$log"; then verdict='NOT CAUGHT'
    else verdict='RUN FAILED'; fi
    echo "$name | $verdict | $hit | $took" | tee -a "$here/corpus/mutants-$tool.txt"
    cp "$log" "$here/corpus/mutant-$tool-$name.log"
  else
    echo "$name | DOES NOT BUILD" | tee -a "$here/corpus/mutants-$tool.txt"
    tail -20 build.log
  fi
  cd "$here"
done
