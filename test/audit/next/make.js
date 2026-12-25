// Writes the "next releases" for the upgrade rehearsal from the current contracts: node test/audit/next/make.js
// The changes are small and made up. A transfer's signature gets its time, both sides get storage that has to be filled
// once, and CustodyWrongEnum makes the mistake check-storage.sh has to find.
const fs = require("fs");
const at = (f) => __dirname + "/" + f;
function make(from, to, edits) {
  let s = fs.readFileSync(at("../../../src/" + from + ".sol"), "utf8").replace(/\r\n/g, "\n");
  s = s.replace(/from "\.\/(.*)"/g, 'from "../../../src/$1"');
  edits.unshift([`contract ${from} is`, `contract ${to} is`]);
  for (const [a, b] of edits) {
    if (s.split(a).length !== 2) throw new Error(`${from}: not found once: ${a}`);
    s = s.replace(a, () => b);
  }
  fs.writeFileSync(at(to + ".sol"), s);
}
const release = `    function bridgeRelease() external pure override returns (uint256) {
        return 2;
    }

`;
const newer = ["        return 2;\n", "        return 3;\n"]; // for a contract that is at its second release
const TYPE = `    bytes32 internal constant DELIVER_NEXT = keccak256("Deliver(uint256 id,uint32 asset,address to,uint256 amount,uint64 createdAt)");

`;
make("SvmBridgeHub", "HubNext", [
  ["    mapping(address operator => MessengerInfo) internal _messengers;\n", `    mapping(address operator => MessengerInfo) internal _messengers;
    uint256 public nextFormatFrom; // transfers from this one on are signed with their time
${TYPE}    function onUpgrade() external override reinitializer(2) {
        nextFormatFrom = custody.lastId() + 1;
    }

`],
  newer,
  ["        return _remoteDigest(BridgeTypes.hashDeliver(", `        if (nextFormatFrom != 0 && id >= nextFormatFrom) {
            return _remoteDigest(keccak256(abi.encode(DELIVER_NEXT, id, w.asset, w.to, w.amount, w.createdAt)));
        }
        return _remoteDigest(BridgeTypes.hashDeliver(`],
]);
make("BridgeMinter", "MinterNext", [
  ["_identity(BridgeMinter m)", "_identity(MinterNext m)"],
  ["    mapping(bytes32 group => uint256) public lastNonce;\n", `    mapping(bytes32 group => uint256) public lastNonce;
    uint256 public maxAge;
    mapping(uint256 id => uint64) public requestedAt;
${TYPE}    function onUpgrade() external override reinitializer(2) {
        maxAge = 365 days;
    }

    function deliverNext(uint256 id, uint32 asset, address to, uint256 amount, uint64 createdAt, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs)
        external
        onlyMessenger
        nonReentrant
    {
        if (block.timestamp > createdAt + maxAge) revert Expired();
        requestedAt[id] = createdAt;
        _deliver(id, asset, to, amount, keccak256(abi.encode(DELIVER_NEXT, id, asset, to, amount, createdAt)), set, sigs);
    }

`],
  ["        if (delivered(id)) revert AlreadyDelivered();\n", `        _deliver(id, asset, to, amount, BridgeTypes.hashDeliver(id, asset, to, amount), set, sigs);
    }

    function _deliver(uint256 id, uint32 asset, address to, uint256 amount, bytes32 h, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs) private {
        if (delivered(id)) revert AlreadyDelivered();
`],
  ["            BridgeTypes.hashDeliver(id, asset, to, amount), set", "            h, set"],
  newer,
  ["        BridgeMinter next = BridgeMinter(address(this));", "        MinterNext next = MinterNext(address(this));"],
]);
make("SvmBridgeCustody", "CustodyWrongEnum", [
  ["        Steem,\n", "        Frozen,\n        Steem,\n"],
  ["    function bridgePart()", release + "    function bridgePart()"],
]);
