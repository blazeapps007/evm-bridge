# h.sh <seconds> <halmos args>; run inside a container prepared by halmos.sh
cd /w/contracts/evm-bridge; cp /repo/contracts/evm-bridge/test/audit/Halmos.t.sol test/audit/
t=$1; shift; timeout $t halmos --no-status "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "^\[|Error|WARNING|Symbolic|^Counter|^ +(p_|halmos)|Trace|^ +\(see|bound|unknown|timeout"
