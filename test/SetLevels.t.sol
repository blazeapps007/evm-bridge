// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// How a validator set gets into effect on BNB depends on the weight that signed it: two thirds after 28 days, 75% after
/// `setDelay`, and 90% after the same wait, but then no pause can stop it.
contract SetLevelsTest is BaseTest {
    BridgeMinter internal m;
    T.ValidatorSet internal cur;
    uint256[] internal keys;
    uint256 internal pauses;

    function setUp() public override {
        super.setUp();
        // The first 1, 2, … of them hold 6666, 6667, 7499, 7500, 8999, 9000 and 10000.
        uint16[7] memory w = [6666, 1, 832, 1, 1499, 1, 1000];
        uint256[] memory k = new uint256[](7);
        address[] memory a = new address[](7);
        for (uint256 i; i < 7; ++i) {
            (address who_, uint256 key) = makeAddrAndKey(string.concat("level-", vm.toString(i)));
            uint256 at_ = i;
            for (; at_ > 0 && a[at_ - 1] > who_; --at_) {
                (a[at_], k[at_]) = (a[at_ - 1], k[at_ - 1]);
            }
            (a[at_], k[at_]) = (who_, key);
        }
        uint16[] memory weights = new uint16[](7);
        for (uint256 i; i < 7; ++i) {
            weights[i] = w[i];
        }
        cur = T.ValidatorSet(setNo(1), a, weights);
        keys = k;
        m = deploy(6 hours);
    }

    function deploy(uint256 setDelay) internal returns (BridgeMinter n) {
        T.Token[] memory none = new T.Token[](0);
        uint256[4] memory d = [uint256(48 hours), 48 hours, 48 hours, setDelay];
        vm.chainId(REMOTE);
        (n,) = newMinter(address(this), cur, address(hub), address(custody), LOCAL, none, d);
        uint256 nonce = T.nonceAt(vm.getBlockTimestamp(), 1);
        T.Sig[] memory s = signed(n, T.hashAction(nonce, T.ADD_MESSENGER, address(this), 0), 7);
        n.addMessenger(nonce, address(this), cur, s);
    }

    function signed(BridgeMinter to, bytes32 h, uint256 count) internal view returns (T.Sig[] memory s) {
        bytes32 d = T.digest(to.domainSeparator(), h);
        s = new T.Sig[](count);
        for (uint256 i; i < count; ++i) {
            (uint8 v, bytes32 r, bytes32 t) = vm.sign(keys[i], d);
            s[i] = T.Sig(uint16(i), v, r, t);
        }
    }

    function make(string memory member) internal returns (T.ValidatorSet memory n) {
        n = T.ValidatorSet(nextNo(cur.nonce), new address[](1), new uint16[](1));
        (n.signers[0], n.weights[0]) = (makeAddr(member), 10_000);
    }

    function queue(T.ValidatorSet memory next, uint256 count) internal {
        m.updateValidatorSet(next, cur, signed(m, T.hashSetStruct(next), count));
    }

    function queueRefused(T.ValidatorSet memory next, uint256 count) internal {
        T.Sig[] memory s = signed(m, T.hashSetStruct(next), count);
        vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
        m.updateValidatorSet(next, cur, s);
    }

    function pause_() internal {
        uint256 nonce = T.nonceAt(vm.getBlockTimestamp(), 100 + ++pauses);
        m.pause(nonce, cur, signed(m, T.hashAction(nonce, T.PAUSE, address(0), 0), 3));
    }

    function waiting(T.ValidatorSet memory s, uint8 level, uint256 readyAt) internal view {
        (bytes32 h, uint64 nonce, uint64 ready, address carrier, uint8 l) = m.nextSet();
        assertEq(h, T.setHash(s));
        assertEq(nonce, s.nonce);
        assertEq(ready, readyAt);
        assertEq(carrier, address(this));
        assertEq(l, level);
    }

    function nothingWaits() internal view {
        (bytes32 h,, uint64 ready,, uint8 level) = m.nextSet();
        assertTrue(h == 0 && ready == 0 && level == 0);
    }

    function test_weightDecidesWaitAndLevel() public {
        T.ValidatorSet memory next = make("next");
        T.Sig[] memory s = signed(m, T.hashSetStruct(next), 1);
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 6666, 6667));
        m.updateValidatorSet(next, cur, s);
        uint8[8] memory level = [0, 0, 1, 1, 2, 2, 3, 3];
        uint256 snap = vm.snapshotState();
        for (uint256 count = 2; count < 8; ++count) {
            queue(next, count);
            uint256 ready = block.timestamp + (level[count] == 1 ? 28 days : 6 hours);
            waiting(next, level[count], ready);
            vm.warp(ready - 1);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            m.applySet();
            vm.warp(ready);
            m.applySet();
            assertEq(m.setHash(), T.setHash(next));
            nothingWaits();
            vm.revertToState(snap);
        }
    }

    function test_onlyThreeQuartersToNinetyPercentEndWithAPause() public {
        T.ValidatorSet memory next = make("next");
        uint256 t = block.timestamp;
        for (uint256 count = 2; count < 6; ++count) {
            queue(next, count);
            pause_();
            nothingWaits();
        }
        queue(next, 6);
        pause_();
        pause_();
        waiting(next, 3, t + 6 hours);
        vm.warp(t + 6 hours);
        m.applySet(); // paused or not
        assertTrue(m.paused());
        assertEq(m.setHash(), T.setHash(next));
    }

    /// Only more weight takes the place, whatever the time the set was made.
    function test_strongerSetTakesThePlace() public {
        T.ValidatorSet memory a = make("a");
        uint256 t = vm.getBlockTimestamp();
        queue(a, 2);
        vm.warp(t + 10);
        T.ValidatorSet memory b = make("b");
        queueRefused(a, 3);
        queueRefused(b, 3);
        queue(b, 4);
        waiting(b, 2, t + 10 + 6 hours);
        queueRefused(a, 5);
        queueRefused(a, 2);
        vm.warp(t + 20);
        queueRefused(make("c"), 5); // newer, but no more weight
        queue(a, 6); // older, but 90%
        waiting(a, 3, t + 20 + 6 hours);
        queueRefused(b, 5);
        queue(b, 6); // 90% too, and newer
        waiting(b, 3, t + 20 + 6 hours);
        queueRefused(a, 7);
        queueRefused(b, 7);
    }

    /// The signatures that were missing arrive later: the wait goes on, or gets shorter.
    function test_moreSignaturesForTheSameSet() public {
        T.ValidatorSet memory a = make("a");
        uint256 t = vm.getBlockTimestamp();
        queue(a, 2);
        vm.warp(t + 1 hours);
        queue(a, 4);
        waiting(a, 2, t + 7 hours);
        vm.warp(t + 3 hours);
        queue(a, 6);
        waiting(a, 3, t + 7 hours);
        pause_();
        waiting(a, 3, t + 7 hours);
    }

    /// Just before the long wait is over, more signatures don't start a new one.
    function test_lateSignaturesDontDelayASlowSet() public {
        T.ValidatorSet memory a = make("a");
        uint256 t = vm.getBlockTimestamp();
        vm.warp(t + 13 days);
        T.ValidatorSet memory b = make("b");
        queue(b, 2);
        vm.warp(t + 13 days + 14 days);
        queue(b, 4);
        waiting(b, 2, t + 27 days + 6 hours);
        a.nonce = b.nonce;
        vm.warp(t + 27 days + 5 hours);
        T.Sig[] memory s = signed(m, T.hashSetStruct(b), 6);
        vm.expectRevert(BridgeMinter.Expired.selector); // two weeks after it was made
        m.updateValidatorSet(b, cur, s);
    }

    function test_oldAndFutureSetsAreRefused() public {
        uint256 t = vm.getBlockTimestamp();
        T.ValidatorSet memory next = make("next");
        T.Sig[] memory s = signed(m, T.hashSetStruct(next), 7);
        vm.warp(t + 14 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        m.updateValidatorSet(next, cur, s);
        vm.warp(t - 1 hours - 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        m.updateValidatorSet(next, cur, s);
        vm.warp(t - 1 hours);
        uint256 snap = vm.snapshotState();
        m.updateValidatorSet(next, cur, s);
        vm.revertToState(snap);
        vm.warp(t + 14 days);
        m.updateValidatorSet(next, cur, s);
    }

    function test_neverFasterThanTheNormalWait() public {
        m = deploy(40 days);
        T.ValidatorSet memory next = make("next");
        queue(next, 2);
        waiting(next, 1, vm.getBlockTimestamp() + 40 days);
    }

    function test_shortWaitOnTestChainsOnly() public {
        vm.chainId(97);
        T.ValidatorSet memory next = make("next");
        queueOnTestChain(next);
    }

    /// Signatures are bound to a chain, but the contract keeps the one it was made for.
    function queueOnTestChain(T.ValidatorSet memory next) private {
        uint256[4] memory d = [uint256(1), 1, 1, 60];
        T.Token[] memory none = new T.Token[](0);
        (BridgeMinter n,) = newMinter(address(this), cur, address(hub), address(custody), 81631, none, d);
        uint256 nonce = T.nonceAt(vm.getBlockTimestamp(), 1);
        n.addMessenger(nonce, address(this), cur, signed(n, T.hashAction(nonce, T.ADD_MESSENGER, address(this), 0), 7));
        n.updateValidatorSet(next, cur, signed(n, T.hashSetStruct(next), 2));
        (,, uint64 ready,, uint8 level) = n.nextSet();
        assertEq(level, 1);
        assertEq(ready, vm.getBlockTimestamp() + 30 minutes);
    }

    // ------------------------------------------------------------------ SteemVM

    /// Two thirds signed: from then on it counts as agreed, and nobody replaces it after an hour.
    function test_hubKeepsASetTwoThirdsSigned() public {
        vm.chainId(LOCAL);
        vm.warp(vm.getBlockTimestamp() + 24 hours);
        STAKING.set(vals[4].op, 2_000 * ONE, 3);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        assertEq(sets.nonceOf(h), setNo(2));
        uint256 snap = vm.snapshotState();
        for (uint256 count = 2; count < 4; ++count) {
            for (uint256 i; i < count; ++i) { // 5000, then 7500
                T.Sig memory s = sign(vals[i].signer, hub.setDigest(h));
                hub.signSet(h, s);
            }
            vm.warp(vm.getBlockTimestamp() + 1 hours);
            if (count == 3) vm.expectRevert(SvmBridgeSets.TooEarly.selector);
            vm.prank(vals[1].signer);
            hub.startSetUpdate();
            vm.revertToState(snap);
        }
    }
}
