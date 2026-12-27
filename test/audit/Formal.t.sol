// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {BridgeTypes as T} from "../../src/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "../../src/SvmBridgeCustody.sol";
import {SvmBridgeFees} from "../../src/SvmBridgeFees.sol";
import {SvmBridgeHub} from "../../src/SvmBridgeHub.sol";
import {SvmBridgeRpcs} from "../../src/SvmBridgeRpcs.sol";
import {SvmBridgeSets} from "../../src/SvmBridgeSets.sol";
import {SvmBridgeTokens} from "../../src/SvmBridgeTokens.sol";
import {SvmBridgeVotes} from "../../src/SvmBridgeVotes.sol";
import {BridgeMinter} from "../../src/BridgeMinter.sol";
import {BridgeProxy} from "../../src/BridgeProxy.sol";
import {BridgeVault} from "../../src/BridgeVault.sol";
import {Upgradable} from "../../src/Upgradable.sol";
import {WrappedToken} from "../../src/WrappedToken.sol";

/// Symbolic proofs (Halmos 0.3.3) for the code that is new since the first audit: the proxy, the waits on both chains, action
/// nonces, fees, the dollar minimum, limits of "none" and claims. Run by audits/2026-12-24-internal/scripts/halmos-run.sh. A
/// successful call is followed by assertions about every value it can have. Reverted paths prove nothing, so where a call
/// must succeed, the check asserts that it does.
interface ISvm {
    function createCalldata(string memory contractOrInterfaceName) external pure returns (bytes memory);
    function enableSymbolicStorage(address) external;
}

ISvm constant hsvm = ISvm(address(uint160(uint256(keccak256("svm cheat code")))));
bytes32 constant INIT_SLOT = 0xf0c57e16840df040f15088dc2f81fe391c3923bec73e23a9662efc9c229c6a00; // OpenZeppelin's Initializable
bytes32 constant CODE_SLOT = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc; // ERC-1967 implementation
uint256 constant NOW_ = 1_800_000_000;

// ---------------------------------------------------------------------- proxy

contract AnyPart {
    bytes32 public bridgePart;

    constructor(bytes32 p) {
        bridgePart = p;
    }

    function onUpgrade() external {}
}

contract ProxyHalmos is Test {
    BridgeProxy p; // a helper: the hub may upgrade it
    BridgeProxy own; // the hub itself
    address constant HUB = address(0xA0B);
    address constant GOV = address(0x60);
    address code;

    function setUp() public {
        code = address(new SvmBridgeFees());
        bytes memory init = abi.encodeCall(SvmBridgeFees.init, (HUB, address(0x7EA), 10, 1));
        p = new BridgeProxy(code, HUB, GOV, init);
        own = new BridgeProxy(code, address(0), GOV, init);
    }

    function strangers(address caller, bool self, bytes memory data) internal {
        BridgeProxy x = self ? own : p;
        vm.assume(caller != GOV && caller != address(own) && (self || caller != HUB));
        vm.prank(caller);
        (bool ok,) = address(x).call(data);
        ok;
        assert(x.currentCode() == code);
    }

    /// Any function of the code behind the proxy, by anyone else: the code stays.
    function check_strangersCantChangeTheCode_behind(address caller, bool self) public {
        strangers(caller, self, hsvm.createCalldata("SvmBridgeFees"));
    }

    /// upgradeCode itself, onUpgrade, and plain or empty data.
    function check_strangersCantChangeTheCode_front(address caller, bool self, uint8 f, address next, bytes4 any) public {
        address good = address(new SvmBridgeFees());
        bytes memory data = f == 0
            ? abi.encodeCall(BridgeProxy.upgradeCode, (good))
            : f == 1
                ? abi.encodeCall(BridgeProxy.upgradeCode, (next))
                : f == 2 ? bytes("") : f == 3 ? abi.encodeCall(Upgradable.onUpgrade, ()) : abi.encodePacked(any);
        strangers(caller, self, data);
    }

    function check_mayUpgradeIsExact(address who) public view {
        assert(p.mayUpgrade(who) == (who == HUB || who == GOV));
        assert(own.mayUpgrade(who) == (who == address(own) || who == GOV));
        assert(!p.mayUpgrade(address(0)));
    }

    /// upgradeCode takes exactly the code of the same part, and only for the hub and gov.
    function check_upgradeCodeIsExact(address caller, bytes32 part, bool empty) public {
        address next = empty ? address(0xDEAD) : address(new AnyPart(part));
        vm.prank(caller);
        (bool ok,) = address(p).call(abi.encodeCall(BridgeProxy.upgradeCode, (next)));
        assert(ok == ((caller == HUB || caller == GOV) && !empty && part == "fees"));
        assert(p.currentCode() == (ok ? next : code));
    }

    /// Every other storage slot, whatever it holds, survives an upgrade. Needs --storage-layout generic.
    function check_upgradeKeepsEverySlot(bytes32 slot) public {
        vm.assume(slot != CODE_SLOT);
        hsvm.enableSymbolicStorage(address(p));
        vm.store(address(p), CODE_SLOT, bytes32(uint256(uint160(code))));
        address next = address(new SvmBridgeFees());
        bytes32 before = vm.load(address(p), slot);
        vm.prank(HUB);
        p.upgradeCode(next);
        assert(p.currentCode() == next && vm.load(address(p), slot) == before);
    }
}

