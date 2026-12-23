W=/w/contracts/evm-bridge; mkdir -p $W /w/oracle; cd /repo/contracts/evm-bridge; cp -r src lib test foundry.toml $W/; cp -r /repo/oracle/evmbridge /w/oracle/; cd $W
sed 's/via_ir = true/via_ir = false/; s/optimizer = true/optimizer = false/' foundry.toml > f2; cp foundry.toml f1; cp f2 foundry.toml
time forge build 2>&1 | grep -iE "error|stack|Compil" | head
sed 's/via_ir = true/via_ir = false/' f1 > foundry.toml
time forge build --force 2>&1 | grep -iE "error|stack|Compil" | head
cp f1 foundry.toml; time forge build --force 2>&1 | grep -iE "^error|stack|Compil" | head
sed 's/optimizer = true/optimizer = false/' f1 > foundry.toml
time forge build --force 2>&1 | grep -iE "^error|stack|Compil" | head
