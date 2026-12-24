// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// One test or more for each problem the internal audit of 23 December 2026 found in the contracts, by its ID in
/// audits/2026-12-23-internal. Each fails on the code before the fixes (commit 6f3e5d4, which also has the
/// original proofs).
contract RegressionsTest is BaseTest {
    address constant A0 = address(0);
    uint256 constant TINY = 4; // the validator with weight 1

    function apply_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function direct(uint256 nonce, uint8 kind, address target, uint256 value, uint256[] memory w)
        internal
        view
        returns (T.ValidatorSet memory set, T.Sig[] memory s)
    {
        set = activeSet();
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(nonce, kind, target, value)), w);
    }

    /// Pauses both sides, waits, and unpauses both.
    function pauseAndResume() internal {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
    }

    function signNext(uint256[] memory w) internal returns (bytes32 h) {
        h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < w.length; ++i) {
            T.Sig memory one = sign(vals[w[i]].signer, d);
            vm.prank(vals[w[i]].signer);
            hub.signSet(h, one);
        }
    }

    function confirmSet(bytes32 h, uint256[] memory w) internal {
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmSetUpdate(h, messenger);
        }
    }

    // -------------------------------------------------------------------- H-1

    /// A recipient that burns gas, answers with a huge message or refuses costs the payer little, and only once.
    function test_H1_hostileRecipientCostsLittle() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        for (uint256 kind; kind < 3; ++kind) {
            Hostile h = new Hostile(kind);
            vm.prank(bob);
            uint256 number = minter.returnTokens(T.STEEM, 2 * ONE, address(h));
            confirmReturn(number, who(0, 1, 2));
            uint256 g = gasleft();
            vm.prank(vals[0].signer);
            hub.payOut(address(minter), number);
            assertLt(g - gasleft(), 350_000);
            assertTrue(hub.returnState(address(minter), number).paid);
            assertEq(custody.unclaimed(address(h)), 2 * ONE);
            // Its owner can still get at the money, and nobody else can.
            vm.prank(address(h));
            custody.claim(alice);
            assertEq(custody.unclaimed(address(h)), 0);
            vm.expectRevert(SvmBridgeCustody.BadAmount.selector);
            vm.prank(address(h));
            custody.claim(alice);
        }
        backed();
    }

    /// Too little gas can't turn a good payout into an unclaimed one.
    function test_H1_payerCantStarveTheRecipient() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        Hungry r = new Hungry();
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 2 * ONE, address(r));
        confirmReturn(1, who(0, 1, 2));
        bytes memory call_ = abi.encodeCall(hub.payOut, (address(minter), 1));
        for (uint256 g = 60_000; g < 600_000; g += 10_000) {
            uint256 snap = vm.snapshotState();
            vm.prank(vals[0].signer);
            (bool ok,) = address(hub).call{gas: g}(call_);
            if (ok) assertEq(custody.unclaimed(address(r)), 0, "paid, but the recipient had too little gas");
            vm.revertToState(snap);
        }
        pay(1);
        assertEq(address(r).balance, 2 * ONE);
    }

    // --------------------------------------------- H-2, M-2, M-11, M-13

    /// Votes nobody wants don't get in the way of real ones, however many there were.
    function test_H2_junkVotesDontStopRealOnes() public {
        uint256 made;
        while (made < 300) {
            vm.warp(block.timestamp + 1 days);
            for (uint256 i; i < 10; ++i) {
                vm.prank(vals[TINY].signer);
                votes.propose(T.SET_CAP, A0, 1 + made++);
            }
            vm.expectRevert(SvmBridgeVotes.TooMany.selector);
            vm.prank(vals[TINY].signer);
            votes.propose(T.SET_CAP, A0, 1 + made);
        }
        carry(vote(T.SET_DAILY_LIMIT, A0, 4_000 * ONE, who(0, 1, 2)));
        assertEq(minter.assetInfo(0).dailyLimit, 4_000 * ONE);
        joinMessenger(1);
        pauseAndResume();
        carry(vote(T.MIGRATE, address(replacement(minter)), 0, who(0, 1, 2)));
    }

    /// Someone out of proposals can still ask for a pause and an unpause.
    function test_M13_pausingNeverRunsOut() public {
        for (uint256 i; i < 10; ++i) {
            vm.prank(vals[1].signer);
            votes.propose(T.SET_CAP, A0, i);
        }
        carry(vote(T.PAUSE, A0, 0, who(1, 0, 2)));
        carry(vote(T.PAUSE, A0, 0, who(1, 0, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(1, 0, 2));
        vm.warp(block.timestamp + 48 hours);
        carry(u);
        assertFalse(minter.paused());
    }

    /// Two votes proposed in the same block both exist; nobody has to guess a number first.
    function test_M2_twoProposalsInOneBlock() public {
        vm.prank(vals[TINY].signer);
        uint256 a = votes.propose(T.SET_CAP, A0, 1);
        uint256 b = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        assertEq(b, a + 1);
        assertTrue(hub.paused());
    }

    /// A nonce from the future is refused, so 75% can't push a nonce out of everyone's reach.
    function test_M11_nonceFromTheFuture() public {
        uint256 far = T.nonceAt(block.timestamp + 1 hours + 1, 1);
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(far, T.PAUSE, A0, 0, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.Expired.selector);
        vm.prank(messenger);
        minter.pause(far, set, s);
        uint256 near = T.nonceAt(block.timestamp + 1 hours, 1); // the clocks may differ a little
        (set, s) = direct(near, T.PAUSE, A0, 0, who(0, 1, 2));
        vm.prank(messenger);
        minter.pause(near, set, s);
        vm.warp(block.timestamp + 1 hours + 1);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2))); // an hour later everything works again
    }

    // -------------------------------------------------------------- H-3, M-1

    /// Pausing again, before or after an unpause vote, never makes the pause permanent.
    function test_H3_pausingTwiceCanBeLifted() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 old = vote(T.UNPAUSE, A0, 0, who(0)); // opened by one validator before the second pause
        vm.warp(block.timestamp + 1 hours);
        uint256 p2 = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        carry(p2);
        T.Sig memory s = sign(vals[1].signer, hub.actionDigest(old));
        vm.expectRevert(SvmBridgeVotes.Expired.selector); // it doesn't lift the second pause
        vm.prank(vals[1].signer);
        hub.signAction(old, s);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        assertEq(V(u), N(p2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
        sendOut(T.STEEM, bob, 10 * ONE);
    }

    /// An unpause that passed can't lift a pause that came after it, on either chain.
    function test_H3_unpauseOnlyLiftsWhatItNames() public {
        uint256 p1 = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        carry(p1);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 47 hours);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 100 hours);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        apply_(u);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(u);
        assertTrue(hub.paused() && minter.paused());
    }

    /// A pause vote left open from an earlier pause can't take the place of the next one.
    function test_M1_strayPauseVoteIsHarmless() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 stray = vote(T.PAUSE, A0, 0, who(TINY)); // one validator
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u); // 9999: at once
        carry(u);
        // The stray vote is newer than the pause that was lifted, so it can still pass, and works on BNB.
        voteOpen(stray, who(0, 1, 2));
        carry(stray);
        assertTrue(hub.paused() && minter.paused());
        u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        carry(u);
        // And one from before the last lifted pause is dead on both, so a new one can start.
        stray = vote(T.PAUSE, A0, 0, who(TINY));
        vm.warp(block.timestamp + 1 days + 1);
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        assertGt(p, stray);
        carry(p);
        assertTrue(hub.paused() && minter.paused());
    }

    /// BNB may know a pause SteemVM doesn't, and the other way round. Both can be lifted.
    function test_H3_pauseKnownToOneSideOnly() public {
        uint256 nonce = at(77); // signed by hand, never proposed on the hub
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, T.PAUSE, A0, 0, who(0, 1, 2));
        vm.prank(messenger);
        minter.pause(nonce, set, s);
        assertFalse(hub.paused());
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, A0, minter.lastPause(), who(0, 1, 2));
        carry(u);
        assertFalse(minter.paused());
        // Only on SteemVM: BNB has nothing to lift.
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        assertFalse(hub.paused());
        vm.expectRevert(BridgeMinter.NotPaused.selector);
        this.carryExternal(u);
        // The pause that was never carried is dead, now that it has been lifted … on SteemVM. BNB refuses it
        // after two days.
        vm.warp(block.timestamp + 2 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u - 1);
        pauseAndResume();
    }

    // --------------------------------------------------------- H-4, L-1

    /// A thief with 75% of the keys lists itself, removes the honest messengers and signs a set of its own. Any
    /// validator can still pause BNB from its bridge key within the wait, and that cancels the set.
    function test_H4_stolenKeysCantReplaceTheSetAtOnce() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        address me = makeAddr("thief");
        uint256 nonce = at(200);
        (T.ValidatorSet memory old, T.Sig[] memory s) = direct(nonce, T.ADD_MESSENGER, me, 0, who(0, 1, 2));
        vm.prank(me);
        minter.addMessenger(nonce, me, old, s);
        (, s) = direct(nonce + 1, T.REMOVE_MESSENGER, messenger, 0, who(0, 1, 2));
        vm.prank(me);
        minter.removeMessenger(nonce + 1, messenger, old, s);
        T.ValidatorSet memory mine = T.ValidatorSet(old.nonce + 1, new address[](1), new uint16[](1));
        (mine.signers[0], mine.weights[0]) = (me, 10_000);
        s = bundle(old, T.digest(minter.domainSeparator(), T.hashSetStruct(mine)), who(0, 1, 2));
        vm.startPrank(me);
        minter.updateValidatorSet(mine, old, s);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        minter.applySet();
        vm.stopPrank();
        assertEq(minter.setHash(), T.setHash(old));

        vm.warp(block.timestamp + 6 hours - 1);
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        carryBy(p, vals[3].signer); // not a messenger, but in the set
        assertTrue(minter.paused());
        vm.warp(block.timestamp + 1 days);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(me);
        minter.applySet();
        // With 75% it can't lift the pause early either.
        nonce = at(300);
        (, s) = direct(nonce, T.UNPAUSE, A0, N(p), who(0, 1, 2));
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7_500, 9_000));
        vm.prank(me);
        minter.unpause(nonce, N(p), old, s);
        assertEq(minter.setHash(), T.setHash(old));
    }

    /// Once the thieves are out, messengers they removed on BNB can join again, though SteemVM still lists them and
    /// BNB has nobody left who could carry anything.
    function test_H4_emptiedMessengerListCanBeRefilled() public {
        uint256 i = 1;
        joinMessenger(i);
        address op = vals[i].op;
        address me = makeAddr("thief");
        uint256 nonce = at(200);
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, T.ADD_MESSENGER, me, 0, who(0, 1, 2));
        vm.startPrank(me);
        minter.addMessenger(nonce, me, set, s);
        address[] memory all = minter.messengers();
        for (uint256 k; k < all.length; ++k) {
            if (all[k] == me) continue;
            (, s) = direct(nonce + 1 + k, T.REMOVE_MESSENGER, all[k], 0, who(0, 1, 2));
            minter.removeMessenger(nonce + 1 + k, all[k], set, s);
        }
        (, s) = direct(nonce + 50, T.REMOVE_MESSENGER, me, 0, who(0, 1, 2));
        minter.removeMessenger(nonce + 50, me, set, s);
        vm.stopPrank();
        assertEq(minter.messengerCount(), 0);
        assertEq(uint8(statusOf(op)), uint8(SvmBridgeHub.MessengerStatus.Listed));

        vm.warp(block.timestamp + 1 minutes);
        vm.prank(vals[i].signer);
        hub.leaveMessenger();
        uint256 n = votes.count();
        voteOpen(n, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.OnlyMessenger.selector);
        this.carryFor(n, bob); // nobody else can
        carryBy(n, op);
        confirmAction(n, op, who(0, 1, 2));
        joinMessenger(i);
        assertTrue(minter.isMessenger(op));
        assertEq(uint8(statusOf(op)), uint8(SvmBridgeHub.MessengerStatus.Listed));
    }

    function carryFor(uint256 number, address by) external {
        carryBy(number, by);
    }

    /// The public still can't pause, even with good signatures.
    function test_L1_strangersCantCarryAPause() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(p));
        vm.expectRevert(BridgeMinter.OnlyMessenger.selector);
        vm.prank(bob);
        minter.pause(N(p), set, s);
        // Nor by claiming to be in the set.
        T.ValidatorSet memory fake = activeSet();
        fake.signers[0] = bob;
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        vm.prank(bob);
        minter.pause(N(p), fake, s);
        // Set members can pause, and nothing else.
        vm.expectRevert(BridgeMinter.OnlyMessenger.selector);
        vm.prank(vals[1].signer);
        minter.applySet();
        carryBy(p, vals[1].signer);
        assertTrue(minter.paused());
    }

    /// The first set that was queued stays until it's applied or cancelled.
    function test_H4_queuedSetStays() public {
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory a = T.ValidatorSet(2, new address[](1), new uint16[](1));
        (a.signers[0], a.weights[0]) = (alice, 10_000);
        T.Sig[] memory s = bundle(cur, T.digest(minter.domainSeparator(), T.hashSetStruct(a)), who(0, 1, 2));
        vm.startPrank(messenger);
        minter.updateValidatorSet(a, cur, s);
        vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
        minter.updateValidatorSet(a, cur, s);
        vm.stopPrank();
        (bytes32 h, uint64 n, uint64 ready, address by) = minter.nextSet();
        assertEq(h, T.setHash(a));
        assertEq(n, 2);
        assertEq(ready, block.timestamp + 6 hours);
        assertEq(by, messenger);
    }

    // -------------------------------------------------------------------- M-3

    /// Recording addresses doesn't change the list oracles read, however many there are.
    function test_M3_rpcListOnlyHoldsWhatIsInUse() public {
        for (uint256 i; i < 500; ++i) {
            vm.prank(vals[TINY].signer);
            hub.describeRpc("spam", string.concat("https://spam.example/", vm.toString(i)));
        }
        uint256 g = gasleft();
        assertEq(rpcs.list().length, 4);
        assertTrue(rpcs.canSet(keccak256(abi.encode("one", "https://one.example")), false));
        assertLt(g - gasleft(), 200_000);
    }

    // -------------------------------------------------------------------- M-4

    /// Joining and leaving earns nothing, and stops after ten requests a day.
    function test_M4_cyclingEarnsNothing() public {
        vm.deal(address(this), 100 * ONE);
        hub.fundRewards{value: 100 * ONE}();
        address op = vals[TINY].op;
        for (uint256 i; i < 5; ++i) {
            joinMessenger(TINY);
            vm.prank(vals[TINY].signer);
            hub.leaveMessenger();
            uint256 n = votes.count();
            voteOpen(n, who(0, 1, 2));
            carryBy(n, op);
            confirmAction(n, op, who(0, 1, 2));
        }
        assertEq(book.rewardPool(), 100 * ONE);
        assertEq(book.owed(op, 0), 0);
        vm.expectRevert(SvmBridgeVotes.TooMany.selector);
        vm.prank(vals[TINY].signer);
        hub.registerMessenger();
        // Carrying a setting is still paid.
        uint256 m = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1, 2));
        carry(m);
        confirmAction(m, messenger, who(0, 1, 2));
        assertEq(book.owed(messenger, 0), 2 * ONE);
    }

    // -------------------------------------------------------------- M-5, M-14

    /// A stolen key is replaced on both chains while the bridge is paused.
    function test_M5_keyRotationWhilePaused() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        (address k, uint256 pk) = makeAddrAndKey("val3-new-key");
        keyFor[k] = pk;
        address stolen = vals[3].signer;
        vals[3].signer = k;
        registerKey(3);
        vm.warp(block.timestamp + 24 hours);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = signNext(who(0, 1, 2));
        T.ValidatorSet memory cur = activeSet();
        installSet(setOf(h), cur, stored(cur, hub.setDigest(h)));
        confirmSet(h, who(0, 1, 2));
        assertTrue(hub.paused() && minter.paused());
        assertEq(sets.activeHash(), minter.setHash());
        assertEq(sets.weightIn(h, stolen), 0);
        assertEq(sets.weightIn(h, k), 2_499);
    }

    /// The old contract takes no set update once the migration is over, queued or not. The two sides can't
    /// drift apart, and the next update goes to the new one.
    function test_M14_noSetUpdateOnTheOldContract() public {
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        STAKING.set(vals[0].op, 3_500 * ONE, 3);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = signNext(who(0, 1, 2, 3));
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory two = setOf(h);
        T.Sig[] memory s = stored(cur, hub.setDigest(h));
        uint256 snap = vm.snapshotState();
        for (uint256 queuedBefore; queuedBefore < 2; ++queuedBefore) {
            vm.startPrank(messenger);
            if (queuedBefore == 1) minter.updateValidatorSet(two, cur, s);
            minter.applySetting(N(m));
            vm.warp(block.timestamp + 6 hours);
            vm.expectRevert(BridgeMinter.Migrated.selector);
            minter.updateValidatorSet(two, cur, s);
            vm.expectRevert(BridgeMinter.Migrated.selector);
            minter.applySet();
            vm.stopPrank();
            confirmAction(m, messenger, who(0, 1, 2));
            BridgeMinter old = minter;
            minter = next;
            assertEq(next.setHash(), sets.activeHash());
            signNext(who(0, 1, 2, 3)); // the same set, signed again for the new contract
            installSet(two, cur, stored(cur, hub.setDigest(h)));
            confirmSet(h, who(0, 1, 2));
            assertEq(next.setHash(), sets.activeHash());
            assertEq(next.setNonce(), 2);
            minter = old;
            vm.revertToState(snap);
        }
    }

    // -------------------------------------------------------------------- M-7

    /// A pause ends every raise proposed before it, on both chains, whether it was carried or not.
    function test_M7_pauseEndsEveryRaise() public {
        uint256 waiting = vote(T.SET_DAILY_LIMIT, A0, 10_000 * ONE, who(0, 1, 2));
        carry(waiting); // queued on BNB, not started on SteemVM
        uint256 uncarried = vote(T.SET_CAP, A0, 50_000 * ONE, who(0, 1, 2));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.expectRevert(BridgeMinter.IsPaused.selector);
        this.carryExternal(uncarried);
        vm.expectRevert(SvmBridgeVotes.IsPaused.selector);
        apply_(waiting);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u);
        carry(u);
        vm.expectRevert(BridgeMinter.IsPaused.selector);
        vm.prank(messenger);
        minter.applySetting(N(waiting));
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(uncarried);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        apply_(waiting);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        apply_(uncarried);
        // A new vote with the same value works.
        uint256 again = vote(T.SET_DAILY_LIMIT, A0, 10_000 * ONE, who(0, 1, 2));
        carry(again);
        apply_(again);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        minter.applySetting(N(again));
        assertEq(minter.assetInfo(0).dailyLimit, custody.dailyLimitOf(0));
    }

    // -------------------------------------------------------------------- M-9

    function test_M9_zeroDeliveryRefused() public {
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s =
            bundle(set, T.digest(minter.domainSeparator(), T.hashDeliver(1, 0, bob, 0)), who(0, 1, 2));
        vm.expectRevert(BridgeMinter.BadAmount.selector);
        vm.prank(messenger);
        minter.deliver(1, 0, bob, 0, set, s);
    }

    // -------------------------------------------------------------- M-10, L-2

    /// Only a contract made to replace this one, for the same hub, custody and chain, can be the target.
    function test_M10_wrongMigrationTargetsRefused() public {
        T.ValidatorSet memory none;
        T.Token[] memory empty = new T.Token[](0);
        vm.chainId(REMOTE);
        address[5] memory bad = [
            address(new BridgeMinter(none, bob, address(custody), LOCAL, address(minter), empty, delays())),
            address(new BridgeMinter(none, address(hub), bob, LOCAL, address(minter), empty, delays())),
            address(new BridgeMinter(none, address(hub), address(custody), 5, address(minter), empty, delays())),
            address(new Permissive()),
            address(vault)
        ];
        vm.chainId(LOCAL);
        for (uint256 i; i < bad.length; ++i) {
            uint256 n = vote(T.MIGRATE, bad[i], 0, who(0, 1, 2));
            vm.expectRevert();
            this.carryExternal(n);
        }
        assertEq(minter.migratedTo(), A0);
    }

    /// A migration that was a mistake can be cancelled while it waits: vote for the contract in use.
    function test_M10_migrationCanBeCancelled() public {
        uint256 m = vote(T.MIGRATE, address(replacement(minter)), 0, who(0, 1, 2));
        carry(m);
        uint256 cancel = vote(T.MIGRATE, address(minter), 0, who(0, 1, 2));
        carry(cancel);
        confirmAction(cancel, messenger, who(0, 1, 2));
        vm.warp(block.timestamp + 7 days);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(messenger);
        minter.applySetting(N(m));
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applySetting(N(cancel));
        assertEq(hub.minter(), address(minter));
        sendOut(T.STEEM, bob, 10 * ONE);
        migrateTo(replacement(minter), who(0, 1, 2)); // and a later one still works
        sendOut(T.STEEM, bob, 10 * ONE);
    }

    /// The pause and what was paid out today move with the bridge.
    function test_L2_migrationKeepsPauseAndWindow() public {
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        sendOut(T.STEEM, bob, 5_000 * ONE); // today's limit is used up
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 1_000 * ONE, alice);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint64 since = minter.pausedAt();
        vm.warp(block.timestamp + 1 hours);
        vm.prank(messenger);
        minter.applySetting(N(m));
        confirmAction(m, messenger, who(0, 1, 2));
        BridgeMinter old = minter;
        minter = next;
        assertTrue(next.paused());
        assertEq(next.pausedAt(), since);
        assertEq(next.lastPause(), old.lastPause());
        assertEq(next.netMinted(0), int256(4_000 * ONE));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        carry(u);
        uint256 id = outSteem(alice, bob, 2_000 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
        vm.warp(block.timestamp + 25 hours);
        deliver(id);
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    // --------------------------------------------------------------- L-3, I-7

    function test_L3_hugeAmountsRefused() public {
        uint256 big = uint256(type(uint128).max) + 1;
        uint8[3] memory kinds = [T.SET_CAP, T.SET_DAILY_LIMIT, T.SET_MIN_AMOUNT];
        for (uint256 i; i < 3; ++i) {
            vm.expectRevert(SvmBridgeVotes.BadAction.selector);
            vm.prank(vals[0].signer);
            votes.propose(kinds[i], A0, big);
            uint256 nonce = at(60 + i);
            (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, kinds[i], A0, big, who(0, 1, 2));
            vm.expectRevert(BridgeMinter.BadAmount.selector);
            vm.prank(messenger);
            minter.queueSetting(nonce, kinds[i], A0, big, set, s);
        }
        uint256 n = vote(T.SET_DAILY_LIMIT, A0, big - 1, who(0, 1, 2)); // the largest one works
        carry(n);
        apply_(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        minter.applySetting(N(n));
        sendOut(T.STEEM, bob, 10 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 5 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        pay(1);
    }

    // --------------------------------------------------------------- L-4, L-5

    /// A pause that wasn't carried works for two days on BNB, other votes for fourteen.
    function test_L4_L5_signedActionsExpire() public {
        uint256 cap = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1, 2));
        uint256 low = vote(T.SET_CAP, A0, 4 * ONE, who(0, 1)); // never passed
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 t = vm.getBlockTimestamp();
        uint256 snap = vm.snapshotState();
        vm.warp(t + 2 days);
        carry(p);
        vm.revertToState(snap);
        vm.warp(t + 2 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(p);
        vm.warp(t + 14 days);
        snap = vm.snapshotState();
        carry(cap);
        vm.revertToState(snap);
        vm.warp(t + 14 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(cap);
        // Even with enough weight by then.
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = bundle(set, hub.actionDigest(low), who(0, 1, 2));
        vm.expectRevert(BridgeMinter.Expired.selector);
        vm.prank(messenger);
        minter.queueSetting(N(low), T.SET_CAP, A0, 4 * ONE, set, s);
    }

    // -------------------------------------------------------------------- L-6

    /// There are at most 50 tokens, and a migration with all of them fits in one transaction.
    function test_L6_migrationWithEveryToken() public {
        for (uint256 i = 3; i < T.MAX_TOKENS; ++i) {
            MockToken t = new MockToken("T", string.concat("T", vm.toString(i)), 18);
            vm.warp(block.timestamp + 3 hours);
            addToken(T.Token(LOCAL, address(t), 18, "T", string.concat("T", vm.toString(i)), ONE, ONE, 1));
        }
        MockToken extra = new MockToken("X", "X", 18);
        T.Token memory x = T.Token(LOCAL, address(extra), 18, "X", "X", ONE, ONE, 1);
        vm.prank(vals[0].signer);
        uint32 id = tokens.describe(x);
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.ADD_TOKEN, T.assetTarget(id), uint256(T.tokenHash(x)));

        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        vm.cool(address(minter));
        vm.cool(address(next));
        vm.cool(address(vault));
        uint256 nonce = N(m);
        vm.prank(messenger);
        uint256 g = gasleft();
        minter.applySetting(nonce);
        assertLt(g - gasleft(), 1 << 24, "more than one transaction may use (EIP-7825)");
        assertEq(next.assetIds().length, 50);
    }

    // -------------------------------------------------------------------- L-9

    /// A bridge key can collect its messenger's fees for it, but not send them elsewhere.
    function test_L9_bridgeKeyCantRedirectFees() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 7 * ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        vm.prank(vals[0].signer);
        book.setPayee(bob); // only the bridge key's own, and it earns nothing
        assertEq(book.payeeOf(messenger), messenger);
        assertEq(book.payeeOf(vals[0].op), vals[0].op);
        vm.prank(vals[0].signer);
        hub.claimFees(messenger, 0);
        assertEq(messenger.balance, 7 * ONE);
        assertEq(bob.balance, 0);
    }

    // ------------------------------------------------------------------- L-12

    /// Stake that was only there for one block can't switch the set by itself.
    function test_L12_unsignedSetCantActivateItself() public {
        uint256 whale = addValidator("whale", 40_000 * ONE);
        registerKey(whale);
        vm.warp(block.timestamp + 25 hours);
        vm.prank(messenger);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        vm.expectRevert(SvmBridgeHub.NotPassed.selector);
        vm.prank(vals[whale].signer);
        hub.confirmSetUpdate(h, messenger);
        signNext(who(0, 1, 2));
        vm.prank(vals[whale].signer);
        hub.confirmSetUpdate(h, messenger);
        assertEq(sets.activeHash(), h);
    }

    // ------------------------------------------------------------------- L-13

    /// A value a newer vote replaced can be voted for again.
    function test_L13_replacedValueCanReturn() public {
        uint256 first = vote(T.SET_CAP, A0, 20_000 * ONE, who(0, 1, 2)); // passed, not applied
        uint256 newer = vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2));
        apply_(newer);
        carry(newer);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        apply_(first);
        uint256 again = vote(T.SET_CAP, A0, 20_000 * ONE, who(0, 1, 2));
        apply_(again);
        carry(again);
        vm.warp(block.timestamp + 48 hours);
        assertEq(custody.capOf(0), 20_000 * ONE);
    }

    // ------------------------------------------------------------------- L-14

    /// In the block of the jailing itself, the grace period already counts.
    function test_L14_graceFromTheFirstBlock() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.jailNow(vals[1].op);
        STAKING.set(vals[4].op, 2_000 * ONE, 3); // a reason for an update
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        assertGt(sets.weightIn(sets.pendingHash(), vals[1].signer), 2_000);
    }

    // -------------------------------------------------------------------- I-9

    function test_I9_constructorChecks() public {
        T.ValidatorSet memory set = activeSet();
        T.Token[] memory empty = new T.Token[](0);
        vm.chainId(REMOTE);
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(set, A0, bob, LOCAL, A0, empty, delays());
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(set, bob, A0, LOCAL, A0, empty, delays());
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(set, bob, bob, 0, A0, empty, delays());
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(set, bob, bob, REMOTE, A0, empty, delays());
        vm.chainId(LOCAL);
    }
}

/// Takes no STEEM, in three ways.
contract Hostile {
    uint256 immutable kind;

    constructor(uint256 k) {
        kind = k;
    }

    receive() external payable {
        if (kind == 0) while (true) {}
        if (kind == 1) {
            assembly {
                revert(0, 1000000)
            }
        }
        revert("no");
    }
}

/// Needs most of the gas a recipient gets.
contract Hungry {
    uint256 public x;

    receive() external payable {
        uint256 g = gasleft();
        while (g - gasleft() < 70_000) ++x;
    }
}

/// Says yes to everything and does nothing.
contract Permissive {
    fallback() external {}
}