/// From any stored state that says "set up", no contract can be set up again, and no function can undo that.
contract InitHalmos is Test {
    function ready(address code) internal returns (address x) {
        x = code;
        hsvm.enableSymbolicStorage(x);
        vm.store(x, INIT_SLOT, bytes32(uint256(1))); // as in a proxy after its constructor
    }

    function refused(address x, bytes memory data) internal {
        (bool ok, bytes memory out) = x.call(data);
        assert(!ok && bytes4(out) == Initializable.InvalidInitialization.selector); // for this reason and no other
        assert(vm.load(x, INIT_SLOT) == bytes32(uint256(1)));
    }

    function check_initOnlyOnce_small(address a, address b, uint256 u, uint256 v) public {
        refused(ready(address(new SvmBridgeFees())), abi.encodeCall(SvmBridgeFees.init, (a, b, u, v)));
        refused(ready(address(new SvmBridgeSets())), abi.encodeCall(SvmBridgeSets.init, (a, u)));
        refused(ready(address(new BridgeVault())), abi.encodeCall(BridgeVault.init, (a)));
        refused(ready(address(new SvmBridgeRpcs())), abi.encodeCall(SvmBridgeRpcs.init, (a, new SvmBridgeRpcs.Rpc[](0))));
        refused(
            ready(address(new SvmBridgeCustody())),
            abi.encodeCall(SvmBridgeCustody.init, (a, b, u, new address[](0), new uint256[](0), new uint256[](0), new bool[](0)))
        );
    }

    function check_initOnlyOnce_large(address a, address b, uint256 u, uint64 v) public {
        refused(
            ready(address(new SvmBridgeVotes())),
            abi.encodeCall(
                SvmBridgeVotes.init,
                (a, SvmBridgeCustody(b), SvmBridgeSets(b), SvmBridgeRpcs(b), SvmBridgeTokens(b), u, v)
            )
        );
        refused(
            ready(address(new SvmBridgeTokens())),
            abi.encodeCall(
                SvmBridgeTokens.init,
                (a, SvmBridgeCustody(b), v, b, new T.Token[](0), new SvmBridgeTokens.PriceRule[](0), u, SvmBridgeTokens.RemoteNames("", "", address(0), ""))
            )
        );
        SvmBridgeHub.Config memory c;
        (c.gov, c.minter, c.unpauseDelay, c.remoteChainId) = (a, b, u, v);
        refused(ready(address(new SvmBridgeHub())), abi.encodeCall(SvmBridgeHub.init, (c)));
        T.ValidatorSet memory s;
        uint256[4] memory d;
        refused(
            ready(address(new BridgeMinter())),
            abi.encodeCall(BridgeMinter.init, (s, BridgeVault(a), a, b, v, new T.Token[](0), d))
        );
    }

    /// The code contracts themselves can't be set up at all.
    function check_codeItselfNeverSetUp(address a, address b, uint256 u, uint256 v) public {
        address f = address(new SvmBridgeFees());
        (bool ok,) = f.call(abi.encodeCall(SvmBridgeFees.init, (a, b, u, v)));
        address w = address(new BridgeVault());
        (bool ok2,) = w.call(abi.encodeCall(BridgeVault.init, (a)));
        assert(!ok && !ok2);
        assert(vm.load(f, INIT_SLOT) == bytes32(uint256(type(uint64).max)));
    }

    function stays(address x, string memory name, address caller) internal {
        bytes memory data = hsvm.createCalldata(name);
        vm.assume(bytes4(data) != SvmBridgeCustody.init.selector); // see check_initOnlyOnce_small
        vm.prank(caller);
        (bool ok,) = x.call(data);
        ok;
        assert(vm.load(x, INIT_SLOT) == bytes32(uint256(1)));
    }

    function check_nothingResetsIt_fees(address caller) public {
        stays(ready(address(new SvmBridgeFees())), "SvmBridgeFees", caller);
    }

    function check_nothingResetsIt_vault(address caller) public {
        stays(ready(address(new BridgeVault())), "BridgeVault", caller);
    }
}

// ----------------------------------------------------------- BNB: queue and waits

/// The real BridgeMinter, set up without a signed list, so that each proof can start from any queue.
contract FMinter is BridgeMinter {
    function setup(bytes32 h, uint256[4] calldata d) external {
        (raiseDelay, unpauseDelay, upgradeDelay, setDelay) = (d[0], d[1], d[2], d[3]);
        domainSeparator = T.minterDomain(block.chainid, address(this));
        (setHash, setNonce) = (h, 7);
        _messengers.push(address(0x4E1));
        _messengerIndex[address(0x4E1)] = 1;
        assets[0] = Asset(address(0x70C), false, true, address(0), 1_000, 500, 1);
    }

    function put(BridgeVault v, NextSet calldata s, NextUpgrade calldata u, bool p, uint64 pAt, uint256 l) external {
        (vault, nextSet, nextUpgrade, paused, pausedAt, lifted) = (v, s, u, p, pAt, l);
    }

    function putLast(uint8 kind, address target, uint256 nonce) external {
        lastNonce[keccak256(abi.encode(kind, target))] = nonce;
    }

    function waiting(uint256 nonce) external view returns (Queued memory) {
        return queued[nonce];
    }

    function putQueued(uint256 nonce, Queued calldata q) external {
        queued[nonce] = q;
    }
}

