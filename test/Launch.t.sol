// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// @dev The launch: the contracts are deployed and the first set is made before any validator has a bridge key.
contract LaunchTest is BaseTest {
    T.ValidatorSet first; // everybody under the operator address

    function setUp() public override {
        vm.chainId(LOCAL);
        vm.warp(1_800_000_000);
        vm.roll(700_000);
        vm.etch(address(STAKING), type(MockStaking).runtimeCode);
        uint256[] memory s = stakeTable();
        for (uint256 i; i < s.length; ++i) {
            addValidator(string.concat("val", vm.toString(i)), s[i]);
        }
        deployAll();
        vm.expectRevert(SvmBridgeHub.NotStarted.selector);
        vm.prank(alice);
        hub.bridgeOut{value: 0}(T.STEEM, bob, ONE, 0);
        vm.prank(bob); // it doesn't matter who
        hub.start();
        deployMinter();
        vm.deal(alice, 1_000_000 * ONE);
        first = activeSet();
    }

    // -- helpers: `byOp` signs with the operator key, and always sends with the bridge key

    function opSign(uint256 number, uint256 i) internal {
        T.Sig memory s = sign(vals[i].op, hub.actionDigest(number));
        vm.prank(vals[i].signer);
        hub.signAction(number, s);
    }

    /// @dev The oracle's automatic vote: with the bridge key's transactions and the operator key's signature.
    function open(uint256[] memory w) internal returns (uint256 n) {
        vm.prank(vals[w[0]].signer);
        n = votes.propose(T.UNPAUSE, address(0), 0);
        for (uint256 i; i < w.length; ++i) {
            opSign(n, w[i]);
        }
    }

    function registerAll() internal {
        for (uint256 i; i < vals.length; ++i) {
            registerKey(i);
        }
    }

    /// @dev Signatures over a digest by operator keys, in the order of the first set.
    function opBundle(bytes32 digest, uint256 n) internal view returns (T.Sig[] memory out) {
        out = new T.Sig[](n);
        uint256 k;
        for (uint256 i; i < first.signers.length && k < n; ++i) {
            for (uint256 v; v < n; ++v) {
                if (vals[v].op != first.signers[i]) continue;
                out[k] = sign(first.signers[i], digest);
                out[k++].index = uint16(i);
            }
        }
    }

    // -- tests

    function test_startIsASnapshotOfLiveStake() public {
        assertEq(uint32(first.nonce), 1);
        assertEq(first.signers.length, 5);
        for (uint256 i; i < 5; ++i) {
            (address signer, uint16 w) = sets.memberOf(vals[i].op);
            assertEq(signer, vals[i].op);
            assertEq(w, [2500, 2500, 2500, 2499, 1][i]);
        }
        assertTrue(hub.paused());
        assertEq(minter.setHash(), sets.activeHash());
        vm.expectRevert(SvmBridgeHub.AlreadyStarted.selector);
        hub.start();
    }

    function test_opensOnceEnoughOraclesVoted() public {
        registerAll();
        uint256 n = open(who(0, 1, 2)); // 75%
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(vals[1].signer);
        hub.applyVote(n);
        opSign(n, 3); // 99.99%
        vm.prank(vals[1].signer);
        hub.applyVote(n);
        assertFalse(hub.paused());
        outSteem(alice, bob, 100 * ONE, 0);
    }

    function test_75PercentOpenItAfterTwoDays() public {
        registerAll();
        uint256 n = open(who(0, 1, 2));
        vm.warp(1_800_000_000 + 48 hours - 1);
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(vals[1].signer);
        hub.applyVote(n);
        vm.warp(1_800_000_000 + 48 hours);
        vm.prank(vals[1].signer);
        hub.applyVote(n);
        assertFalse(hub.paused());
    }

    function test_fewerThan75PercentDontOpenIt() public {
        registerAll();
        uint256 n = open(who(1, 2, 3)); // 7499
        vm.warp(1_800_000_000 + 48 hours);
        vm.expectRevert(SvmBridgeVotes.NotPassed.selector);
        vm.prank(vals[1].signer);
        hub.applyVote(n);
        assertTrue(hub.paused());
    }

    /// The bridge key's own signature counts for nothing until a set lists it: BNB doesn't know it.
    function test_bridgeKeySignatureDoesntCountYet() public {
        registerAll();
        vm.prank(vals[0].signer);
        uint256 n = votes.propose(T.UNPAUSE, address(0), 0);
        T.Sig memory s = sign(vals[0].signer, hub.actionDigest(n));
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        vm.prank(vals[0].signer);
        hub.signAction(n, s);
    }

    function test_strangersAndReplacedKeysCantAct() public {
        vm.expectRevert(SvmBridgeVotes.NotValidator.selector);
        vm.prank(vals[0].signer); // not registered yet
        votes.propose(T.PAUSE, address(0), 0);
        registerKey(0);
        address old = vals[0].signer;
        (address signer, uint16 w) = sets.memberOf(old);
        assertEq(signer, vals[0].op);
        assertEq(w, 2500);
        (vals[0].signer, vals[0].key) = makeAddrAndKey("another key");
        keyFor[vals[0].signer] = vals[0].key;
        registerKey(0);
        (, w) = sets.memberOf(old);
        assertEq(w, 0);
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        vm.prank(old);
        hub.describeRpc("p", "https://p.example");
        vm.prank(vals[0].signer);
        hub.describeRpc("p", "https://p.example");
    }

    /// A validator can't count twice, as itself and through its bridge key.
    function test_oneVotePerValidator() public {
        openBridge();
        registerAll();
        uint256 id = outSteem(alice, bob, 100 * ONE, 0);
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(id, vals[0].op);
        vm.prank(vals[0].signer);
        hub.confirmDeliveries(f);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].op);
        hub.confirmDeliveries(f);
        vm.prank(vals[1].op);
        hub.confirmDeliveries(f);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[1].signer);
        hub.confirmDeliveries(f);
        assertFalse(hub.withdrawal(id).delivered);
        vm.prank(vals[2].signer);
        hub.confirmDeliveries(f);
        assertTrue(hub.withdrawal(id).delivered);

        vm.prank(vals[0].signer);
        book.reportFee(ONE);
        vm.prank(vals[0].op);
        book.reportFee(2 * ONE); // the same report, changed
        (uint128 fee,) = book.reports(vals[0].op);
        assertEq(fee, 2 * ONE);
        (, uint64 at_) = book.reports(vals[0].signer);
        assertEq(at_, 0);
    }

    function test_returnsWorkWithTheFirstSet() public {
        openBridge();
        registerAll();
        uint256 id = outSteem(alice, bob, 100 * ONE, 0);
        carryMessenger();
        deliverFirst(id);
        confirmDelivery(id, who(0, 1, 2));
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 40 * ONE, alice);
        uint256 number = minter.returnCount();
        confirmReturn(number, who(0, 1, 2));
        assertEq(hub.returnState(address(minter), number).finalizedBy, vals[2].op); // its oracle finds itself in the set
        uint256 before = alice.balance;
        vm.prank(vals[2].signer);
        hub.payOut(address(minter), number);
        assertEq(alice.balance, before + 40 * ONE);
        backed();
    }

    /// The change from operator addresses to bridge keys, with a transfer on the way.
    function test_bridgeKeysTakeOver() public {
        openBridge();
        registerAll();
        carryMessenger();
        uint256 id = outSteem(alice, bob, 100 * ONE, 0);
        signFirst(id, who(0, 1, 2));
        assertTrue(sets.updateNeeded());
        vm.warp(block.timestamp + 24 hours);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        T.ValidatorSet memory next = setOf(h);
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory s = sign(vals[i].op, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, s);
        }
        installSet(next, first, stored(first, d));
        assertEq(minter.setHash(), h);

        // BNB wants the bridge keys' signatures now, and SteemVM takes them before it knows about the change.
        signWithdrawal(id, who(0, 1, 2));
        T.Sig[] memory keys = stored(next, hub.withdrawalDigest(id));
        vm.prank(messenger);
        minter.deliver(id, T.STEEM, bob, 100 * ONE, next, keys);
        assertEq(wSTEEM.balanceOf(bob), 100 * ONE);

        // Each validator confirms once, though both sets know it.
        vm.prank(vals[0].signer);
        hub.confirmSetUpdate(h, messenger);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        hub.confirmSetUpdate(h, messenger);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].op);
        hub.confirmSetUpdate(h, messenger);
        vm.prank(vals[1].op); // the operator address first, then its key adds what the new set knows it by
        hub.confirmSetUpdate(h, messenger);
        vm.prank(vals[1].signer);
        hub.confirmSetUpdate(h, messenger);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[1].signer);
        hub.confirmSetUpdate(h, messenger);
        assertTrue(sets.activeHash() != h);
        vm.prank(vals[2].signer);
        hub.confirmSetUpdate(h, messenger);
        assertEq(sets.activeHash(), h);

        // From now on the operator address is no member, and the bridge key counts for itself.
        (, uint16 w) = sets.memberOf(vals[0].op);
        assertEq(w, 0);
        (address signer, uint16 w2) = sets.memberOf(vals[0].signer);
        assertEq(signer, vals[0].signer);
        assertEq(w2, 2500);
        confirmDelivery(id, who(0, 1, 2));
        assertTrue(hub.withdrawal(id).delivered);
        assertFalse(sets.updateNeeded());
        backed();
    }

    /// Too many of the old set left: the new one confirms by its bridge keys.
    function test_newSetConfirmsAloneByItsKeys() public {
        openBridge();
        registerAll();
        carryMessenger();
        for (uint256 i = 5; i < 9; ++i) {
            addValidator(string.concat("new", vm.toString(i)), 100_000 * ONE);
            registerKey(i);
        }
        vm.warp(block.timestamp + 24 hours);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            hub.signSet(h, sign(vals[i].op, d));
        }
        for (uint256 i = 5; i < 9; ++i) {
            assertTrue(sets.activeHash() != h);
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, messenger);
        }
        assertEq(sets.activeHash(), h);
    }

    function test_messengerJoinsWithTheFirstSet() public {
        registerAll();
        vm.prank(vals[0].signer);
        hub.registerMessenger();
        assertEq(uint8(statusOf(vals[0].op)), uint8(SvmBridgeHub.MessengerStatus.Pending));
        vm.prank(vals[0].signer);
        hub.leaveMessenger();
        assertEq(uint8(statusOf(vals[0].op)), uint8(SvmBridgeHub.MessengerStatus.Leaving));
    }

    // -- with signatures by the operator keys

    function carryMessenger() internal {
        messenger = vals[0].op;
        vm.prank(vals[0].signer);
        hub.registerMessenger();
        uint256 n = votes.count();
        for (uint256 i; i < 3; ++i) {
            opSign(n, i);
        }
        uint256 nonce = votes.nonceOf(n);
        T.Sig[] memory s = opBundle(hub.actionDigest(n), 3);
        vm.prank(vals[0].op);
        minter.addMessenger(nonce, vals[0].op, first, s);
        confirmAction(n, vals[0].op, who(0, 1, 2));
        assertEq(uint8(statusOf(vals[0].op)), uint8(SvmBridgeHub.MessengerStatus.Listed));
    }

    function signFirst(uint256 id, uint256[] memory w) internal {
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        for (uint256 i; i < w.length; ++i) {
            T.Sig[] memory s = new T.Sig[](1);
            s[0] = sign(vals[w[i]].op, hub.withdrawalDigest(id));
            vm.prank(vals[w[i]].signer);
            hub.signWithdrawals(ids, s);
        }
    }

    function deliverFirst(uint256 id) internal {
        signFirst(id, who(0, 1, 2));
        deliver(id);
    }
}
