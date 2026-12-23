# Every check on its own, so one timeout doesn't hide the others. halmos-all.sh <outfile> <seconds> <contract:loop>...
o=$1; t=$2; shift 2
for cl in "$@"; do c=${cl%%:*}; l=${cl##*:}
  for f in $(awk -v c="contract $c " 'index($0,"contract ")==1{on=index($0,c)==1} on' /repo/contracts/evm-bridge/test/audit/Halmos.t.sol | grep -oE 'function check_\w+' | awk '{print $2}'); do
    echo "== $c.$f loop=$l limit=${t}s" >> $o
    bash /repo/audit/scripts/h.sh $t --contract $c --match-test "^$f\\(" --loop $l --solver-timeout-assertion 0 >> $o || true
    tail -1 $o | grep -q '^==' && echo "TIMEOUT after ${t}s" >> $o
  done
done; echo ALLDONE >> $o