contract QueueHalmos is Test {
    FMinter m;
    BridgeVault vault;
    address code;
    address code2;
    address vaultCode;
    address vaultCode2;
    address constant MSGR = address(0x4E1);
    uint256 constant RAISE = 48 hours;
    uint256 constant UNPAUSE = 47 hours;
    uint256 constant UPGRADE = 46 hours;
    uint256 constant SETS = 6 hours;

    struct Start {
        uint40 time;
        bool paused;
        uint40 pausedAt;
        uint256 lifted;
        BridgeMinter.NextSet s;
        BridgeMinter.NextUpgrade u;
    }

    struct Q {
        address signer;
        uint256 nonce;
        uint256 last;
        uint8 which;
        bool own;
        T.Sig g;
    }

    function one(address signer) internal pure returns (T.ValidatorSet memory s) {
        (s.nonce, s.signers, s.weights) = (7, new address[](1), new uint16[](1));
        (s.signers[0], s.weights[0]) = (signer, 10_000);
    }

    function two(address a, address b, uint16 w) internal pure returns (T.ValidatorSet memory s) {
        (s.nonce, s.signers, s.weights) = (7, new address[](2), new uint16[](2));
        (s.signers[0], s.signers[1], s.weights[0], s.weights[1]) = (a, b, w, 10_000 - w);
    }

    function deploy(T.ValidatorSet memory set) internal {
        vm.warp(NOW_);
        (code, code2) = (address(new FMinter()), address(new FMinter()));
        (vaultCode, vaultCode2) = (address(new BridgeVault()), address(new BridgeVault()));
        uint256[4] memory d = [RAISE, UNPAUSE, UPGRADE, SETS];
        m = FMinter(address(new BridgeProxy(code, address(0), address(0), abi.encodeCall(FMinter.setup, (T.setHash(set), d)))));
        vault = BridgeVault(
            address(new BridgeProxy(vaultCode, address(m), address(0), abi.encodeCall(BridgeVault.init, (address(m)))))
        );
    }

    function begin(Start memory x) internal {
        vm.assume(x.time >= NOW_ && x.pausedAt <= x.time);
        m.put(vault, x.s, x.u, x.paused, x.pausedAt, x.lifted);
        vm.warp(x.time);
    }

    function sig(uint16 i, uint8 v, bytes32 r, bytes32 s) internal pure returns (T.Sig[] memory g) {
        g = new T.Sig[](1);
        g[0] = T.Sig(i, v, r, s);
    }

    function queuedUpgrade() internal view returns (uint256 nonce, address target, uint64 readyAt, address c) {
        return m.nextUpgrade();
    }

    /// Whatever is queued: it takes effect only from readyAt on, only once, and changes only the contract it names.
    function check_applyUpgradeNeverEarly(Start memory x, bool own, bool other) public {
        deploy(one(address(1)));
        x.u.target = own ? address(m) : address(vault);
        x.u.code = own ? (other ? code2 : code) : (other ? vaultCode2 : vaultCode);
        begin(x);
        vm.prank(MSGR);
        (bool ok,) = address(m).call(abi.encodeCall(m.applyUpgrade, ()));
        assert(ok == (x.u.readyAt != 0 && x.time >= x.u.readyAt));
        address nowMinter = BridgeProxy(payable(address(m))).currentCode();
        address nowVault = BridgeProxy(payable(address(vault))).currentCode();
        assert(nowMinter == (ok && own ? x.u.code : code) && nowVault == (ok && !own ? x.u.code : vaultCode));
        if (!ok) return;
        vm.prank(MSGR);
        (bool again,) = address(m).call(abi.encodeCall(m.applyUpgrade, ()));
        assert(!again);
    }

    function isQueued(uint256 nonce, address target, address c, uint256 time) internal view {
        (uint256 qn, address qt, uint64 at_, address qc) = queuedUpgrade();
        assert(qn == nonce && qt == target && qc == c && at_ == time);
    }

    function sameSet(Start memory x) internal view {
        (bytes32 h,, uint64 at_,,) = m.nextSet();
        assert(h == x.s.hash && at_ == x.s.readyAt);
    }

    /// Queueing: signed, newer than the last pause and the last upgrade, not from the future, at most 14 days old. The wait
    /// always starts over, the old one is gone, and a vote for the code in use only cancels.
    function check_queueUpgradeWaits(Start memory x, Q memory q) public {
        T.ValidatorSet memory set = one(q.signer);
        deploy(set);
        begin(x);
        m.putLast(T.UPGRADE_REMOTE, address(0), q.last);
        address target = q.own ? address(m) : address(vault);
        address c = q.which == 0
            ? code
            : q.which == 1 ? code2 : q.which == 2 ? vaultCode : q.which == 3 ? vaultCode2 : address(0xDEAD);
        bytes memory data = abi.encodeCall(m.queueUpgrade, (q.nonce, target, c, set, sig(0, q.g.v, q.g.r, q.g.s)));
        vm.prank(MSGR);
        (bool ok,) = address(m).call(data);
        vm.assume(ok);
        signedBy(q, T.hashAction(q.nonce, T.UPGRADE_REMOTE, target, uint160(c)));
        uint256 made = q.nonce >> 32;
        assert(q.nonce > q.last && made > x.pausedAt && made <= uint256(x.time) + 1 hours && x.time <= made + 14 days);
        assert(q.own ? (c == code || c == code2) : (c == vaultCode || c == vaultCode2));
        if (c == (q.own ? code : vaultCode)) isQueued(0, address(0), address(0), 0);
        else isQueued(q.nonce, target, c, uint256(x.time) + UPGRADE);
        sameSet(x); // a waiting set isn't touched
        vm.prank(MSGR);
        (ok,) = address(m).call(data);
        assert(!ok);
    }

    function nothingWaits() internal view {
        (bytes32 h,, uint64 at_,,) = m.nextSet();
        (,, uint64 uAt, address c) = queuedUpgrade();
        assert(h == 0 && at_ == 0 && uAt == 0 && c == address(0));
    }

    function signedBy(Q memory q, bytes32 h) internal view {
        assert(ecrecover(T.digest(m.domainSeparator(), h), q.g.v, q.g.r, q.g.s) == q.signer && q.signer != address(0));
    }

    /// A pause deletes the waiting set and the waiting upgrade, whatever they are, and neither can be applied after it.
    function check_pauseDeletesBoth(Start memory x, address signer, uint256 nonce, uint256 last, uint32 later, T.Sig memory g)
        public
    {
        T.ValidatorSet memory set = one(signer);
        deploy(set);
        begin(x);
        m.putLast(T.PAUSE, address(0), last);
        vm.prank(MSGR);
        m.pause(nonce, set, sig(0, g.v, g.r, g.s));
        assert(m.paused() && m.pausedAt() == x.time);
        uint256 made = nonce >> 32;
        assert(nonce > x.lifted && nonce > last && made <= uint256(x.time) + 1 hours && x.time <= made + 2 days);
        nothingWaits();
        vm.warp(uint256(x.time) + later);
        vm.prank(MSGR);
        (bool a,) = address(m).call(abi.encodeCall(m.applySet, ()));
        vm.prank(MSGR);
        (bool b,) = address(m).call(abi.encodeCall(m.applyUpgrade, ()));
        assert(!a && !b && m.setHash() == T.setHash(set) && m.setNonce() == 7);
        vm.prank(MSGR);
        (bool again,) = address(m).call(abi.encodeCall(m.pause, (nonce, set, sig(0, g.v, g.r, g.s))));
        assert(!again);
    }

    function check_applySetNeverEarly(Start memory x) public {
        deploy(one(address(1)));
        bytes32 old = m.setHash();
        begin(x);
        vm.prank(MSGR);
        (bool ok,) = address(m).call(abi.encodeCall(m.applySet, ()));
        assert(ok == (x.s.readyAt != 0 && x.time >= x.s.readyAt));
        assert(m.setHash() == (ok ? x.s.hash : old) && m.setNonce() == (ok ? x.s.nonce : 7));
        if (!ok) return;
        (,, uint64 at_,,) = m.nextSet();
        assert(at_ == 0);
        vm.prank(MSGR);
        (bool again,) = address(m).call(abi.encodeCall(m.applySet, ()));
        assert(!again);
    }

    /// The first set that is queued stays, the wait is never shorter than setDelay, and the set in use doesn't change yet.
    function check_firstQueuedSetStays(Start memory x, address signer, address next, uint64 n, T.Sig memory g) public {
        T.ValidatorSet memory set = one(signer);
        T.ValidatorSet memory b = one(next);
        b.nonce = n;
        deploy(set);
        begin(x);
        vm.prank(MSGR);
        m.updateValidatorSet(b, set, sig(0, g.v, g.r, g.s));
        assert(x.s.readyAt == 0 && n == 8);
        (bytes32 h, uint64 qn, uint64 at_, address by,) = m.nextSet();
        assert(h == T.setHash(b) && qn == 8 && at_ == uint256(x.time) + SETS && by == MSGR);
        assert(m.setHash() == T.setHash(set) && m.setNonce() == 7);
    }

    /// A raise: queued only while running and if proposed after the last pause; a lower value counts at once. No reuse.
    function check_queueSetting(
        Start memory x,
        address signer,
        uint256 nonce,
        uint256 last,
        bool cap,
        uint256 value,
        T.Sig memory g
    ) public {
        T.ValidatorSet memory set = one(signer);
        deploy(set);
        begin(x);
        uint8 kind = cap ? T.SET_CAP : T.SET_DAILY_LIMIT;
        m.putLast(kind, address(0), last);
        bytes memory data = abi.encodeCall(m.queueSetting, (nonce, kind, address(0), value, set, sig(0, g.v, g.r, g.s)));
        vm.prank(MSGR);
        (bool ok,) = address(m).call(data);
        BridgeMinter.Asset memory a = m.assetInfo(0);
        if (!ok) {
            assert(a.cap == 1_000 && a.dailyLimit == 500);
            return;
        }
        uint256 made = nonce >> 32;
        assert(value <= type(uint128).max && nonce > last && made <= uint256(x.time) + 1 hours && x.time <= made + 14 days);
        BridgeMinter.Queued memory q = m.waiting(nonce);
        if (value > (cap ? 1_000 : 500)) {
            assert(a.cap == 1_000 && a.dailyLimit == 500);
            assert(!x.paused && made > x.pausedAt && q.queuedAt == x.time && q.readyAt == uint256(x.time) + RAISE && q.value == value);
        } else {
            assert(q.readyAt == 0 && a.cap == (cap ? value : 1_000) && a.dailyLimit == (cap ? 500 : value));
        }
        vm.prank(MSGR);
        (bool again,) = address(m).call(data);
        assert(!again);
    }

    /// Applying a raise: only after its wait, only the newest, only if nothing was paused since it was queued, only once.
    function check_applyRaiseNeverEarly(Start memory x, uint256 nonce, uint256 last, BridgeMinter.Queued memory q) public {
        deploy(one(address(1)));
        begin(x);
        (q.kind, q.target) = (T.SET_CAP, address(0));
        m.putLast(T.SET_CAP, address(0), last);
        m.putQueued(nonce, q);
        vm.prank(MSGR);
        (bool ok,) = address(m).call(abi.encodeCall(m.applySetting, (nonce)));
        assert(ok == (q.readyAt != 0 && x.time >= q.readyAt && last == nonce && !x.paused && x.pausedAt < q.queuedAt));
        assert(m.assetInfo(0).cap == (ok ? q.value : 1_000) && m.assetInfo(0).dailyLimit == 500);
        if (!ok) return;
        vm.prank(MSGR);
        (bool again,) = address(m).call(abi.encodeCall(m.applySetting, (nonce)));
        assert(!again);
    }

    /// Unpausing: 9000 of the weight before the wait is over, 7500 after it, and never past a pause it doesn't name.
    function check_unpause(
        Start memory x,
        address a,
        address b,
        uint16 w,
        uint256 nonce,
        uint256 lastPause,
        uint256 lifts,
        T.Sig memory g
    ) public {
        vm.assume(w > 0 && w < 10_000);
        T.ValidatorSet memory set = two(a, b, w);
        deploy(set);
        begin(x);
        m.putLast(T.PAUSE, address(0), lastPause);
        T.Sig[] memory sigs = new T.Sig[](1);
        sigs[0] = g;
        sigs[0].index = 0;
        vm.prank(MSGR);
        m.unpause(nonce, lifts, set, sigs);
        assert(x.paused && !m.paused() && lifts >= lastPause && m.lifted() == lifts && (lifts >> 32) <= x.time);
        assert(w >= (x.time >= uint256(x.pausedAt) + UNPAUSE ? 7_500 : 9_000));
        bytes32 h = T.hashAction(nonce, T.UNPAUSE, address(0), lifts);
        assert(ecrecover(T.digest(m.domainSeparator(), h), g.v, g.r, g.s) == a);
    }

    /// Only these functions touch the queues: a stranger changes nothing, whatever it calls.
    function check_strangersCantTouchTheQueue(Start memory x, address caller, uint8 f, uint256 n) public {
        vm.assume(caller != MSGR && caller != address(m));
        deploy(one(address(1)));
        begin(x);
        bytes memory data = f == 0
            ? abi.encodeCall(m.applyUpgrade, ())
            : f == 1 ? abi.encodeCall(m.applySet, ()) : f == 2 ? abi.encodeCall(m.applySetting, (n)) : abi.encodeCall(m.onUpgrade, ());
        vm.prank(caller);
        (bool ok,) = address(m).call(data);
        assert(!ok || f > 2);
        (uint256 qn,, uint64 at_,) = queuedUpgrade();
        (bytes32 h,, uint64 sAt,,) = m.nextSet();
        assert(qn == x.u.nonce && at_ == x.u.readyAt && h == x.s.hash && sAt == x.s.readyAt);
    }
}

