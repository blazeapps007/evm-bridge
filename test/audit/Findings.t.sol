// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Proofs for the findings of the formal/static audit. Every test passes on the unchanged contracts, so a pass means the
/// problem exists.
contract FormalFindingsTest is BaseTest {
    address constant A0 = address(0);

    function apply_(uint256 nonce) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(nonce);
    }

    function carrySigs(uint256 nonce) internal view returns (T.ValidatorSet memory set, T.Sig[] memory s) {
        set = activeSet();
        s = stored(set, hub.actionDigest(nonce));
    }

    /// F-1. The smallest validator (weight 1 of 10000) uses up 256 action numbers. After that BNB refuses every action the
    /// hub can create: here a pause signed by the whole set, and a migration.
    function test_F1_oneValidatorBlocksEveryActionOnBNB() public {
        assertEq(sets.weightIn(sets.activeHash(), vals[4].signer), 1);
        uint256 gasBefore = gasleft();
        for (uint256 i; i < 256; ++i) {
            vote(T.SET_MIN_AMOUNT, A0, type(uint256).max - i, who(4));
        }
        emit log_named_uint("gas used by the attacker, including test overhead", gasBefore - gasleft());

        uint256 p = vote(T.PAUSE, A0, 0, all());
        assertTrue(hub.paused()); // SteemVM is paused
        (T.ValidatorSet memory set, T.Sig[] memory s) = carrySigs(p);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(p, set, s);
        assertFalse(minter.paused()); // BNB isn't, although 100% signed

        uint256 m = vote(T.MIGRATE, address(sbd), 0, all());
        (set, s) = carrySigs(m);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.migrate(m, address(sbd), set, s);

        // The only stepping stones are the attacker's own actions, and the hub stops taking signatures after 7 days.
        vm.warp(block.timestamp + 7 days + 1);
        for (uint256 n = minter.highestNonce() + 1; n <= minter.highestNonce() + 256; ++n) {
            if (n > hub.actionCount()) break;
            SvmBridgeHub.Action memory a = hub.action(n);
            if (a.passedAt != 0) assertGt(n, minter.highestNonce() + 256);
            bytes32 d = hub.actionDigest(n);
            T.Sig memory sig = sign(vals[0].signer, d);
            vm.expectRevert(SvmBridgeHub.Expired.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, a.kind, a.target, a.value, sig);
        }
    }

    /// F-1, second form: BNB is paused already. Nobody can unpause it any more, so all wrapped tokens stay frozen in place.
    function test_F1_oneValidatorMakesAPausePermanent() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        for (uint256 i; i < 256; ++i) {
            vote(T.SET_MIN_AMOUNT, A0, type(uint256).max - i, who(4));
        }
        vm.warp(block.timestamp + 8 days);
        uint256 u = vote(T.UNPAUSE, A0, 0, all());
        (T.ValidatorSet memory set, T.Sig[] memory s) = carrySigs(u);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.unpause(u, set, s);
        assertTrue(minter.paused());
    }

    /// F-1b. A new action must carry the very next number, and the signature covers it. Any validator that gets an action of its own in
    /// first makes everyone's attempt to start a pause fail, block after block.
    function test_F1b_oneValidatorCanDelayTheStartOfAPause() public {
        for (uint256 i; i < 20; ++i) {
            uint256 n = hub.actionCount() + 1;
            bytes32 d = T.digest(T.minterDomain(REMOTE, address(minter)), T.hashAction(n, T.PAUSE, A0, 0));
            T.Sig memory s = sign(vals[0].signer, d);
            vote(T.SET_MIN_AMOUNT, A0, type(uint256).max - i, who(4)); // same block, first
            vm.expectRevert(SvmBridgeHub.BadAction.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, T.PAUSE, A0, 0, s);
            vm.roll(vm.getBlockNumber() + 1); // via_ir may read block.number once for the whole loop
        }
    }

    /// F-2. A raise queued on BNB during a pause isn't cancelled by it and applies in the same minute the pause ends. The hub
    /// refuses the same thing.
    function test_F2_raiseQueuedDuringPauseSurvivesIt() public {
        uint256 raise = vote(T.SET_DAILY_LIMIT, A0, 1_000_000 * ONE, who(0, 1, 2));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(raise);
        carry(raise); // accepted by BNB
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        carry(u);
        vm.prank(relayer);
        minter.applySetting(raise);
        assertEq(minter.assetInfo(T.STEEM).dailyLimit, 1_000_000 * ONE);
    }

    /// F-3. A pause that passed on the hub but was never carried stays usable for ever. Unpausing the hub doesn't kill it, and
    /// BNB refuses the unpause that would. One relayer can use it at any later time.
    function test_F3_uncarriedPauseCanBeUsedMuchLater() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2)); // passed, nobody carries it
        uint256 u = vote(T.UNPAUSE, A0, 0, all());
        apply_(u);
        assertFalse(hub.paused());
        (T.ValidatorSet memory set, T.Sig[] memory s) = carrySigs(u);
        vm.expectRevert(BridgeMinter.NotPaused.selector);
        vm.prank(relayer);
        minter.unpause(u, set, s); // so the old pause can't be made stale this way
        vm.warp(block.timestamp + 200 days);
        carry(p);
        assertTrue(minter.paused());
    }

    /// F-4. A vote that failed and expired on the hub can still pass on BNB later, when the signers' weights have grown.
    function test_F4_expiredVoteCarriedAfterWeightsChange() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1)); // 5000 of 10000: not passed
        vm.warp(block.timestamp + 30 days);
        assertEq(hub.action(p).passedAt, 0);
        STAKING.set(vals[0].op, 9_000 * ONE, 3);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory one = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, one);
        }
        T.ValidatorSet memory cur = activeSet();
        T.Sig[] memory s = stored(cur, d);
        T.ValidatorSet memory next = setOf(h);
        vm.prank(relayer);
        minter.updateValidatorSet(next, cur, s);
        for (uint256 i; i < 3; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, relayer);
        }
        carry(p);
        assertTrue(minter.paused());
        assertFalse(hub.paused());
    }

    /// F-5. A daily limit of 2^255 or more, for example "unlimited" as 2^256 - 1, turns negative in the comparison and stops every
    /// delivery and payout instead.
    function test_F5_hugeDailyLimitStopsThePayouts() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        uint256 raise = vote(T.SET_DAILY_LIMIT, A0, type(uint256).max, who(0, 1, 2));
        apply_(raise);
        carry(raise);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 50 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        vm.prank(relayer);
        minter.applySetting(raise);
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        vm.prank(vals[0].signer);
        hub.payOut(address(minter), 1);
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        vm.prank(relayer);
        minter.deliver(id, T.STEEM, bob, 10 * ONE, set, s);
    }

    /// F-6. One validator of any weight can describe RPC entries without limit, and none is ever removed. Reading the shared list
    /// then needs more gas than a node allows for one call (25 million, app.toml), so no oracle can load it.
    function test_F6_oneValidatorMakesTheRpcListUnreadable() public {
        bytes memory pad = new bytes(100);
        for (uint256 i; i < 100; ++i) {
            pad[i] = "a";
        }
        uint256 used;
        for (uint256 i; i < 1_000; ++i) {
            string memory url = string.concat("https://", vm.toString(100_000 + i), string(pad));
            vm.prank(vals[4].signer);
            uint256 g = gasleft();
            hub.describeRpc("x", url);
            used += g - gasleft();
        }
        emit log_named_uint("gas used by the attacker", used);
        vm.cool(address(rpcs));
        uint256 before = gasleft();
        uint256 n = rpcs.list().length;
        emit log_named_uint("gas for one list() call, 1004 entries", before - gasleft());
        assertEq(n, 1_004);
        vm.cool(address(rpcs));
        vm.expectRevert();
        rpcs.list{gas: 20_000_000}();
    }
}
