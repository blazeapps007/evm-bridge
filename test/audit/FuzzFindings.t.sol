// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Minimal forms of the problems from the stateful fuzzing (audits/2026-12-23-internal/fuzz). Everything runs on the unchanged contracts.
contract FuzzFindingsTest is BaseTest {
    function applyVote_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function tryVoteOne(uint256 nonce, uint8 kind, address target, uint256 value, uint256 i)
        internal
        returns (bool ok, bytes memory why)
    {
        bytes32 d = T.digest(T.minterDomain(REMOTE, hub.minter()), T.hashAction(nonce, kind, target, value));
        T.Sig memory s = sign(vals[i].signer, d);
        vm.prank(vals[i].signer);
        (ok, why) = address(hub).call(abi.encodeCall(hub.signAction, (nonce, kind, target, value, s)));
    }

    /// Pause, 75% vote to unpause, and during the 48 h wait 67% pause again (the reason the wait exists).
    /// The first unpause can never be applied or carried, stays "open" for ever, and blocks every later one.
    function test_repauseLocksTheBridgeForGood() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2)); // 7500: passed, now waits 48 h
        vm.warp(block.timestamp + 24 hours);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2))); // a second pause restarts the wait

        // From here 100% of the validators want to unpause, for a year.
        voteOpen(u, who(3, 4));
        for (uint256 week; week < 52; ++week) {
            vm.warp(block.timestamp + 7 days);
            vm.expectRevert(SvmBridgeHub.Expired.selector); // it's older than the second pause
            applyVote_(u);
            T.ValidatorSet memory set = activeSet();
            T.Sig[] memory s = stored(set, hub.actionDigest(u));
            vm.expectRevert(BridgeMinter.StaleNonce.selector); // and BNB has seen a higher nonce
            vm.prank(relayer);
            minter.unpause(u, set, s);
            // A new vote is refused, whoever starts it.
            for (uint256 i; i < vals.length; ++i) {
                (bool ok, bytes memory why) = tryVoteOne(hub.actionCount() + 1, T.UNPAUSE, address(0), 0, i);
                assertFalse(ok);
                assertEq(bytes4(why), SvmBridgeHub.AlreadyDone.selector);
            }
        }
        // Pausing once more doesn't help either.
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        (bool again,) = tryVoteOne(hub.actionCount() + 1, T.UNPAUSE, address(0), 0, 0);
        assertFalse(again);
        assertTrue(hub.paused() && minter.paused());
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(alice);
        hub.bridgeOut{value: 10 * ONE}(T.STEEM, bob, 10 * ONE, 0);

        // The only way out without a chain upgrade or a new minter: 75% report, falsely, that BNB carried it.
        confirmAction(u, relayer, who(0, 1, 2));
        uint256 u2 = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        applyVote_(u2);
        carry(u2);
        assertFalse(hub.paused() || minter.paused());
    }

    /// One validator, here with weight 1 of 10000, opens 257 votes that only exist on SteemVM. Every later
    /// action has a nonce more than 256 above the highest BNB has seen, so BNB refuses all of them.
    function test_oneValidatorDisablesPauseOnBNB() public {
        uint256 rogue = 4;
        assertEq(sets.weightIn(sets.activeHash(), vals[rogue].signer), 1);
        for (uint256 i; i < 257; ++i) {
            voteOne(hub.actionCount() + 1, T.SET_RELAY_REWARD, address(0), 1_000 + i, rogue);
        }
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3)); // 9999 of 10000
        assertTrue(hub.paused());
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(p));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(p, set, s);
        assertFalse(minter.paused());
        // No nonce BNB would still take belongs to an action it could carry.
        for (uint256 n = minter.highestNonce() + 1; n <= minter.highestNonce() + 256; ++n) {
            assertEq(hub.action(n).kind, T.SET_RELAY_REWARD);
        }
        // Settings, relayers and migrations are refused the same way.
        uint256 c = vote(T.SET_CAP, address(0), ONE, who(0, 1, 2, 3));
        s = stored(set, hub.actionDigest(c));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.queueSetting(c, T.SET_CAP, address(0), ONE, set, s);

        // Way out: validators sign a pause with a number BNB still takes and pass it on outside the hub, which
        // neither the hub nor the oracle can do.
        uint256 low = minter.highestNonce() + 1;
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(low, T.PAUSE, address(0), 0)), who(0, 1, 2));
        vm.prank(relayer);
        minter.pause(low, set, s);
        assertTrue(minter.paused());
    }

    /// A signed set update carried to the OLD minter just after a migration. SteemVM then counts set 2, the
    /// new minter still holds set 1, and no later update can ever have the nonce the new minter wants.
    function test_setUpdateOnMigratedMinterSplitsTheSets() public {
        T.ValidatorSet memory none;
        vm.chainId(REMOTE);
        BridgeMinter next = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(minter), new T.Token[](0),
            [uint256(48 hours), 48 hours, 7 days]
        );
        vm.chainId(LOCAL);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days - 1 hours);
        STAKING.set(vals[0].op, 3500 * ONE, 3);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 5; ++i) {
            T.Sig memory one = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, one);
        }
        T.ValidatorSet memory old = activeSet();
        T.Sig[] memory s = stored(old, d);
        vm.warp(block.timestamp + 1 hours);
        vm.startPrank(relayer);
        minter.applySetting(m); // the migration ends …
        minter.updateValidatorSet(setOf(h), old, s); // … and the old contract still takes the update
        vm.stopPrank();
        for (uint256 i; i < 3; ++i) { // the hub still follows the old contract, so oracles confirm this
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, relayer);
        }
        confirmAction(m, relayer, who(0, 1, 2));
        assertEq(hub.minter(), address(next));
        assertEq(sets.nonceOf(sets.activeHash()), 2);
        assertEq(next.setNonce(), 1);

        // The next update has nonce 3; the new minter only takes 2.
        vm.warp(block.timestamp + 2 days);
        STAKING.set(vals[1].op, 9000 * ONE, 3);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        h = sets.pendingHash();
        d = hub.setDigest(h);
        for (uint256 i; i < 5; ++i) {
            T.Sig memory one = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, one);
        }
        s = stored(old, d);
        T.ValidatorSet memory third = setOf(h);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        next.updateValidatorSet(third, old, s);
        // And set 2 can't be signed for the new minter: it's active, no longer pending.
        bytes32 active = sets.activeHash();
        T.Sig memory again = sign(vals[0].signer, hub.setDigest(active));
        vm.expectRevert(SvmBridgeHub.Unknown.selector);
        vm.prank(vals[0].signer);
        hub.signSet(active, again);

        // Way out: enough members of set 1 sign set 2 for the new minter outside the hub.
        T.ValidatorSet memory two = setOf(active);
        s = bundle(old, hub.setDigest(active), who(0, 1, 2));
        vm.prank(relayer);
        next.updateValidatorSet(two, old, s);
        assertEq(next.setHash(), sets.activeHash());
    }

    /// One validator, here with weight 1, leaves a half-voted pause open while the bridge is paused. The unpause
    /// gets a higher nonce. The next pause vote has to join the old one, so SteemVM pauses and BNB refuses it.
    function test_staleOpenPauseCannotReachBNB() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 trap = vote(T.PAUSE, address(0), 0, who(4)); // weight 1 of 10000
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        applyVote_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());

        vm.warp(block.timestamp + 6 days); // an attack starts: everyone wants to pause
        (bool ok, bytes memory why) = tryVoteOne(hub.actionCount() + 1, T.PAUSE, address(0), 0, 0);
        assertFalse(ok); // no new vote is possible: there is an open one
        assertEq(bytes4(why), SvmBridgeHub.AlreadyDone.selector);
        voteOpen(trap, who(0, 1, 2, 3));
        assertTrue(hub.paused());
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(trap));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(trap, set, s);
        assertFalse(minter.paused()); // BNB still mints and burns

        // Only a second vote stops BNB. An oracle in alarm doesn't start one, because SteemVM is paused already.
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }

    function migrateTo_() internal returns (uint256 m, BridgeMinter next) {
        T.ValidatorSet memory none;
        vm.chainId(REMOTE);
        next = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(minter), new T.Token[](0),
            [uint256(48 hours), 48 hours, 7 days]
        );
        vm.chainId(LOCAL);
        m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
    }

    /// The replacement starts with an empty 24-hour window, so two daily limits fit into one day.
    function test_migrationResetsTheDailyLimit() public {
        (uint256 m, BridgeMinter next) = migrateTo_();
        sendOut(T.STEEM, bob, 5_000 * ONE); // the whole daily limit
        vm.prank(relayer);
        minter.applySetting(m);
        confirmAction(m, relayer, who(0, 1, 2));
        minter = next;
        sendOut(T.STEEM, bob, 5_000 * ONE); // and again, in the same second
        assertEq(wSTEEM.totalSupply(), 10_000 * ONE);
        assertEq(next.assetInfo(T.STEEM).dailyLimit, 5_000 * ONE);
    }

    /// 67% pause after a migration was queued. When it ends the replacement is not paused, without an unpause
    /// vote and without the 48 hours.
    function test_migrationDropsThePauseOnBNB() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        uint256 open = outSteem(alice, bob, 50 * ONE, 0);
        (uint256 m, BridgeMinter next) = migrateTo_();
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
        vm.prank(relayer);
        minter.applySetting(m);
        confirmAction(m, relayer, who(0, 1, 2));
        minter = next;
        assertTrue(hub.paused());
        assertFalse(next.paused());
        signWithdrawal(open, who(0, 1, 2)); // recording goes on while paused, as it should
        deliver(open); // and BNB mints although the bridge is paused
        assertEq(wSTEEM.balanceOf(bob), 150 * ONE);
        vm.prank(bob);
        next.returnTokens(T.STEEM, 10 * ONE, alice);
    }

    /// The same cause as the first test, for a setting: a passed vote that a newer one replaced stays open for
    /// good, so that value can never be voted for again.
    function test_replacedValueCannotBeVotedAgain() public {
        uint256 a = vote(T.SET_CAP, address(0), 20_000 * ONE, who(0, 1, 2));
        uint256 b = vote(T.SET_CAP, address(0), 10_000 * ONE, who(0, 1, 2));
        applyVote_(b); // the newer one goes first, on both chains
        carry(b);
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        applyVote_(a);
        vm.warp(block.timestamp + 365 days);
        (bool ok, bytes memory why) = tryVoteOne(hub.actionCount() + 1, T.SET_CAP, address(0), 20_000 * ONE, 0);
        assertFalse(ok);
        assertEq(bytes4(why), SvmBridgeHub.AlreadyDone.selector);
        (ok,) = tryVoteOne(hub.actionCount() + 1, T.SET_CAP, address(0), 20_000 * ONE + 1, 0);
        assertTrue(ok); // one unit more works
    }

    /// "No limit" written as the largest number becomes -1 when the contracts compare it, so nothing is paid.
    function test_hugeDailyLimitStopsEverything() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        uint256 n = vote(T.SET_DAILY_LIMIT, address(0), type(uint256).max, who(0, 1, 2));
        carry(n);
        applyVote_(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(relayer);
        minter.applySetting(n);
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        vm.prank(relayer);
        minter.deliver(id, T.STEEM, bob, 10 * ONE, set, s);
        vm.warp(block.timestamp + 26 hours);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 5 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        vm.prank(vals[0].signer);
        hub.payOut(address(minter), 1);
    }

    /// One validator can record any number of RPC addresses. Every vote about the list walks all of them, so
    /// removing a bad address costs more and more gas.
    function test_rpcListGrowsWithoutLimit() public {
        bytes32 one = keccak256(abi.encode("one", "https://one-b.example"));
        uint256 g = gasleft();
        assertTrue(rpcs.canSet(one, false));
        uint256 before = g - gasleft();
        vm.startPrank(vals[4].signer); // weight 1 of 10000
        for (uint256 i; i < 1_000; ++i) {
            hub.describeRpc("x", string.concat("https://junk.example/", vm.toString(i)));
        }
        vm.stopPrank();
        vm.cool(address(rpcs));
        g = gasleft();
        assertTrue(rpcs.canSet(one, false));
        uint256 afterwards = g - gasleft();
        emit log_named_uint("gas before", before);
        emit log_named_uint("gas with 1000 more", afterwards);
        assertGt(afterwards, 4_000_000);
    }
}
