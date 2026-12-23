# forge test in a private copy: ft.sh <args>. FAST=1 = no optimizer; without it the real build settings (via_ir)
. /repo/audit/scripts/setup-work.sh; forge test "$@" 2>&1 | grep -v "^note\|^  *-->\|^ *|\|help:\|^[0-9 ]* |" 
