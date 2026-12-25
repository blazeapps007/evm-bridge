#!/usr/bin/env bash
# Proves that the properties catch bugs: injects one bug at a time and runs a fuzzer until a property fails.
#   ./mutants.sh medusa 300                             every mutant, at most 300 seconds each
#   ./mutants.sh echidna 300 mutants/01-*.sh ...
# Works on copies next to this folder (../fuzz-<mutant>, delete them afterwards), so src/gen stays as it is. Mutants are
# built without the optimizer, which takes seconds instead of many minutes each; REAL=1 uses the contracts' own settings.
# Results: corpus/mutants-<tool>.txt.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tool=$1 seconds=$2
shift 2
[ $# -gt 0 ] || set -- "$here"/mutants/*.sh
mkdir -p "$here/corpus"
fast=1
[ -n "${REAL:-}" ] && fast=
for m in "$@"; do
  name=$(basename "$m" .sh)
  work=$here/../fuzz-$name
  mkdir -p "$work"
  cp -r "$here"/{foundry.toml,prepare.sh,run.sh,echidna.yaml,medusa.json,src,mutants} "$work/"
  cd "$work"
  : >src/BridgeFuzzReach.sol # compile only what is run
  sed -i 's/"stopOnFailedTest": false/"stopOnFailedTest": true/; s/"shrinkLimit": 3000/"shrinkLimit": 100/;
    s/"coverageFormats": .*/"coverageFormats": [],/' medusa.json
  sed -i 's/^shrinkLimit: .*/shrinkLimit: 100/; s/^coverageFormats: .*/coverageFormats: []/; /BridgeFuzzReach\./d' echidna.yaml
  if FAST=$fast ./prepare.sh "mutants/$name.sh" >build.log 2>&1; then
    run=$tool-$(date +%s)
    log=corpus/$run/log.txt
    CORPUS=$run CORPUS_DIR=corpus timeout $((seconds + 600)) ./run.sh "$tool" BridgeFuzz "$seconds" >/dev/null 2>&1
    # The shortest failing sequence once more in Foundry, to name the rule and the step. A run that didn't start is not a catch.
    hit=$(cd "$here" && ./replay.sh "$work/$log" "$work" 2>/dev/null | grep BROKE | sed -E 's/ *BROKE (.*) \/ code \/ at step ([0-9]+) ([0-9]+)/\1 (code \2, step \3)/' | paste -sd ' ')
    if [ "$tool" = medusa ]; then calls=$(grep -oE 'calls: +[0-9]+' "$log" | awk '{print $2}' | sort -n | tail -1)
    # Echidna's final "Total calls" goes back to 0 once it only shrinks, so take the highest count it showed.
    else calls=$(grep -oE 'fuzzing: [0-9]+' "$log" | awk '{print $2}' | sort -n | tail -1); fi
    if grep -qE '\[FAILED\]|: +failed!' "$log"; then verdict=CAUGHT
    elif grep -qE 'PASSED|passing' "$log"; then verdict='NOT CAUGHT'
    else verdict='RUN FAILED'; fi
    echo "$name | $verdict | $hit | $calls calls" | tee -a "$here/corpus/mutants-$tool.txt"
    cp "$log" "$here/corpus/mutant-$tool-$name.log"
  else
    echo "$name | DOES NOT BUILD" | tee -a "$here/corpus/mutants-$tool.txt"
    tail -20 build.log
  fi
  cd "$here"
done
