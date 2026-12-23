# Private work copy at /w. FAST=1: no optimizer, no via_ir (3.7 s compile instead of 80 s)
W=/w/contracts/evm-bridge; mkdir -p $W /w/oracle; cd /repo/contracts/evm-bridge; cp -r src lib test foundry.toml $W/; cp -r /repo/oracle/evmbridge /w/oracle/; cd $W
if [ -n "$FAST" ]; then sed -i 's/via_ir = true/via_ir = false/; s/optimizer = true/optimizer = false/; s/^via_ir = false/via_ir = false\ncode_size_limit = 200000/' foundry.toml; fi
