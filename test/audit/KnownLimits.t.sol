// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Behaviour the audit of 23 December 2026 reported that stays as it is. Each test shows what happens and how it
/// ends, so that a change here is noticed.
contract KnownLimitsTest is BaseTest {
    address constant A0 = address(0);

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    /// M-8: after lowering a daily limit, larger transfers already on their way wait until it's raised again.
    function test_M8_loweredLimitHoldsLargerTransfers() public {
        sendOut(T.STEEM, bob, 5_000 * ONE);
        vm.warp(block.timestamp + 25 hours);
        uint256 id = outSteem(alice, bob, 4_000 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 3_000 * ONE, bob);
        confirmReturn(1, who(0, 1, 2));
        vm.warp(block.timestamp + 25 hours);
        uint256 n = vote(T.SET_DAILY_LIMIT, A0, 1_000 * ONE, who(0, 1, 2));
        carry(n);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        vm.warp(block.timestamp + 25 hours);
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        pay(1);
        n = vote(T.SET_DAILY_LIMIT, A0, 4_000 * ONE, who(0, 1, 2));
        carry(n);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        minter.applySetting(N(n));
        deliver(id);
        pay(1);
        assertEq(bob.balance, 3_000 * ONE);
        backed();
    }

    /// M-9: whoever holds 75% of the keys can use up withdrawal numbers by minting the smallest amount for them. Zero
    /// is refused, but one unit isn't. The locked funds stay in custody, for a chain upgrade to return.
    function test_M9_stolenKeysCanUseUpANumber() public {
        uint256 id = outSteem(alice, bob, 1_000 * ONE, 0);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s =
            bundle(set, T.digest(minter.domainSeparator(), T.hashDeliver(id, 0, bob, 1)), who(0, 1, 2));
        vm.prank(messenger);
        minter.deliver(id, 0, bob, 1, set, s);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.AlreadyDelivered.selector);
        this.deliverExternal(id);
        assertEq(custody.locked(0), 1_000 * ONE);
    }

    /// L-10: a transfer of exactly the full daily limit needs a day with nothing else delivered.
    function test_L10_fullLimitNeedsAFreeDay() public {
        sendOut(T.STEEM, bob, ONE);
        uint256 id = outSteem(alice, bob, 5_000 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
        vm.warp(block.timestamp + 25 hours);
        deliver(id);
    }

    /// L-11: transfers without a fee are accepted, and count towards the cap although no messenger has to take them.
    function test_L11_transfersWithoutFeeFillTheCap() public {
        uint256 id;
        for (uint256 i; i < 5; ++i) {
            id = outSteem(alice, bob, 5_000 * ONE, 0);
        }
        vm.deal(bob, 100 * ONE);
        vm.expectRevert(SvmBridgeCustody.CapExceeded.selector);
        vm.prank(bob);
        hub.bridgeOut{value: 11 * ONE}(T.STEEM, bob, 10 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2)); // a messenger that takes it, for nothing, frees nothing until it comes back
        deliver(id);
    }
}
