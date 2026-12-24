# Tries check-storage.sh on deliberately changed sources. Layouts only, so no code generation is needed.
R=/repo/contracts/evm-bridge
SOLC=$(find /root/.svm -type f -name 'solc-0.8.28*' | head -1)
rm -rf /tmp/v; mkdir -p /tmp/v; cd /tmp/v
cp $R/check-storage.sh .; cp -r $R/storage .
cat > lay.js <<'J'
const fs=require("fs"),cp=require("child_process");
const names=["SvmBridgeHub","SvmBridgeCustody","SvmBridgeVotes","SvmBridgeSets","SvmBridgeRpcs","SvmBridgeTokens","SvmBridgeFees","BridgeMinter","BridgeVault"];
const sources={};for(const n of names)sources["src/"+n+".sol"]={urls:["src/"+n+".sol"]};
const input={language:"Solidity",sources,settings:{viaIR:false,evmVersion:"cancun",remappings:["@openzeppelin/=lib/openzeppelin-contracts/"],outputSelection:{"*":{"*":["storageLayout"]}}}};
const r=cp.spawnSync(process.argv[2],["--standard-json","--allow-paths",".","--base-path","."],{input:JSON.stringify(input),maxBuffer:1e9});
const o=JSON.parse(r.stdout);const e=(o.errors||[]).filter(x=>x.severity=="error");
if(e.length){console.log("COMPILE ERROR",e[0].formattedMessage);process.exit(1)}
for(const n of names){fs.mkdirSync(`out/${n}.sol`,{recursive:true});fs.writeFileSync(`out/${n}.sol/${n}.json`,JSON.stringify({storageLayout:o.contracts["src/"+n+".sol"][n].storageLayout}))}
J
try() { # name, expectation, sed script, file
  rm -rf src out; cp -r $R/src src; [ -d lib ] || cp -r $R/lib lib
  [ -n "$4" ] && { sed -i -E "$3" src/$4; cmp -s src/$4 $R/src/$4 && echo "!! no change made"; }
  [ -n "$5" ] && node -e "$5"
  node lay.js $SOLC || return
  if out=$(bash check-storage.sh); then res=PASSES; else res=caught; fi
  echo "$res  | $1 | should be: $2 | $(echo "$out" | grep -A2 'CHANGED\|new at' | tr '\n' ' ' | cut -c1-170)"
}
try "unchanged" pass "" ""
try "new variable at the end" pass 's/^(    mapping\(address operator => MessengerInfo\) internal _messengers;)/\1\n    uint256 public z;/' SvmBridgeHub.sol
try "new variable in the middle" caught 's/^(    address public minter; .*)/    uint256 public z;\n\1/' SvmBridgeHub.sol
try "new variable in a packed slot" caught 's/^(    bool public retired;)/\1\n    bool public z;/' SvmBridgeHub.sol
try "two variables swapped" caught 's/^    uint256 public raiseDelay;/    uint256 public TMP;/;s/^    uint256 public unpauseDelay;/    uint256 public raiseDelay;/;s/uint256 public TMP/uint256 public unpauseDelay/' BridgeMinter.sol
try "uint64 becomes int64" caught 's/uint64 public pausedAt;/int64 public pausedAt;/;s/pausedAt = uint64\(block.timestamp\)/pausedAt = int64(uint64(block.timestamp))/;s/block.timestamp < pausedAt \+/block.timestamp < uint64(pausedAt) +/' SvmBridgeHub.sol
try "member added inside a struct in an array" caught 's/^(        uint64 blockNumber;)/        uint64 z;\n\1/' BridgeMinter.sol "let f='src/BridgeMinter.sol',s=require('fs').readFileSync(f,'utf8');s=s.replace(/Delivery\\(id, asset, to, msg.sender,/,'Delivery(id, asset, to, msg.sender, 0,').replace(/Return\\(asset, msg.sender, svmRecipient,/,'Return(asset, msg.sender, svmRecipient, 0,').replace(/Carried\\(msg.sender,/,'Carried(msg.sender, 0,').replace(/ActionView\\(nonces\\[i\\], c.messenger,/,'ActionView(nonces[i], c.messenger, 0,');require('fs').writeFileSync(f,s)"
try "member added at the end of a struct in a mapping (safe)" pass 's/^(        uint256 openVote; .*)/\1\n        uint256 z;/' SvmBridgeHub.sol
try "ENUM ORDER CHANGED: Listed and Leaving swapped (hub)" caught 's/^        Listed, \/\/.*/        TMPX,/;s/^        Leaving \/\/.*/        Listed/;s/TMPX,/Leaving,/' SvmBridgeHub.sol
try "ENUM MEMBER INSERTED: new first asset kind (custody)" caught 's/^        Steem,$/        Frozen,\n        Steem,/' SvmBridgeCustody.sol
try "NAMESPACED STORAGE added and used" "reported" 's/^(    function init\($)/    struct Extra { uint256 a; address b; }\n    function _x() private pure returns (Extra storage s) { assembly { s.slot := 0x1234500 } }\n\1/' SvmBridgeVotes.sol
try "VOTE KINDS RENUMBERED (open votes change meaning)" caught 's/SET_CAP = 3;/SET_CAP = 4;/;s/SET_DAILY_LIMIT = 4;/SET_DAILY_LIMIT = 3;/' lib/BridgeTypes.sol
try "ROLLING WINDOW KEY: hours become half hours" caught 's/1 hours/30 minutes/g' lib/RollingNet.sol
try "MAPPING KEY FORMULA changed (_group)" caught 's/return keccak256\(abi.encode\(kind, target\)\);/return keccak256(abi.encode(target, kind));/' BridgeMinter.sol
try "STORED DOMAIN: version 2 in the library only" caught 's/keccak256\("1"\)/keccak256("2")/' lib/BridgeTypes.sol
echo "-- stale build: source changed, nothing rebuilt"
sed -i -E 's/^(    address public minter; .*)/    uint256 public z;\n\1/' src/SvmBridgeHub.sol; bash check-storage.sh | head -1
