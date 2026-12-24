// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Hub behaviour the 89 existing tests don't check. Each test kills at least one mutant that survived them.
contract MissingHubTest is BaseTest {
    address constant A0 = address(0);

    function as_(uint256 i) internal {
        vm.prank(vals[i].signer);
    }

    function apply_(uint256 nonce) internal {
        as_(0);
        hub.applyVote(nonce);
    }

    function applyFails(uint256 nonce, bytes4 err) internal {
        vm.expectRevert(err);
        as_(0);
        hub.applyVote(nonce);
    }

    /// Tries to propose something that must be refused.
    function createFails(uint8 kind, address target, uint256 value, bytes4 err) internal {
        vm.expectRevert(err);
        as_(0);
        votes.propose(kind, target, value);
    }

    /// New weights for everyone, active on both chains.
    function newSet() internal returns (bytes32 h) {
        as_(0);
        hub.startSetUpdate();
        h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 4; ++i) {
            T.Sig memory one = sign(vals[i].signer, d);
            as_(i);
            hub.signSet(h, one);
        }
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory next = setOf(h);
        installSet(next, cur, stored(cur, d));
        for (uint256 i; i < 4 && sets.activeHash() != h; ++i) {
            as_(i);
            hub.confirmSetUpdate(h, messenger);
        }
        assertEq(sets.activeHash(), h);
    }

    // ---- votes are recounted when the weights change

    function test_votesAreRecountedAfterASetChange() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 10 * ONE, alice);
        SvmBridgeHub.ReturnFact[] memory f = returnFact(1);
        for (uint256 i; i < 2; ++i) {
            as_(i);
            hub.confirmReturns(f); // 5000
        }
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1));
        // 0, 1 and 2 fall to 1429 each; val4 holds 4286.
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 7_500 * ONE, 3);
        newSet();
        assertEq(sets.weightIn(sets.activeHash(), vals[0].signer), 1_429);
        as_(2);
        hub.confirmReturns(f); // 5000 + 2500 by the old weights, 4287 by the new ones
        assertEq(hub.returnState(address(minter), 1).finalizedAt, 0);
        voteOpen(n, who(2));
        assertEq(votes.action(n).passedAt, 0);
        as_(4);
        hub.confirmReturns(f);
        assertGt(hub.returnState(address(minter), 1).finalizedAt, 0);
        voteOpen(n, who(4));
        assertGt(votes.action(n).passedAt, 0);
    }

    /// Someone who voted already may repeat the vote after a set change, only to have it counted again.
    function test_repeatedVoteTriggersARecount() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 10 * ONE, alice);
        SvmBridgeHub.ReturnFact[] memory f = returnFact(1);
        for (uint256 i; i < 2; ++i) {
            as_(i);
            hub.confirmReturns(f);
        }
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[0].op, 9_000 * ONE, 3);
        STAKING.set(vals[2].op, 500 * ONE, 3);
        newSet(); // 0 and 1 now hold about 7930
        as_(0);
        hub.confirmReturns(f);
        assertGt(hub.returnState(address(minter), 1).finalizedAt, 0);
        (, , uint64 at) = hub.signaturesOf(keccak256(abi.encode("return", f[0])));
        assertEq(at, block.timestamp);
    }

    /// WithdrawalReady is announced once, by the signature that reaches 7500.
    function test_readyOnce() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1));
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        T.Sig[] memory s = new T.Sig[](1);
        s[0] = sign(vals[2].signer, hub.withdrawalDigest(id));
        vm.expectEmit(address(hub));
        emit SvmBridgeHub.WithdrawalReady(id);
        as_(2);
        hub.signWithdrawals(ids, s);
        s[0] = sign(vals[3].signer, hub.withdrawalDigest(id));
        vm.recordLogs();
        as_(3);
        hub.signWithdrawals(ids, s);
        assertEq(vm.getRecordedLogs().length, 1); // Signed only
    }

    // ---- actions

    function test_malformedActionsRefused() public {
        bytes4 bad = SvmBridgeVotes.BadAction.selector;
        createFails(T.PAUSE, bob, 0, bad);
        createFails(T.PAUSE, A0, 1, bad);
        createFails(T.UNPAUSE, A0, 0, SvmBridgeVotes.NotPaused.selector);
        createFails(T.SET_CAP, address(9), 1, bad);
        createFails(T.SET_CAP, address(uint160(1) << 32), 1, bad);
        createFails(T.SET_TOKEN_OPEN, address(9), 0, bad);
        createFails(T.SET_TOKEN_OPEN, A0, 2, bad);
        createFails(T.ADD_TOKEN, A0, 1, bad);
        createFails(T.MIGRATE, A0, 0, bad);
        createFails(T.SET_CAP, A0, uint256(type(uint128).max) + 1, bad);
        createFails(T.SET_MIN_AMOUNT, A0, custody.dailyLimitOf(0) + 1, bad);
        createFails(T.MIGRATE, bob, 1, bad);
        createFails(T.SET_MESSENGER_MIN_BALANCE, bob, 1, bad);
        createFails(T.SET_MESSENGER_REWARD, bob, 1, bad);
        createFails(T.ADD_RPC, A0, 1, bad);
        createFails(T.REMOVE_RPC, bob, uint256(keccak256(abi.encode("one", "https://one.example"))), bad);
        createFails(T.ADD_MESSENGER, bob, 0, bad);
        createFails(T.REMOVE_MESSENGER, messenger, 0, bad);
        createFails(0, A0, 0, bad);
        createFails(11, A0, 0, bad);
        createFails(19, A0, 0, bad);
        createFails(T.SET_BRIDGE_FEE, A0, T.MAX_BRIDGE_FEE + 1, bad);
        createFails(T.SET_BRIDGE_FEE, bob, 1, bad);
        createFails(25, A0, 0, bad);
        assertEq(votes.count(), 1);
    }

    function test_signedActionMustMatchInEveryField() public {
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0));
        bytes32 dom = T.minterDomain(REMOTE, address(minter));
        bytes32[5] memory wrong = [
            T.hashAction(n, T.SET_CAP, A0, 5 * ONE), // the number instead of the nonce
            T.hashAction(N(n), T.SET_DAILY_LIMIT, A0, 5 * ONE),
            T.hashAction(N(n), T.SET_CAP, address(1), 5 * ONE),
            T.hashAction(N(n), T.SET_CAP, A0, 6 * ONE),
            T.hashAction(N(n) + 1, T.SET_CAP, A0, 5 * ONE)
        ];
        T.Sig memory s;
        for (uint256 i; i < 5; ++i) {
            s = sign(vals[1].signer, T.digest(dom, wrong[i]));
            vm.expectRevert(T.BadSignature.selector);
            as_(1);
            hub.signAction(n, s);
        }
        vm.startPrank(vals[1].signer);
        vm.expectRevert(SvmBridgeVotes.Unknown.selector);
        hub.signAction(0, s);
        vm.expectRevert(SvmBridgeVotes.Unknown.selector);
        hub.signAction(n + 1, s);
        vm.stopPrank();
        vm.expectRevert(SvmBridgeVotes.Unknown.selector);
        votes.action(0);
        vm.expectRevert(SvmBridgeVotes.Unknown.selector);
        votes.action(n + 1);
    }

    /// Seven days to the second: still open at the end, closed a second later, and only then can it be asked again.
    function test_voteLifetimeToTheSecond() public {
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0));
        uint256 t = block.timestamp;
        vm.warp(t + 7 days);
        createFails(T.SET_CAP, A0, 5 * ONE, SvmBridgeVotes.AlreadyDone.selector);
        voteOpen(n, who(1));
        vm.warp(t + 7 days + 1);
        T.Sig memory s = sign(vals[2].signer, hub.actionDigest(n));
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        as_(2);
        hub.signAction(n, s);
        assertEq(vote(T.SET_CAP, A0, 5 * ONE, who(0)), n + 1);
    }

    /// A passed vote works for 21 days from its proposal, and can't be asked again until it has taken effect.
    function test_passedVoteStaysOpenUntilApplied() public {
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1, 2));
        vm.warp(block.timestamp + 21 days);
        createFails(T.SET_CAP, A0, 5 * ONE, SvmBridgeVotes.AlreadyDone.selector);
        voteOpen(n, who(3)); // late signatures still help the minter side
        apply_(n);
        assertEq(custody.capOf(T.STEEM), 5 * ONE);
        n = vote(T.SET_CAP, A0, 4 * ONE, who(0, 1, 2));
        vm.warp(block.timestamp + 21 days + 1);
        applyFails(n, SvmBridgeVotes.Expired.selector);
        assertEq(vote(T.SET_CAP, A0, 4 * ONE, who(0)), n + 1);
    }

    function test_hubSettingsWait48h() public {
        uint256 a = vote(T.SET_MESSENGER_REWARD, A0, 9 * ONE, who(0, 1, 2));
        uint256 b = vote(T.SET_MESSENGER_MIN_BALANCE, A0, 77, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours - 1);
        applyFails(a, SvmBridgeVotes.TooEarly.selector);
        applyFails(b, SvmBridgeVotes.TooEarly.selector);
        vm.warp(block.timestamp + 1);
        apply_(a);
        apply_(b);
        assertEq(book.messengerReward(), 9 * ONE);
        assertEq(hub.messengerMinBalance(), 77);
        applyFails(a, SvmBridgeVotes.AlreadyDone.selector);
    }

    /// These take effect on BNB first; applyVote must not mark them as done.
    function test_applyVoteLeavesRemoteActionsAlone() public {
        MockToken x = new MockToken("X", "X", 18);
        T.Token memory t = T.Token(LOCAL, address(x), 18, "X", "X", ONE, ONE, 1);
        as_(0);
        uint32 id = tokens.describe(t);
        uint256 m = vote(T.MIGRATE, address(x), 0, who(0, 1, 2));
        uint256 k = vote(T.ADD_TOKEN, T.assetTarget(id), uint256(T.tokenHash(t)), who(0, 1, 2));
        vm.warp(block.timestamp + 20 days);
        applyFails(m, SvmBridgeHub.BadAction.selector);
        applyFails(k, SvmBridgeHub.BadAction.selector);
        assertFalse(tokens.isListed(id));
        assertEq(hub.minter(), address(minter));
    }

    /// Two RPC entries are separate subjects: the later vote doesn't shut out the earlier one.
    function test_rpcVotesDontBlockEachOther() public {
        as_(0);
        bytes32 a = hub.describeRpc("four", "https://four.example");
        as_(0);
        bytes32 b = hub.describeRpc("five", "https://five.example");
        uint256 na = vote(T.ADD_RPC, A0, uint256(a), who(0, 1, 2));
        uint256 nb = vote(T.ADD_RPC, A0, uint256(b), who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(nb);
        apply_(na);
        assertEq(rpcs.list().length, 6);
        assertTrue(rpcs.get(a).active && rpcs.get(b).active);
        bytes32 one = keccak256(abi.encode("one", "https://one.example"));
        na = vote(T.REMOVE_RPC, A0, uint256(one), who(0, 1, 2));
        nb = vote(T.REMOVE_RPC, A0, uint256(a), who(0, 1, 2));
        apply_(nb);
        apply_(na);
        assertEq(rpcs.list().length, 4);
        assertFalse(rpcs.get(one).active || rpcs.get(a).active);
        assertTrue(rpcs.get(b).active);
    }

    // ---- pause

    function test_raisesRefusedWhilePausedLoweringNot() public {
        uint256 cap = custody.capOf(T.STEEM);
        uint256 lim = custody.dailyLimitOf(T.STEEM);
        uint256 a = vote(T.SET_CAP, A0, cap + 1, who(0, 1, 2));
        uint256 b = vote(T.SET_DAILY_LIMIT, A0, lim + 1, who(0, 1, 2));
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        applyFails(a, SvmBridgeVotes.IsPaused.selector);
        applyFails(b, SvmBridgeVotes.IsPaused.selector);
        uint256 c = vote(T.SET_CAP, A0, cap, who(0, 1, 2)); // no raise
        uint256 d = vote(T.SET_DAILY_LIMIT, A0, lim, who(0, 1, 2));
        apply_(c);
        apply_(d);
        c = vote(T.SET_CAP, A0, cap - 1, who(0, 1, 2));
        d = vote(T.SET_DAILY_LIMIT, A0, lim - 1, who(0, 1, 2));
        apply_(c);
        apply_(d);
        assertEq(custody.capOf(T.STEEM), cap - 1);
        assertEq(custody.dailyLimitOf(T.STEEM), lim - 1);
    }

    function test_unpauseAtExactly48h() public {
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours - 1);
        applyFails(u, SvmBridgeHub.TooEarly.selector);
        vm.warp(block.timestamp + 1);
        apply_(u);
        assertFalse(hub.paused());
        applyFails(u, SvmBridgeVotes.AlreadyDone.selector);
    }

    /// Two unpause votes can't both exist in effect: with nothing paused there is nothing to lift.
    function test_unpauseNeedsAPause() public {
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1));
        vm.warp(block.timestamp + 7 days);
        voteOpen(u, who(2));
        apply_(u);
        createFails(T.UNPAUSE, A0, votes.pauseNonce(), SvmBridgeVotes.NotPaused.selector);
        createFails(T.UNPAUSE, A0, 0, SvmBridgeVotes.BadAction.selector); // not the latest pause
    }

    function test_pauseStopsFeesAndNewFees() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, ONE);
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(alice);
        hub.raiseMessengerFee{value: 1}(id);
    }

    // ---- reports

    function test_emptyAndUnevenSignatureLists() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        vm.startPrank(vals[0].signer);
        vm.expectRevert(SvmBridgeHub.BadAmount.selector);
        hub.signWithdrawals(new uint256[](0), new T.Sig[](0));
        vm.expectRevert(SvmBridgeHub.BadAmount.selector);
        hub.signWithdrawals(ids, new T.Sig[](2));
        vm.expectRevert(SvmBridgeHub.BadAmount.selector);
        hub.signWithdrawals(ids, new T.Sig[](0));
        ids[0] = id + 1;
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        hub.signWithdrawals(ids, new T.Sig[](1));
        vm.stopPrank();
    }

    function test_impossibleReportsRefused() public {
        SvmBridgeHub.ReturnFact[] memory f = new SvmBridgeHub.ReturnFact[](1);
        SvmBridgeHub.ReturnFact[4] memory bad = [
            SvmBridgeHub.ReturnFact(bob, 1, 0, bob, alice, 1), // unknown minter
            SvmBridgeHub.ReturnFact(address(minter), 1, 9, bob, alice, 1), // unknown token
            SvmBridgeHub.ReturnFact(address(minter), 0, 0, bob, alice, 1),
            SvmBridgeHub.ReturnFact(address(minter), 1, 0, bob, alice, 0)
        ];
        for (uint256 i; i < 4; ++i) {
            f[0] = bad[i];
            vm.expectRevert(SvmBridgeHub.Unknown.selector);
            as_(0);
            hub.confirmReturns(f);
        }
        SvmBridgeHub.CarriedFact[] memory c = new SvmBridgeHub.CarriedFact[](1);
        c[0] = SvmBridgeHub.CarriedFact(9, messenger);
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        as_(0);
        hub.confirmDeliveries(c);
        vm.expectRevert(SvmBridgeVotes.Unknown.selector);
        as_(0);
        hub.confirmActions(c);
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        as_(0);
        hub.payOut(address(minter), 1);
    }

    /// Late reports change nothing, and don't stop the rest of their batch.
    function test_lateReportsAreSkipped() public {
        vm.deal(address(this), 10 * ONE);
        hub.fundRewards{value: 10 * ONE}();
        uint256 a = outSteem(alice, bob, 10 * ONE, ONE);
        uint256 b = outSteem(alice, bob, 10 * ONE, ONE);
        signWithdrawal(a, who(0, 1, 2));
        signWithdrawal(b, who(0, 1, 2));
        deliver(a);
        deliver(b);
        confirmDelivery(a, who(0, 1, 2));
        assertEq(book.owed(messenger, 0), ONE);
        assertEq(hub.withdrawal(a).messenger, messenger);
        SvmBridgeHub.CarriedFact[] memory c = new SvmBridgeHub.CarriedFact[](2);
        (c[0], c[1]) = (SvmBridgeHub.CarriedFact(a, messenger), SvmBridgeHub.CarriedFact(b, messenger));
        for (uint256 i; i < 4; ++i) {
            as_(i);
            hub.confirmDeliveries(c);
        }
        assertEq(book.owed(messenger, 0), 2 * ONE); // each fee once
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1, 2));
        carry(n);
        confirmAction(n, messenger, who(0, 1, 2));
        assertEq(book.owed(messenger, 0), 4 * ONE);
        assertTrue(votes.action(n).carried);
        confirmAction(n, messenger, who(3, 4)); // no second reward
        assertEq(book.owed(messenger, 0), 4 * ONE);
        assertEq(book.rewardPool(), 8 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 5 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        pay(1);
        confirmReturn(1, who(3)); // can't reopen a paid return
        assertTrue(hub.returnState(address(minter), 1).paid);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        pay(1);
    }

    function test_setConfirmedOnceEach() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 2_000 * ONE, 3);
        as_(0);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        as_(0);
        hub.confirmSetUpdate(h, messenger);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        as_(0);
        hub.confirmSetUpdate(h, messenger);
        as_(1);
        hub.confirmSetUpdate(h, messenger);
        assertTrue(sets.activeHash() != h); // 5000 of the old, 4168 of the new
    }

    function test_setRewardGoesToTheCarrier() public {
        vm.deal(address(this), 10 * ONE);
        hub.fundRewards{value: 10 * ONE}();
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 2_000 * ONE, 3);
        newSet();
        assertEq(book.owed(messenger, 0), 2 * ONE);
    }

    function test_signSetOnlyThePendingOne() public {
        bytes32 h = sets.activeHash();
        T.Sig memory s = sign(vals[0].signer, hub.setDigest(h));
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        as_(0);
        hub.signSet(h, s);
    }

    // ---- fees

    function test_raiseFeeRules() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        vm.startPrank(alice);
        vm.expectRevert(SvmBridgeHub.BadAmount.selector);
        hub.raiseMessengerFee(id);
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        hub.raiseMessengerFee{value: 1}(id + 1);
        hub.raiseMessengerFee{value: 5}(id);
        vm.stopPrank();
        assertEq(custody.fees(0), 5);
        assertEq(hub.withdrawal(id).fee, 5);
    }

    /// Fees earned before registering, or with a payee set, go to the right place; the bridge key and the payee may claim.
    function test_whoGetsTheFees() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        address nobody = makeAddr("never registered");
        f[0] = SvmBridgeHub.CarriedFact(id, nobody);
        for (uint256 i; i < 3; ++i) {
            as_(i);
            hub.confirmDeliveries(f);
        }
        vm.prank(nobody);
        hub.claimFees(nobody, 0);
        assertEq(nobody.balance, ONE); // no payee: to itself
        address payee = makeAddr("payee");
        vm.prank(messenger);
        book.setPayee(payee);
        for (uint256 k; k < 2; ++k) {
            id = outSteem(alice, bob, 10 * ONE, ONE);
            signWithdrawal(id, who(0, 1, 2));
            deliver(id);
            confirmDelivery(id, who(0, 1, 2));
            vm.prank(k == 0 ? payee : vals[0].signer);
            hub.claimFees(messenger, 0);
            assertEq(payee.balance, (k + 1) * ONE);
        }
        assertEq(custody.fees(0), 0);
    }

    // ---- messengers

    function test_messengerStates() public {
        as_(1);
        vm.expectRevert(SvmBridgeHub.NotMessenger.selector); // never asked
        hub.leaveMessenger();
        as_(1);
        hub.registerMessenger();
        uint256 add = votes.count();
        as_(1);
        hub.leaveMessenger(); // may withdraw a pending request
        uint256 rem = votes.count();
        assertEq(rem, add + 1);
        as_(1);
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        hub.registerMessenger();
        as_(1);
        vm.expectRevert(SvmBridgeHub.NotMessenger.selector); // the removal is still open
        hub.leaveMessenger();
        vm.warp(block.timestamp + 7 days + 1);
        as_(1);
        hub.leaveMessenger(); // expired: ask again
        assertEq(votes.count(), rem + 1);
        (address[] memory list,) = hub.messengers();
        assertEq(list.length, 2);
    }

    /// An older approval reported late doesn't undo a newer request.
    function test_lateMessengerReportsDontCount() public {
        as_(1);
        hub.registerMessenger();
        uint256 add = votes.count();
        as_(1);
        hub.leaveMessenger();
        uint256 rem = votes.count();
        confirmAction(add, messenger, who(0, 1, 2));
        assertEq(uint8(statusOf(vals[1].op)), uint8(SvmBridgeHub.MessengerStatus.Leaving));
        assertEq(infoOf(vals[1].op).lastVote, add);
        confirmAction(rem, messenger, who(0, 1, 2));
        assertEq(uint8(statusOf(vals[1].op)), uint8(SvmBridgeHub.MessengerStatus.None));
        // The other way round: the removal first, then the older approval.
        as_(2);
        hub.registerMessenger();
        add = votes.count();
        as_(2);
        hub.leaveMessenger();
        rem = votes.count();
        confirmAction(rem, messenger, who(0, 1, 2));
        confirmAction(add, messenger, who(0, 1, 2));
        assertEq(uint8(statusOf(vals[2].op)), uint8(SvmBridgeHub.MessengerStatus.None));
        assertEq(infoOf(vals[2].op).lastVote, rem);
        // Asking again doesn't list it twice.
        as_(2);
        hub.registerMessenger();
        (address[] memory list,) = hub.messengers();
        assertEq(list.length, 3);
    }

    function test_registerNeedsABondedValidator() public {
        STAKING.jail(vals[1].op); // still in the set
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        as_(1);
        hub.registerMessenger();
    }

    function test_messengerMayApplyVotes() public {
        uint256 n = vote(T.SET_CAP, A0, 5 * ONE, who(0, 1, 2));
        vm.prank(messenger); // the operator address, not in the set itself
        hub.applyVote(n);
        assertEq(custody.capOf(T.STEEM), 5 * ONE);
    }

    /// After a migration, tokens sent back through the new contract count too, and so do late ones from the old.
    function test_returnsFromTheNewMinter() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        BridgeMinter next = replacement(minter);
        uint256 n = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 7 days);
        vm.prank(messenger);
        minter.applySetting(N(n));
        confirmAction(n, messenger, who(0, 1, 2));
        assertTrue(hub.knownMinter(address(next)) && hub.knownMinter(address(minter)));
        minter = next;
        vm.prank(bob);
        next.returnTokens(T.STEEM, 40 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        uint256 before = alice.balance;
        pay(1);
        assertEq(alice.balance - before, 40 * ONE);
    }

    // ---- setup, retirement

    function test_configuration() public view {
        assertEq(address(hub.custody()), address(custody));
        assertEq(address(hub.tokens()), address(tokens));
        assertEq(hub.gov(), GOV);
        assertEq(hub.remoteChainId(), REMOTE);
        assertEq(votes.raiseDelay(), 48 hours);
        assertEq(votes.hub(), address(hub));
        assertEq(hub.unpauseDelay(), 48 hours);
        assertEq(hub.setInterval(), 24 hours);
        assertEq(hub.messengerMinBalance(), 5e15);
        assertEq(book.messengerReward(), 2 * ONE);
        assertEq(sets.jailGraceBlocks(), 14_400);
        assertEq(custody.gov(), GOV);
        assertEq(custody.raiseDelay(), 48 hours);
        assertTrue(hub.knownMinter(address(minter)));
    }

    function test_retiredHubRefusesEveryWrite() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, ONE);
        vm.prank(GOV);
        hub.retire();
        bytes4 no = SvmBridgeHub.IsRetired.selector;
        T.Sig memory s;
        bytes[17] memory calls = [
            abi.encodeCall(hub.raiseMessengerFee, (id)),
            abi.encodeCall(hub.payOut, (address(minter), 1)),
            abi.encodeCall(hub.signWithdrawals, (new uint256[](0), new T.Sig[](0))),
            abi.encodeCall(hub.signSet, (bytes32(0), s)),
            abi.encodeCall(hub.signAction, (1, s)),
            abi.encodeCall(hub.applyVote, (1)),
            abi.encodeCall(hub.describeRpc, ("a", "https://a.example")),
            abi.encodeCall(hub.confirmReturns, (new SvmBridgeHub.ReturnFact[](0))),
            abi.encodeCall(hub.confirmDeliveries, (new SvmBridgeHub.CarriedFact[](0))),
            abi.encodeCall(hub.confirmActions, (new SvmBridgeHub.CarriedFact[](0))),
            abi.encodeCall(hub.confirmSetUpdate, (bytes32(0), messenger)),
            abi.encodeCall(hub.startSetUpdate, ()),
            abi.encodeCall(hub.registerMessenger, ()),
            abi.encodeCall(hub.leaveMessenger, ()),
            abi.encodeCall(hub.dropMessenger, (messenger)),
            abi.encodeCall(hub.claimFees, (messenger, 0)),
            abi.encodeCall(hub.fundRewards, ())
        ];
        for (uint256 i; i < calls.length; ++i) {
            as_(0);
            (bool ok, bytes memory out) = address(hub).call(calls[i]);
            assertFalse(ok);
            assertEq(bytes4(out), no);
        }
        createFails(T.PAUSE, A0, 0, SvmBridgeVotes.IsRetired.selector);
    }

    // ---- reentrancy

    /// A listed token that calls back, or a recipient that does, can't enter the hub again.
    function test_recipientCantReenterTheHub() public {
        Again r = new Again();
        sendOut(T.STEEM, bob, 100 * ONE);
        vm.startPrank(bob);
        minter.returnTokens(T.STEEM, 5 * ONE, address(r));
        minter.returnTokens(T.STEEM, 6 * ONE, address(r));
        vm.stopPrank();
        confirmReturn(1, who(0, 1, 2));
        confirmReturn(2, who(0, 1, 2));
        r.arm(address(hub), abi.encodeCall(hub.payOut, (address(minter), 2)));
        pay(1);
        assertEq(bytes4(r.answer()), bytes4(keccak256("ReentrancyGuardReentrantCall()")));
        assertEq(address(r).balance, 5 * ONE);
        // Also from a fee payment.
        uint256 id = outSteem(alice, bob, 10 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        vm.prank(messenger);
        book.setPayee(address(r));
        r.arm(address(hub), abi.encodeCall(hub.bridgeOut, (T.STEEM, bob, ONE, 0)));
        vm.prank(messenger);
        hub.claimFees(messenger, 0);
        assertEq(bytes4(r.answer()), bytes4(keccak256("ReentrancyGuardReentrantCall()")));
    }
}

contract Again {
    address target;
    bytes data;
    bytes public answer;

    function arm(address t, bytes memory d) external {
        (target, data) = (t, d);
    }

    receive() external payable {
        (bool ok, bytes memory out) = target.call(data);
        require(!ok, "got back in");
        answer = out;
    }
}
