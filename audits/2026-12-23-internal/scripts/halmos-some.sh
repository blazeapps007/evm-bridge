# halmos-some.sh <outfile> <seconds> <contract.function:loop>...
o=$1; t=$2; shift 2
for x in "$@"; do c=${x%%.*}; r=${x#*.}; f=${r%%:*}; l=${r##*:}
  echo "== $c.$f loop=$l limit=${t}s" >> $o
  bash /repo/audit/scripts/h.sh $t --contract $c --match-test "^$f\\(" --loop $l --solver-timeout-assertion 0 >> $o || true
  tail -1 $o | grep -q '^==' && echo "TIMEOUT after ${t}s" >> $o
done; echo ALLDONE >> $o