// ------------------------------------------------------ SteemVM: votes, waits, nonces

contract FVotes is SvmBridgeVotes {
    function setup(address hub_, address custody_) external {
        (hub, custody, raiseDelay, upgradeDelay) = (hub_, SvmBridgeCustody(custody_), 48 hours, 47 hours);
    }

    function put(Action calldata a) external {
        _actions.push(a);
    }

    function putPauses(uint256 p, uint256 l) external {
        (pauseNonce, lifted) = (p, l);
    }
}

contract Caps {
    uint256 public capOf_;
    uint256 public lim_;

    constructor(uint256 c, uint256 l) {
        (capOf_, lim_) = (c, l);
    }

    function capOf(uint32) external view returns (uint256) {
        return capOf_;
    }

    function dailyLimitOf(uint32) external view returns (uint256) {
        return lim_;
    }
}

contract VotesHalmos is Test {
    FVotes votes;
    BridgeProxy target;
    address code;
    address code2;

    // This contract is the hub.
    bool public paused;
    uint64 public pausedAt;

    struct A {
        uint8 kind;
        uint40 createdAt;
        uint40 passedAt;
        bool applied;
        bool carried;
        uint256 value;
    }

    function deploy(uint256 cap, uint256 lim) internal {
        vm.warp(NOW_);
        votes = new FVotes();
        votes.setup(address(this), address(new Caps(cap, lim)));
        (code, code2) = (address(new SvmBridgeFees()), address(new SvmBridgeFees()));
        target = new BridgeProxy(code, address(this), address(0), abi.encodeCall(SvmBridgeFees.init, (address(this), address(1), 0, 0)));
    }

    function put(A memory a, address t) internal {
        votes.put(SvmBridgeVotes.Action(a.kind, t, a.createdAt, a.passedAt, a.applied, a.carried, a.value));
    }

    function state(uint40 time, bool p, uint40 pAt) internal {
        vm.assume(time >= NOW_ && pAt <= time);
        vm.warp(time);
        (paused, pausedAt) = (p, pAt);
    }

    /// An upgrade: only passed, only once, only 47 hours after it passed, within 21 days, and only if it was proposed after the
    /// last pause. The one that names the code in use needs no wait.
    function check_localUpgradeNeverEarly(A memory a, bool other, uint40 time, bool p, uint40 pAt) public {
        deploy(0, 0);
        (a.kind, a.value) = (T.UPGRADE_LOCAL, uint160(other ? code2 : code));
        put(a, address(target));
        state(time, p, pAt);
        vm.assume(a.createdAt <= time && a.passedAt <= time);
        (bool ok,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        bool may = a.passedAt != 0 && !a.applied && uint256(time) <= uint256(a.createdAt) + 21 days && a.createdAt > pAt
            && (!other || time >= uint256(a.passedAt) + 47 hours);
        assert(ok == may);
        if (!ok) return;
        (bool again,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        assert(!again);
    }

    /// A pause proposed or passed after an upgrade or raise was proposed kills it: no signature, no effect, not open.
    function check_pauseEndsUpgradesAndRaises(A memory a, uint8 k, uint40 time, uint40 pAt, uint256 cap, uint256 lim) public {
        deploy(cap, lim);
        a.kind = k == 0 ? T.UPGRADE_LOCAL : k == 1 ? T.UPGRADE_REMOTE : k == 2 ? T.SET_CAP : T.SET_DAILY_LIMIT;
        if (k == 2) vm.assume(a.value > cap);
        if (k > 2) vm.assume(a.value > lim);
        put(a, address(target));
        state(time, false, pAt); // even after the unpause
        vm.assume(a.createdAt <= pAt);
        (bool t,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        (bool s,) = address(votes).call(abi.encodeCall(votes.toSign, (1)));
        assert(!t && !s && !votes.isOpen(1));
    }

    /// A newer vote for the code in use stops an older upgrade of the same contract, for good.
    function check_cancelStopsTheOlderUpgrade(A memory a, A memory b, uint40 time, uint32 later) public {
        deploy(0, 0);
        (a.kind, a.value, b.kind, b.value) = (T.UPGRADE_LOCAL, uint160(code2), T.UPGRADE_LOCAL, uint160(code));
        put(a, address(target));
        put(b, address(target));
        state(time, false, 0);
        vm.assume(a.createdAt <= b.createdAt && b.createdAt <= time);
        votes.take(2);
        (bool ok,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        vm.warp(uint256(time) + later);
        (bool ok2,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        (bool s,) = address(votes).call(abi.encodeCall(votes.toSign, (1)));
        assert(!ok && !ok2 && !s);
    }

    /// The same if the newer one was only carried to BNB (UPGRADE_REMOTE), whatever contract each names.
    function check_carriedStopsTheOlder(A memory a, A memory b, address ta, address tb, uint40 time) public {
        deploy(0, 0);
        (a.kind, b.kind) = (T.UPGRADE_REMOTE, T.UPGRADE_REMOTE);
        put(a, ta);
        put(b, tb);
        state(time, false, 0);
        votes.carry(2);
        (bool s,) = address(votes).call(abi.encodeCall(votes.toSign, (1)));
        assert(!s && !votes.isOpen(1));
    }

    /// Every other kind: passed, not applied, in time; the slow ones only after 48 hours; no raise while paused.
    function check_takeRules(A memory a, address t, uint40 time, bool p, uint40 pAt, uint256 cap, uint256 lim) public {
        vm.assume(a.kind != T.UPGRADE_LOCAL);
        deploy(cap, lim);
        put(a, t);
        state(time, p, pAt);
        vm.assume(a.createdAt <= time && a.passedAt <= time);
        votes.take(1);
        assert(a.passedAt != 0 && !a.applied && uint256(time) <= uint256(a.createdAt) + 21 days);
        if (a.kind == T.ADD_RPC || a.kind == T.SET_MESSENGER_MIN_BALANCE || a.kind == T.SET_BRIDGE_FEE) {
            assert(time >= uint256(a.passedAt) + 48 hours);
        }
        if ((a.kind == T.SET_CAP && a.value > cap) || (a.kind == T.SET_DAILY_LIMIT && a.value > lim)) {
            assert(!p && a.createdAt > pAt);
        }
        if (a.kind == T.UPGRADE_REMOTE) assert(a.createdAt > pAt);
        (bool again,) = address(votes).call(abi.encodeCall(votes.take, (1)));
        assert(!again);
    }

    /// Signing windows: a pause for a day, everything else for a week, and 21 days in all.
    function check_signingWindow(A memory a, address t, uint40 time, bool p, uint40 pAt, uint256 pn, uint256 lifted) public {
        deploy(type(uint256).max, type(uint256).max);
        votes.putPauses(pn, lifted);
        put(a, t);
        state(time, p, pAt);
        vm.assume(a.createdAt <= time);
        (, uint8 kind) = votes.toSign(1);
        assert(kind == a.kind && time <= uint256(a.createdAt) + 21 days);
        if (a.passedAt == 0) assert(time <= uint256(a.createdAt) + (a.kind == T.PAUSE ? 1 days : 7 days));
        if (a.kind == T.PAUSE) assert(((uint256(a.createdAt) << 32) | 1) > lifted);
        if (a.kind == T.UNPAUSE) assert(a.value >= pn);
    }

    /// Passing counts once, and only for the hub.
    function check_passOnce(A memory a, address t, address caller) public {
        deploy(0, 0);
        put(a, t);
        vm.prank(caller);
        (bool ok, bytes memory out) = address(votes).call(abi.encodeCall(votes.pass, (1)));
        assert(ok == (caller == address(this)));
        if (!ok) return;
        assert(abi.decode(out, (bool)) == (a.passedAt == 0));
        assert(!votes.pass(1));
    }

    /// Nonces: a later vote always has a higher one, and no two are equal. The number may use 32 bits.
    function check_noncesIncrease(uint64 t1, uint64 t2, uint32 n1, uint32 n2) public pure {
        vm.assume(t1 <= t2 && n1 < n2);
        assert(T.nonceAt(t1, n1) < T.nonceAt(t2, n2));
        assert(T.timeOf(T.nonceAt(t1, n1)) == t1 && uint32(T.nonceAt(t1, n1)) == n1);
    }
}

// ----------------------------------------------------------------------- fees

contract FakeSets {
    SvmBridgeSets.SetData internal d;
    bytes32 public constant activeHash = bytes32(uint256(5));

    function put(address[3] calldata who, uint16[3] calldata w) external {
        (d.signers, d.operators) = (new address[](3), new address[](3));
        d.weights = new uint16[](3);
        for (uint256 i; i < 3; ++i) {
            (d.signers[i], d.operators[i], d.weights[i]) = (who[i], who[i], w[i]);
        }
    }

    function getSet(bytes32) external view returns (SvmBridgeSets.SetData memory) {
        return d;
    }

    function memberOf(address s) external view returns (address, uint16) {
        for (uint256 i; i < 3; ++i) {
            if (d.signers[i] == s) return (s, d.weights[i]);
        }
        return (s, 0);
    }
}

contract FFees is SvmBridgeFees {
    function setup(address hub_, address treasury_, uint256 bps, uint256 fee) external {
        (hub, treasury, bridgeFeeBps, messengerFee) = (hub_, treasury_, bps, fee);
    }

    function putPool(uint32 asset, uint256 v) external {
        validatorPool[asset] = v;
    }

    function putReport(address who, uint128 fee, uint64 at) external {
        reports[who] = Report(fee, at);
    }

    function putOwed(address who, uint32 asset, uint256 v) external {
        owed[who][asset] = v;
    }
}

contract FeesHalmos is Test {
    FFees f;
    FakeSets public sets; // this contract is the hub
    address constant TREASURY = address(0x7EA);
    address constant MSGR = address(0x4E1);
    address constant V0 = address(0xA0);
    address constant V1 = address(0xA1);
    address constant V2 = address(0xA2);

    function setUp() public {
        vm.warp(NOW_);
        f = new FFees();
        sets = new FakeSets();
        f.setup(address(this), TREASURY, 10, 1);
    }

    function weights(uint16 a, uint16 b, uint16 c) internal {
        vm.assume(a > 0 && b > 0 && c > 0 && uint256(a) + b + c == 10_000);
        sets.put([V0, V1, V2], [a, b, c]);
    }

    /// The bridge fee is at most 1%, and what arrives plus the fee is what was sent. Up to the highest amount and fee allowed.
    function check_quoteAddsUp(uint128 amount, uint16 bps) public {
        vm.assume(bps <= 100);
        f.setup(address(this), TREASURY, bps, 1);
        (uint256 arrives, uint256 fee,) = f.quote(amount);
        assert(arrives + fee == amount && fee <= amount);
        assert(f.charge(amount, 1) == fee);
        if (amount > 0) assert(arrives > 0);
    }

    /// Too little for the messenger is refused, exactly the minimum isn't.
    function check_chargeFloor(uint256 least, uint256 given) public {
        f.setup(address(this), TREASURY, 10, least);
        (bool ok,) = address(f).call(abi.encodeCall(f.charge, (1e18, given)));
        assert(ok == (given >= least));
    }

    /// Booking a delivery credits exactly the bridge fee in its token and exactly the messenger fee in STEEM.
    function check_partsAddUp(uint128 fee, uint128 forMessenger, uint32 asset, bool same) public {
        address who = same ? TREASURY : MSGR; // the treasury may be a messenger too
        f.deliveredBy(who, asset, fee, forMessenger);
        uint256 t = f.owed(TREASURY, asset);
        uint256 m = same ? 0 : f.owed(MSGR, asset);
        uint256 all = t + m + f.validatorPool(asset);
        assert(all == uint256(fee) + (asset == 0 ? forMessenger : 0));
        if (asset != 0) assert(f.owed(who, 0) == forMessenger);
        if (!same && asset != 0) assert(m >= t && m >= f.validatorPool(asset)); // rounding goes to the messenger
    }

    /// Only the hub books and takes.
    function check_onlyHubBooks(address caller, uint32 asset, uint256 v) public {
        vm.assume(caller != address(this) && caller != TREASURY);
        f.putOwed(MSGR, asset, v);
        f.putPool(asset, v);
        vm.etch(address(f), address(new SvmBridgeFees()).code); // the real code, without the helpers above
        bytes memory data = hsvm.createCalldata("SvmBridgeFees");
        vm.assume(bytes4(data) != SvmBridgeFees.reportFee.selector); // see check_middle
        vm.prank(caller);
        (bool ok,) = address(f).call(data);
        ok;
        assert(f.owed(MSGR, asset) == v && f.validatorPool(asset) == v && f.owed(caller, asset) == (caller == MSGR ? v : 0));
        assert(f.treasury() == TREASURY && f.bridgeFeeBps() == 10 && f.messengerFee() == 1);
    }

    /// Splitting any amount by any weights: what the three validators get and what stays add up to what was there. (How little
    /// stays, that it can't revert, and up to 100 validators: math-proofs.py.)
    function check_splitNeverGivesMore(uint128 pool, uint16 a, uint16 b, uint16 c) public {
        weights(a, b, c);
        f.putPool(1, pool);
        f.putOwed(MSGR, 1, 1);
        f.take(MSGR, 1);
        uint256 all = f.validatorPool(1);
        unchecked {
            all += f.owed(V0, 1) + f.owed(V1, 1) + f.owed(V2, 1);
        }
        assert(all == pool);
    }

    /// take gives exactly what is owed, to the account's payee, once.
    function check_takeOnce(uint32 asset, uint256 v, uint32 other, uint256 w, address payee) public {
        vm.assume(other != asset);
        f.putOwed(MSGR, asset, v);
        f.putOwed(MSGR, other, w);
        vm.prank(MSGR);
        f.setPayee(payee);
        (address to, uint256 amount) = f.take(MSGR, asset);
        assert(amount == v && v != 0 && to == (payee == address(0) ? MSGR : payee));
        assert(f.owed(MSGR, asset) == 0 && f.owed(MSGR, other) == w);
        (bool again,) = address(f).call(abi.encodeCall(f.take, (MSGR, asset)));
        assert(!again);
    }

    /// The messenger fee: with less than half of the reported weight, one validator can't move it outside what the others
    /// reported. It needs 6700 of the weight, and reports older than a day don't count.
    function check_middle(uint128 r0, uint128 r1, uint128 r2, uint40 t0, uint40 t1, uint16 a, uint16 b, uint16 c) public {
        weights(a, b, c);
        vm.assume(t0 <= NOW_ && t1 <= NOW_);
        f.putReport(V0, r0, t0);
        f.putReport(V1, r1, t1);
        vm.prank(V2);
        f.reportFee(r2);
        bool in0 = t0 != 0 && NOW_ <= uint256(t0) + 1 days;
        bool in1 = t1 != 0 && NOW_ <= uint256(t1) + 1 days;
        uint256 total = uint256(c) + (in0 ? a : 0) + (in1 ? b : 0);
        uint256 m = f.messengerFee();
        if (total < 6_700) assert(m == 1);
        else assert(m == r2 || (in0 && m == r0) || (in1 && m == r1));
        if (total < 6_700 || uint256(c) * 2 >= total) return;
        uint256 lo = in0 && (!in1 || r0 < r1) ? r0 : r1;
        uint256 hi = in0 && (!in1 || r0 > r1) ? r0 : r1;
        assert(m >= lo && m <= hi);
    }
}

/// The fee book and custody together: every fee that the book owes is there, and paying them leaves the locked part alone.
/// (The last validator is left unpaid, to see that its part stays.)
contract FeesInCustodyHalmos is Test {
    FFees f;
    FakeSets public sets;
    SvmBridgeCustody c;
    address constant TREASURY = address(0x7EA);
    address constant MSGR = address(0x4E1);

    function setUp() public {
        vm.warp(NOW_);
        f = new FFees();
        sets = new FakeSets();
        sets.put([address(0xA0), address(0xA1), address(0xA2)], [uint16(5_000), 2_500, 2_500]);
        f.setup(address(this), TREASURY, 100, 1);
        address[] memory a = new address[](1);
        (uint256[] memory caps, uint256[] memory lims) = (new uint256[](1), new uint256[](1));
        (caps[0], lims[0]) = (type(uint128).max, type(uint128).max);
        c = SvmBridgeCustody(
            address(
                new BridgeProxy(
                    address(new SvmBridgeCustody()),
                    address(this),
                    address(0x60),
                    abi.encodeCall(SvmBridgeCustody.init, (address(this), address(0x60), 48 hours, a, caps, lims, new bool[](1)))
                )
            )
        );
    }

    function pay(address who) internal {
        (bool ok, bytes memory out) = address(f).call(abi.encodeCall(f.take, (who, 0)));
        if (!ok) return; // nothing owed
        (address to, uint256 amount) = abi.decode(out, (address, uint256));
        (bool paid,) = address(c).call(abi.encodeCall(c.payFee, (0, to, amount)));
        assert(paid); // custody always has it
    }

    /// Any amount and messenger fee; the bridge fee is one of six, chosen for their rounding.
    function check_everyFeeIsThere(uint96 amount, uint8 n, uint96 fee, bool raised) public {
        uint256 bridgeFee = n == 0 ? 0 : n == 1 ? 1 : n == 2 ? 3 : n == 3 ? 39_999 : n == 4 ? 40_003 : 1e18 + 7;
        vm.assume(amount > 0);
        vm.deal(address(this), type(uint128).max);
        c.lock{value: uint256(amount) + bridgeFee + fee}(0, address(1), amount, bridgeFee, fee);
        if (raised) c.addFees{value: 7}();
        f.deliveredBy(MSGR, 0, bridgeFee, uint256(fee) + (raised ? 7 : 0));
        pay(TREASURY);
        pay(MSGR);
        pay(address(0xA0));
        pay(address(0xA1));
        assert(c.locked(0) == amount && c.fees(0) == f.validatorPool(0) + f.owed(address(0xA2), 0) && address(c).balance == amount + c.fees(0));
    }
}

// ------------------------------------------------------------ the dollar minimum

contract FTokens is SvmBridgeTokens {
    function setup(address custody_, uint256 usd, uint8 decimals, uint256 min, bytes32 feed, uint256 rate) external {
        (custody, remoteChainId, remoteVault, minUsd) = (SvmBridgeCustody(custody_), 56, address(0xFA), usd);
        Row storage r = _rows.push();
        (r.info.chainId, r.info.decimals, r.minAmount, r.listed, r.open) = (uint64(block.chainid), decimals, min, true, true);
        priceRule[0] = PriceRule(feed, rate);
    }

    function close() external {
        _rows[0].open = false;
    }
}

contract FakePrices {
    uint256 public rate;
    uint256 public time;
    uint256 public mode; // 0 answers, 1 reverts, 2 answers too little

    function put(uint256 r, uint256 t, uint256 m) external {
        (rate, time, mode) = (r, t, m);
    }

    function getPrice(string calldata) external view returns (uint256, uint256, uint256) {
        if (mode == 1) revert();
        if (mode == 2) {
            assembly {
                return(0, 64)
            }
        }
        return (rate, 1, time);
    }
}

contract MinimumHalmos is Test {
    FTokens t;
    address constant PRICES = 0x0000000000000000000000000000000000000902;

    function deploy(uint256 usd, uint8 dec, uint256 min, uint256 rate, uint256 price, uint256 at_, uint256 mode) internal {
        vm.warp(NOW_);
        vm.etch(PRICES, type(FakePrices).runtimeCode);
        FakePrices(PRICES).put(price, at_, mode);
        t = new FTokens();
        t.setup(address(new Caps(type(uint128).max, type(uint128).max)), usd, dec, min, "S", rate);
    }

    function ten(uint8 dec) internal pure returns (uint256 x) {
        x = 1;
        for (uint256 i; i < 18; ++i) {
            if (i < dec) x *= 10;
        }
    }

    /// A solver can't divide by a free number, so these are cases, up to the highest dollars, rate and decimals allowed.
    function pick(uint8 n) internal pure returns (uint256 usd, uint256 rate, uint8 dec) {
        if (n == 0) return (1, 1, 0);
        if (n == 1) return (5e18, 4e15, 18);
        if (n == 2) return (1_000e18, 1, 18);
        return (1_000e18, type(uint128).max, 18);
    }

    /// For the lowest and the highest price that counts, any price that doesn't, and any fixed minimum and answer of the
    /// price feed, it answers. No overflow anywhere. (Prices in between: math-proofs.py.)
    function check_minimumNeverReverts(uint128 min, uint8 n, uint256 price, uint40 at_, uint8 mode) public {
        (uint256 usd, uint256 rate, uint8 dec) = pick(n);
        if (price != 0 && price <= type(uint128).max) price = price == 1 ? 1 : type(uint128).max;
        deploy(usd, dec, min, rate, price, at_, mode);
        (bool ok, bytes memory out) = address(t).staticcall(abi.encodeCall(t.minimumOf, (0)));
        assert(ok && abi.decode(out, (uint256)) >= min);
    }

    /// No price that is usable: exactly the fixed minimum.
    function check_noPriceFixedMinimum(uint256 usd, uint128 min, bool noRate, uint256 price, uint64 at_, uint8 mode) public {
        vm.assume(usd <= 1_000e18);
        uint256 rate = noRate ? 0 : 1e18;
        vm.assume(
            usd == 0 || rate == 0 || price == 0 || price > type(uint128).max || at_ > NOW_ || uint256(at_) + 1 days < NOW_ || mode == 1
                || mode == 2
        );
        deploy(usd, 18, min, rate, price, at_, mode);
        assert(t.minimumOf(0) == min);
    }

    /// A price up to a day old is used. The last second counts, the next one doesn't.
    function check_staleRule(uint128 price, uint40 at_) public {
        deploy(5e18, 18, 0, 1e18, price, at_, 0);
        assert(t.priceNow("S") == (at_ <= NOW_ && NOW_ - at_ <= 1 days ? price : 0));
    }

    /// Any amount that passes is worth at least the minimum, exactly: amount * price * rate >= minUsd * 10^(18 + decimals).
    function worth(uint256 amount, uint256 usd, uint256 rate, uint256 price, uint8 dec) internal {
        deploy(usd, dec, 1, rate, price, NOW_, 0);
        t.checkOut(0, address(0xB0B), amount, address(0x31));
        unchecked {
            assert(amount * price * rate >= usd * 1e18 * ten(dec));
        }
    }

    /// Prices and rates that divide the minimum evenly or not: the numbers are concrete, the amount isn't.
    function check_worthConcretePrices(uint128 amount) public {
        worth(amount, 5e18, 1e18, 123_456_789_012_345_678, 18); // STEEM at 0.1235 dollars
    }

    function check_worthConcretePrices2(uint128 amount) public {
        worth(amount, 5e18, 4e15, 100_000_000_000_000_003, 18); // SHERPA
    }

    function check_worthConcretePrices3(uint128 amount) public {
        worth(amount, 1_000e18, 1, type(uint128).max, 0);
    }

    /// Below the minimum is always refused, whatever the minimum came out as; so are zero, the bridge's own addresses and a closed token.
    function check_checkOut(uint128 min, uint256 amount, address to, bool closed) public {
        deploy(0, 18, min, 0, 0, 0, 0);
        if (closed) t.close();
        (bool ok,) = address(t).staticcall(abi.encodeCall(t.checkOut, (0, to, amount, address(0x31))));
        assert(
            ok == (!closed && amount != 0 && amount <= type(uint128).max && amount >= min && to != address(0) && to != address(0x31)
                    && to != address(0xFA))
        );
    }
}

// --------------------------------------------------------- limits of "none", claims

contract Refuses {
    receive() external payable {
        revert();
    }

    function claim(SvmBridgeCustody c, address to) external {
        c.claim(to);
    }
}

/// Takes the claim and asks for it again from inside.
contract Greedy {
    SvmBridgeCustody c;
    bool on;

    constructor(SvmBridgeCustody c_) {
        c = c_;
    }

    function go() external {
        on = true;
        c.claim(address(this));
    }

    receive() external payable {
        if (!on) revert();
        (bool ok,) = address(c).call(abi.encodeCall(c.claim, (address(this))));
        assert(!ok);
    }
}

contract NoneHalmos is Test {
    SvmBridgeCustody c;
    uint256 constant NONE = type(uint128).max;

    function setUp() public {
        vm.warp(NOW_);
        address[] memory a = new address[](1);
        (uint256[] memory caps, uint256[] memory lims) = (new uint256[](1), new uint256[](1));
        (caps[0], lims[0]) = (NONE, NONE);
        c = SvmBridgeCustody(
            address(
                new BridgeProxy(
                    address(new SvmBridgeCustody()),
                    address(this),
                    address(0x60),
                    abi.encodeCall(SvmBridgeCustody.init, (address(this), address(0x60), 48 hours, a, caps, lims, new bool[](1)))
                )
            )
        );
    }

    /// With no limits, two locks and two releases of any size up to 2^126 always go through, in one hour or three hours apart.
    function check_noneNeverBlocks(uint256 x, uint256 y, uint256 p, uint256 q, bool later) public {
        vm.assume(x > 0 && y > 0 && x < 2 ** 126 && y < 2 ** 126 && p <= x + y && q <= x + y - p);
        vm.deal(address(this), x + y);
        c.lock{value: x}(0, address(1), x, 0, 0);
        (bool a,) = address(c).call{value: y}(abi.encodeCall(c.lock, (0, address(1), y, 0, 0)));
        assert(a);
        vm.warp(NOW_ + 25 hours); // the locks don't count anymore, so only the limit is left
        released(p);
        if (later) vm.warp(NOW_ + 28 hours);
        released(q);
        assert(address(0xB0B).balance == p + q && c.locked(0) == x + y - p - q);
    }

    /// Halmos lets gasleft() be anything, so the one refusal that depends on it (NotEnoughGas) is left out.
    function released(uint256 v) internal {
        (bool a, bytes memory out) = address(c).call(abi.encodeCall(c.release, (0, address(0xB0B), v)));
        vm.assume(a || bytes4(out) != SvmBridgeCustody.NotEnoughGas.selector);
        assert(a);
    }

    /// "None" is a real number, not a switch: the cap still stops the sum from passing 2^128 - 1 (Halmos allows
    /// balances up to 2^128, so the first refused sum is reached).
    function check_noneIsMaxAmount(uint256 x, uint256 y) public {
        vm.assume(x > 0 && x <= NONE && y > 0 && y <= NONE);
        vm.deal(address(this), 2 ** 128);
        c.lock{value: x}(0, address(1), x, 0, 0);
        (bool ok,) = address(c).call{value: y}(abi.encodeCall(c.lock, (0, address(1), y, 0, 0)));
        assert(ok == (x + y <= NONE));
    }

    /// Voting a limit in counts at once; voting it out again waits 48 hours.
    function check_noneAfterALimit(uint128 v, uint32 later) public {
        vm.assume(v < NONE);
        c.setDailyLimit(0, v);
        assert(c.dailyLimitOf(0) == v);
        c.setDailyLimit(0, NONE);
        vm.warp(NOW_ + uint256(later));
        assert(c.dailyLimitOf(0) == (later >= 48 hours ? NONE : v));
    }

    /// STEEM a recipient refuses: the books still match the balance, only it can claim, once, and nobody else's share moves.
    function check_refusedThenClaimed(uint96 x, uint96 p, uint96 fee, address stranger) public {
        vm.assume(x > 0 && p > 0);
        Refuses r = new Refuses();
        vm.assume(stranger != address(r) && stranger != address(c));
        vm.deal(address(this), uint256(x) + fee);
        c.lock{value: uint256(x) + fee}(0, address(1), x, 0, fee);
        c.release(0, address(r), p);
        assert(p <= x && c.unclaimed(address(r)) == p && c.locked(0) == uint256(x) - p);
        assert(address(c).balance == c.locked(0) + c.fees(0) + p);
        vm.prank(stranger);
        (bool ok,) = address(c).call(abi.encodeCall(c.claim, (address(0xB0B))));
        assert(!ok);
        r.claim(c, address(0xB0B));
        assert(address(0xB0B).balance == p && c.unclaimed(address(r)) == 0 && address(c).balance == c.locked(0) + c.fees(0));
        (ok,) = address(r).call(abi.encodeCall(r.claim, (c, address(0xB0B))));
        assert(!ok);
    }

    function check_claimCantBeReentered(uint96 x, uint96 p) public {
        vm.assume(p > 0 && p <= x);
        Greedy g = new Greedy(c);
        vm.deal(address(this), x);
        c.lock{value: x}(0, address(1), x, 0, 0);
        c.release(0, address(g), p);
        g.go();
        assert(address(g).balance == p && c.unclaimed(address(g)) == 0 && address(c).balance == uint256(x) - p);
    }

    /// A claim that fails (the address refuses) keeps the right to it.
    function check_failedClaimKeepsIt(uint96 x, uint96 p) public {
        vm.assume(p > 0 && p <= x);
        Refuses r = new Refuses();
        vm.deal(address(this), x);
        c.lock{value: x}(0, address(1), x, 0, 0);
        c.release(0, address(r), p);
        (bool ok,) = address(r).call(abi.encodeCall(r.claim, (c, address(r))));
        assert(!ok && c.unclaimed(address(r)) == p);
    }
}
