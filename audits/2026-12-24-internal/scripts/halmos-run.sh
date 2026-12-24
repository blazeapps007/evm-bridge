#!/usr/bin/env bash
# Runs each check on its own with its own time limit, so one timeout doesn't hide the others.
#   halmos-run.sh <outfile> <file in test/audit> <seconds> <Contract[.check]:loop>...
# Builds a copy at $H (default /h) that holds only the proof files. The build has no optimizer: proofs are about the source.
H=${H:-/h}; HERE=/repo/contracts/evm-bridge/audits/2026-12-24-internal/scripts
o=$1; file=$2; t=$3; shift 3
[ -d $H ] || { FAST=1 . $HERE/setup-work.sh $H; rm -f test/*.t.sol test/audit/*.sol; }
cd $H/contracts/evm-bridge; rm -f test/audit/*.sol; cp /repo/contracts/evm-bridge/test/audit/$file test/audit/; rm -rf src; cp -r /repo/contracts/evm-bridge/src .
forge build --ast > /tmp/build.txt 2>&1 || { grep -E "^Error" -A8 /tmp/build.txt; exit 1; }
for x in "$@"; do l=${x##*:}; n=${x%%:*}; c=${n%%.*}; only=; [ "$n" = "$c" ] || only=${n#*.}
  for f in ${only:-$(awk -v c="contract $c " 'index($0,"contract ")==1{on=index($0,c)==1} on' test/audit/$file | grep -oE 'function check_\w+' | awk '{print $2}')}; do
    s=$(date +%s); r=$(timeout -k 5 $t halmos --no-status --contract $c --match-test "^$f\\(" --loop $l --solver-timeout-assertion 0 --solver-threads ${THREADS:-3} $HALMOS_ARGS 2>&1; echo "exit $?")
    for q in /proc/[0-9]*; do tr "\0" " " < $q/cmdline 2>/dev/null | grep -q "^[^ ]*yices.* /tmp/$f-" && kill -9 ${q#/proc/}; done # a stopped halmos leaves its solvers running
    r=$(echo "$r" | sed 's/\x1b\[[0-9;]*m//g'); rc=$(echo "$r" | tail -1)
    e=$(( $(date +%s) - s ))
    v=$(echo "$r" | grep -E "^\[(PASS|FAIL|ERROR|TIMEOUT)\]" | head -1); [ -n "$v" ] || v="[NO ANSWER] $f ($rc; 124 or 137 near ${t} s = out of time, 137 before that = out of memory)"
    echo "$v | $c loop=$l ${e}s" >> $o
    echo "$r" | grep -E "Error|WARNING|^Counter|^ +(p_|halmos)|unknown|LOOP|unroll" | sort | uniq -c | sort -rn | cut -c1-240 | head -14 | sed 's/^/      /' >> $o
  done
done; echo ALLDONE >> $o
