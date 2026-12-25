// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Script} from "forge-std/Script.sol";
import {BridgeTypes as T} from "../../src/lib/BridgeTypes.sol";
import {BridgeMinter} from "../../src/BridgeMinter.sol";
import {BridgeVault} from "../../src/BridgeVault.sol";
import {BridgeProxy} from "../../src/BridgeProxy.sol";

/// Measures the BNB side on a real node, such as `anvil --hardfork osaka`, with `n` validators of equal weight, which
/// is the case that needs the most signatures. The receipts in broadcast/ hold the gas. Not a test: run it with
/// forge script test/audit/RuntimeGas.s.sol --sig "run(uint256)" 100 --broadcast --rpc-url http://127.0.0.1:8545
contract RuntimeGas is Script {
    uint256 private constant KEY = uint256(keccak256("audit2 runtime sender")); // only for anvil
    BridgeMinter private m;
    uint256[] private keys; // in the order of the set

    function run(uint256 n) external {
        T.ValidatorSet memory set = makeSet(1, n, "old");
        address me = vm.addr(KEY);
        vm.deal(me, 1000 ether);
        T.Token[] memory list = new T.Token[](3);
        string[3] memory names = ["STEEM", "Steem Backed Dollars", "Sherpa"];
        for (uint160 i; i < 3; ++i) {
            list[i] = T.Token(81630, address(i), 18, names[i], names[i], T.MAX_AMOUNT, T.MAX_AMOUNT, 1);
        }
        vm.startBroadcast(KEY);
        address code = address(new BridgeMinter());
        address vaultCode = address(new BridgeVault());
        address at = vm.computeCreateAddress(me, vm.getNonce(me) + 1);
        BridgeVault v =
            BridgeVault(address(new BridgeProxy(vaultCode, at, address(0), abi.encodeCall(BridgeVault.init, (at)))));
        uint256[4] memory noWait;
        m = BridgeMinter(
            address(
                new BridgeProxy(
                    code,
                    address(0),
                    address(0),
                    abi.encodeCall(BridgeMinter.init, (set, v, address(1), address(2), 81630, list, noWait))
                )
            )
        );
        require(address(m) == at);
        address code2 = address(new BridgeMinter());
        uint256 t = block.timestamp;
        T.Sig[] memory s = sign(T.hashAction(T.nonceAt(t, 1), T.ADD_MESSENGER, me, 0), set, 7500);
        m.addMessenger(T.nonceAt(t, 1), me, set, s);
        for (uint256 id = 1; id < 4; ++id) {
            address to = address(uint160(0xBEEF0000 + id));
            m.deliver(id, 0, to, 1e18, set, sign(T.hashDeliver(id, 0, to, 1e18), set, 7500));
        }
        uint256[] memory old = keys;
        T.ValidatorSet memory next = makeSet(uint64(T.nonceAt(t, 2)), n, "new");
        keys = old;
        m.updateValidatorSet(next, set, sign(T.hashSetStruct(next), set, 7500));
        s = sign(T.hashAction(T.nonceAt(t, 2), T.UPGRADE_REMOTE, at, uint160(code2)), set, 7500);
        m.queueUpgrade(T.nonceAt(t, 2), at, code2, set, s);
        m.applyUpgrade();
        m.pause(T.nonceAt(t, 3), set, sign(T.hashAction(T.nonceAt(t, 3), T.PAUSE, address(0), 0), set, 6700));
        vm.stopBroadcast();
    }

    function makeSet(uint64 nonce, uint256 n, string memory salt) private returns (T.ValidatorSet memory set) {
        uint256[] memory k = new uint256[](n);
        address[] memory a = new address[](n);
        for (uint256 i; i < n; ++i) {
            uint256 key = uint256(keccak256(abi.encode(salt, i)));
            address who = vm.addr(key);
            uint256 at = i;
            for (; at > 0 && a[at - 1] > who; --at) {
                (a[at], k[at]) = (a[at - 1], k[at - 1]);
            }
            (a[at], k[at]) = (who, key);
        }
        uint16[] memory w = new uint16[](n);
        for (uint256 i; i < n; ++i) {
            w[i] = uint16(T.TOTAL_WEIGHT / n + (i < T.TOTAL_WEIGHT % n ? 1 : 0));
        }
        keys = k;
        return T.ValidatorSet(nonce, a, w);
    }

    function sign(bytes32 h, T.ValidatorSet memory set, uint256 need) private view returns (T.Sig[] memory s) {
        bytes32 d = T.digest(m.domainSeparator(), h);
        uint256 count;
        for (uint256 have; have < need; ++count) {
            have += set.weights[count];
        }
        s = new T.Sig[](count);
        for (uint256 i; i < count; ++i) {
            (uint8 v, bytes32 r, bytes32 ss) = vm.sign(keys[i], d);
            s[i] = T.Sig(uint16(i), v, r, ss);
        }
    }
}
