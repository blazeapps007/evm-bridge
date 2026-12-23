cp /repo/contracts/evm-bridge/test/audit/$1 /wa/contracts/evm-bridge/test/audit/; cd /wa/contracts/evm-bridge; shift
forge test "$@" 2>&1 | grep -E "^Error|error\[|\[PASS|\[FAIL|passed|^ +[a-z].*: |-->.*audit" | grep -v "note\|forge-lint" | sort -u | head -80
