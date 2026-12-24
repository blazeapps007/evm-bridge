# setup-work.sh <dir>: a private copy at <dir>. FAST=1: no optimizer, no via_ir (seconds instead of minutes to compile)
W=$1/contracts/evm-bridge; mkdir -p $W $1/oracle; cd /repo/contracts/evm-bridge; cp -r src lib test foundry.toml check-storage.sh storage $W/; cp -r /repo/oracle/evmbridge $1/oracle/; cd $W
if [ -n "$FAST" ]; then python3 /repo/contracts/evm-bridge/audits/2026-12-24-internal/scripts/fast-base.py test/Base.t.sol; sed -i 's/via_ir = true/via_ir = false/; s/optimizer = true/optimizer = false/; s/^via_ir = false/via_ir = false\ncode_size_limit = 200000/' foundry.toml; fi
