// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Exact thresholds and page limits the 89 existing tests don't check. Each test kills at least one mutant that survived them.
contract MissingEdgesTest is BaseTest {
    address constant A0 = address(0);

    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](4); // validators 0 and 1 hold exactly 7500, with 2 exactly 9000
        (s[0], s[1], s[2], s[3]) = (5_000 * ONE, 2_500 * ONE, 1_500 * ONE, 1_000 * ONE);
    }

    /// Exactly 9000 unpauses at once, on both chains.
    function test_fastUnpauseAtExactly9000() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        carry(u);
        assertFalse(hub.paused());
        assertFalse(minter.paused());
    }

    /// Exactly 7500 confirms a set update, whether it's 7500 of the old set or of the new one.
    function test_setConfirmedAtExactly7500() public {
        confirmsWith(1_250); // 7500 of the old set, less of the new
        confirmsWith(1_000); // and the other way round
    }

    function confirmsWith(uint256 stake3) internal {
        STAKING.set(vals[3].op, stake3 * ONE, 3);
        vm.warp(sets.lastChange() + 3 days);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 a = sets.activeHash();
        uint256 old = uint256(sets.weightIn(a, vals[0].signer)) + sets.weightIn(a, vals[1].signer);
        uint256 next = uint256(sets.weightIn(h, vals[0].signer)) + sets.weightIn(h, vals[1].signer);
        assertEq(old > next ? old : next, 7_500);
        assertLt(old > next ? next : old, 7_500);
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 2; ++i) {
            T.Sig memory s = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, s);
        }
        if (old < 7_500) {
            // The new set can't confirm itself before the old one has signed it.
            for (uint256 i; i < 2; ++i) {
                if (i == 1) vm.expectRevert(SvmBridgeHub.NotPassed.selector);
                vm.prank(vals[i].signer);
                hub.confirmSetUpdate(h, messenger);
            }
            T.Sig memory s3 = sign(vals[2].signer, d);
            vm.prank(vals[2].signer);
            hub.signSet(h, s3);
            vm.prank(vals[1].signer);
            hub.confirmSetUpdate(h, messenger);
            assertEq(sets.activeHash(), h);
            return;
        }
        vm.prank(vals[0].signer);
        hub.confirmSetUpdate(h, messenger);
        assertTrue(sets.activeHash() != h);
        vm.prank(vals[1].signer);
        hub.confirmSetUpdate(h, messenger);
        assertEq(sets.activeHash(), h);
    }

    /// A page that starts late and has room for more than what is left.
    function test_pageEndsWithTheList() public {
        sendOut(T.STEEM, bob, 10 * ONE);
        sendOut(T.STEEM, bob, 11 * ONE);
        sendOut(T.STEEM, bob, 12 * ONE);
        for (uint256 max = 2; max <= 5; ++max) {
            assertEq(minter.deliveriesFrom(1, max).length, 2);
        }
    }

    /// Key registrations are bound to this chain and this hub.
    function test_keyRegistrationDomain() public view {
        assertEq(sets.domainSeparator(), T.hubDomain(LOCAL, address(hub)));
    }

    /// Exactly 90% of the stake registered is enough to start, and a hub retired before that can't start.
    function test_startAtExactly90Percent() public {
        for (uint256 i; i < 4; ++i) {
            STAKING.set(vals[i].op, 0, 1);
        }
        delete vals;
        addValidator("x0", 9_000 * ONE);
        addValidator("x1", 1_000 * ONE);
        deployAll();
        registerKey(0);
        uint256 snap = vm.snapshotState();
        vm.prank(GOV);
        hub.retire();
        vm.expectRevert(SvmBridgeHub.IsRetired.selector);
        vm.prank(vals[0].signer);
        hub.start();
        vm.revertToState(snap);
        vm.prank(vals[0].signer);
        hub.start();
        assertTrue(sets.activeHash() != 0);
    }
}
