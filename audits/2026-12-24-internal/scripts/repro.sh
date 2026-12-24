set -e
R=/repo/contracts/evm-bridge
h() { node -e 'const fs=require("fs"),c=require("crypto");for(const f of ["SvmBridgeHub","SvmBridgeSets","SvmBridgeRpcs","SvmBridgeTokens","SvmBridgeCustody","SvmBridgeVotes","SvmBridgeFees","BridgeMinter","BridgeVault"]){const p=process.argv[1]+"/"+f+".sol/"+f+".json";if(!fs.existsSync(p)){console.log(f,"-");continue}const o=JSON.parse(fs.readFileSync(p)).deployedBytecode.object;console.log(f,c.createHash("sha256").update(Buffer.from(o.slice(2),"hex")).digest("hex").slice(0,16),(o.length-2)/2)}' $1; }
mkdir -p /tmp/w && cp -r $R/src $R/lib $R/foundry.toml $R/test /tmp/w/ && cd /tmp/w
echo "== src only (whole)"; rm -rf testx; mv test testx; forge build --force -o o1 --cache-path c1 >/dev/null 2>&1; h o1
echo "== one file at a time"; for f in BridgeMinter SvmBridgeHub SvmBridgeTokens; do forge build --force -o o2 --cache-path c2 src/$f.sol >/dev/null 2>&1; done; h o2
echo "== with an extra unrelated file"; printf 'pragma solidity ^0.8.28;\nimport "./SvmBridgeHub.sol"; import "./BridgeMinter.sol"; contract AAA is SvmBridgeHub { uint256 public z; function f(uint256 a) external { z = a + 1; } } contract BBB is BridgeMinter { uint256 public z; }' > src/AAA.sol; forge build --force -o o3 --cache-path c3 >/dev/null 2>&1; h o3
