# Halmos on a no-optimizer build in a private copy: halmos.sh <halmos args>
. /repo/audit/scripts/setup-work.sh
rm test/*.t.sol; rm -f test/audit/[!H]*.sol   # only the Halmos file, for a quick build
forge build --ast >/tmp/b 2>&1 || grep -E "^Error" -A6 /tmp/b
[ -z "$*" ] || halmos --no-status "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
