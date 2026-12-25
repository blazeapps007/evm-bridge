// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// Fees: 0.10% of what leaves for BNB, plus STEEM for the messenger's gas. Coming back is free.
contract FeesTest is BaseTest {
    uint256 constant GAS_FEE = 4 * ONE / 10;

    function setUp() public override {
        (bridgeFeeBps, messengerFee) = (10, GAS_FEE);
        super.setUp();
    }

    function claim(address account, uint32 asset) internal returns (uint256 got) {
        ERC20 token = ERC20(custody.tokenOf(asset));
        address to = book.payeeOf(account);
        uint256 before = asset == T.STEEM ? to.balance : token.balanceOf(to);
        vm.prank(vals[3].signer);
        hub.claimFees(account, asset);
        return (asset == T.STEEM ? to.balance : token.balanceOf(to)) - before;
    }

    function finish(uint256 id) internal {
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
    }

    /// 1,000 STEEM out: 999 arrive, and the fee of 1 is split 25 / 25 / 50.
    function test_steem() public {
        uint256 had = alice.balance;
        uint256 id = outSteem(alice, bob, 1_000 * ONE, GAS_FEE);
        assertEq(had - alice.balance, 1_000 * ONE + GAS_FEE, "one payment covers both");
        assertEq(custody.locked(T.STEEM), 999 * ONE);
        assertEq(custody.fees(T.STEEM), ONE + GAS_FEE);
        assertEq(book.owed(treasury, T.STEEM), 0, "nothing is earned before the delivery");
        finish(id);
        assertEq(wSTEEM.balanceOf(bob), 999 * ONE);

        address m = messenger; // also validator 0, with 25% of the weight
        assertEq(claim(treasury, T.STEEM), ONE / 4);
        assertEq(claim(m, T.STEEM), ONE / 2 + GAS_FEE + ONE / 16);
        assertEq(claim(vals[1].op, T.STEEM), ONE / 16);
        assertEq(claim(vals[2].op, T.STEEM), ONE / 16);
        assertEq(claim(vals[3].op, T.STEEM), ONE / 4 * 2_499 / 10_000);
        assertEq(claim(vals[4].op, T.STEEM), ONE / 4 / 10_000);
        assertEq(custody.fees(T.STEEM), 0);
        backed();
    }

    /// For other tokens the bridge fee is in that token and the messenger's gas in STEEM.
    function test_tokens() public {
        uint256 id = outSbd(alice, bob, 40 * ONE, GAS_FEE);
        finish(id);
        assertEq(wSBD.balanceOf(bob), 40 * ONE - ONE / 25);
        assertEq(claim(treasury, T.SBD), ONE / 100);
        assertEq(claim(vals[1].op, T.SBD), ONE / 400);
        assertEq(claim(messenger, T.SBD), ONE / 50 + ONE / 400);
        assertEq(claim(messenger, T.STEEM), GAS_FEE);
        id = outToken(T.SHERPA, alice, bob, 100_000 * ONE, GAS_FEE);
        finish(id);
        assertEq(wSHERPA.balanceOf(bob), 99_900 * ONE);
        assertEq(claim(treasury, T.SHERPA), 25 * ONE);
        backed();
    }

    /// A token from BNB pays its fee in the wrapped token, which stays backed.
    function test_wrappedToken() public {
        MockToken usdt = new MockToken("Tether USD", "USDT", 6);
        usdt.mint(alice, 1_000e6);
        uint32 a = addToken(T.Token(REMOTE, address(usdt), 6, "Tether USD", "USDT", 20_000e6, 5_000e6, 1e6));
        vm.startPrank(alice);
        usdt.approve(address(vault), 1_000e6);
        uint256 n = minter.depositTokens(a, 1_000e6, alice);
        vm.stopPrank();
        confirmReturn(n, who(0, 1, 2));
        pay(n);
        ERC20 w = ERC20(custody.tokenOf(a));
        assertEq(w.balanceOf(alice), 1_000e6, "bringing it in is free");
        vm.prank(alice);
        uint256 id = hub.bridgeOut{value: GAS_FEE}(a, bob, 1_000e6, GAS_FEE);
        assertEq(w.totalSupply(), 1e6);
        finish(id);
        assertEq(usdt.balanceOf(bob), 999e6);
        assertEq(claim(treasury, a), 250_000);
        assertEq(w.balanceOf(treasury), 250_000);
        backed();
    }

    function test_comingBackIsFree() public {
        finish(outSteem(alice, bob, 100 * ONE, GAS_FEE));
        uint256 fees = custody.fees(T.STEEM);
        uint256 all = wSTEEM.balanceOf(bob);
        vm.prank(bob);
        uint256 n = minter.returnTokens(T.STEEM, all, bob);
        confirmReturn(n, who(0, 1, 2));
        uint256 had = bob.balance;
        pay(n);
        assertEq(bob.balance - had, all);
        assertEq(custody.fees(T.STEEM), fees);
    }

    function test_messengerFeeIsRequired() public {
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeFees.FeeTooLow.selector, GAS_FEE));
        hub.bridgeOut{value: 10 * ONE + GAS_FEE - 1}(T.STEEM, bob, 10 * ONE, GAS_FEE - 1);
        (uint256 arrives, uint256 fee, uint256 gas_) = book.quote(10 * ONE);
        assertEq(arrives + fee, 10 * ONE);
        assertEq(fee, ONE / 100);
        assertEq(gas_, GAS_FEE);
        outSteem(alice, bob, 10 * ONE, 2 * GAS_FEE); // more is fine
    }

    // ------------------------------------------------------ what a delivery costs

    function report(uint256 i, uint256 fee) internal {
        vm.prank(vals[i].signer);
        book.reportFee(fee);
    }

    /// The middle of the reports counts, and only while 67% of the weight has made one.
    function test_reports() public {
        report(0, 1 * ONE);
        report(1, 2 * ONE);
        assertEq(book.messengerFee(), GAS_FEE, "50% isn't enough");
        report(2, 1_000 * ONE);
        assertEq(book.messengerFee(), 2 * GAS_FEE, "at most twice as much in an hour");
        vm.warp(block.timestamp + 1 hours);
        report(2, 1_000 * ONE);
        assertEq(book.messengerFee(), 4 * GAS_FEE);
        vm.warp(block.timestamp + 1 hours);
        report(2, 1_000 * ONE);
        assertEq(book.messengerFee(), 2 * ONE, "one that lies can't move it far");
        report(3, 1);
        assertEq(book.messengerFee(), 2 * ONE, "nor one at the other end");
        report(3, 3 * ONE);
        assertEq(book.messengerFee(), 2 * ONE, "a new report replaces the old one");

        vm.warp(block.timestamp + 1 days + 1);
        report(4, 9 * ONE);
        assertEq(book.messengerFee(), 2 * ONE, "old reports don't count, and the fee stays");
    }

    function test_onlyMembersReport() public {
        vm.expectRevert(SvmBridgeFees.NotValidator.selector);
        book.reportFee(ONE);
        vm.expectRevert(SvmBridgeFees.BadAmount.selector);
        report(0, 0);
        vm.expectRevert(SvmBridgeFees.BadAmount.selector);
        report(0, uint256(type(uint128).max) + 1);
    }

    /// Against a slow but obvious way to work out the middle.
    function testFuzz_middle(uint64[5] memory fees) public {
        uint256 m = type(uint256).max;
        while (book.messengerFee() != m) { // it at most doubles in an hour
            m = book.messengerFee();
            vm.warp(vm.getBlockTimestamp() + 1 hours);
            for (uint256 i; i < 5; ++i) {
                report(i, uint256(fees[i]) + 1);
            }
        }
        uint256 below;
        uint256 upTo;
        for (uint256 i; i < 5; ++i) {
            (, uint16 w) = sets.activeWeight(vals[i].signer);
            if (uint256(fees[i]) + 1 < m) below += w;
            if (uint256(fees[i]) + 1 <= m) upTo += w;
        }
        assertTrue(below < 5_000 && upTo >= 5_000, "not the middle");
    }

    /// Half the weight can't set a fee that nobody can pay: others have hours to notice.
    function testFuzz_L19_feeAtMostDoublesPerHour(uint128 lie, uint16[8] memory gaps) public {
        lie = uint128(bound(lie, 0, T.MAX_AMOUNT - 1));
        uint256 start = book.messengerFee();
        uint256 t = vm.getBlockTimestamp();
        for (uint256 k; k < 8; ++k) {
            vm.warp(vm.getBlockTimestamp() + gaps[k] % 2 hours);
            for (uint256 i; i < 3; ++i) {
                report(i, uint256(lie) + 1);
            }
            // Each hour that began since the start allows one more doubling.
            assertLe(book.messengerFee(), start << (1 + (vm.getBlockTimestamp() - t) / 1 hours));
        }
    }

    // ------------------------------------------------------------------- rights

    function test_payees() public {
        finish(outSteem(alice, bob, 1_000 * ONE, GAS_FEE));
        address safe = makeAddr("safe");
        vm.prank(vals[1].signer);
        book.setPayee(address(this)); // a stolen bridge key only moves its own, empty account
        vm.prank(vals[1].op);
        book.setPayee(safe);
        assertEq(claim(vals[1].op, T.STEEM), ONE / 16);
        assertEq(safe.balance, ONE / 16);
    }

    function test_strangersCantClaim() public {
        finish(outSteem(alice, bob, 1_000 * ONE, GAS_FEE));
        vm.prank(alice);
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        hub.claimFees(treasury, T.STEEM);
        vm.prank(treasury);
        hub.claimFees(treasury, T.STEEM);
        assertEq(treasury.balance, ONE / 4);
        vm.prank(treasury);
        vm.expectRevert(SvmBridgeFees.BadAmount.selector);
        hub.claimFees(treasury, T.STEEM);
    }

    function test_onlyTheTreasuryMovesIt() public {
        address next = makeAddr("next");
        vm.prank(vals[0].op);
        vm.expectRevert(SvmBridgeFees.OnlyTreasury.selector);
        book.setTreasury(next);
        vm.startPrank(treasury);
        vm.expectRevert(SvmBridgeFees.BadAddress.selector);
        book.setTreasury(address(0));
        book.setTreasury(next);
        vm.stopPrank();
        finish(outSteem(alice, bob, 1_000 * ONE, GAS_FEE));
        assertEq(book.owed(treasury, T.STEEM), 0);
        assertEq(claim(next, T.STEEM), ONE / 4);
    }

    function test_onlyTheHubWrites() public {
        bytes[3] memory calls = [
            abi.encodeCall(book.deliveredBy, (address(this), T.STEEM, ONE, ONE)),
            abi.encodeCall(book.take, (treasury, T.STEEM)),
            abi.encodeCall(book.setBridgeFee, (1))
        ];
        for (uint256 i; i < calls.length; ++i) {
            (bool ok, bytes memory why) = address(book).call(calls[i]);
            assertFalse(ok);
            assertEq(bytes4(why), SvmBridgeFees.OnlyHub.selector);
        }
    }

    /// 75% can change the bridge fee after 48 hours, up to 1%. A transfer under way keeps the fee it paid.
    function test_changeTheBridgeFee() public {
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        votes.propose(T.SET_BRIDGE_FEE, address(0), 101);
        uint256 id = outSteem(alice, bob, 1_000 * ONE, GAS_FEE);
        uint256 n = vote(T.SET_BRIDGE_FEE, address(0), 100, who(0, 1, 2));
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.TooEarly.selector);
        hub.applyVote(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertEq(book.bridgeFeeBps(), 100);
        assertEq(hub.withdrawal(id).bridgeFee, ONE);
        assertEq(hub.withdrawal(outSteem(alice, bob, 1_000 * ONE, GAS_FEE)).bridgeFee, 10 * ONE);
    }

    /// Whatever the amount, nothing is lost or made up, and what `claimable` says is what gets paid.
    function testFuzz_everythingIsPaidOut(uint256 amount, uint256 extra) public {
        amount = bound(amount, ONE, 5_000 * ONE);
        extra = bound(extra, 0, ONE);
        finish(outSteem(alice, bob, amount, GAS_FEE + extra));
        uint256 held = custody.fees(T.STEEM);
        assertEq(held, amount / 1_000 + GAS_FEE + extra);
        uint32[] memory one = new uint32[](1);
        uint256 paid;
        for (uint256 i; i <= vals.length; ++i) {
            address a = i == vals.length ? treasury : vals[i].op;
            uint256 due = book.claimable(a, one)[0];
            if (due == 0) continue;
            uint256 got = claim(a, T.STEEM);
            assertApproxEqAbs(got, due, 1); // the pool's rounding, once it's split
            paid += got;
        }
        assertEq(paid + custody.fees(T.STEEM), held);
        assertLt(custody.fees(T.STEEM), 10_000, "only rounding is left");
        backed();
    }

    /// Someone who refuses STEEM only blocks its own earnings.
    function test_refusingPayee() public {
        finish(outSteem(alice, bob, 1_000 * ONE, GAS_FEE));
        address no = address(new Rejecter());
        vm.prank(vals[1].op);
        book.setPayee(no);
        vm.prank(vals[1].op);
        vm.expectRevert(SvmBridgeCustody.TransferFailed.selector);
        hub.claimFees(vals[1].op, T.STEEM);
        assertEq(claim(vals[2].op, T.STEEM), ONE / 16);
        vm.prank(vals[1].op);
        book.setPayee(bob);
        assertEq(claim(vals[1].op, T.STEEM), ONE / 16);
    }

    function test_constructorChecks() public {
        vm.expectRevert(SvmBridgeFees.BadAddress.selector);
        this.newFees(address(0), treasury, 10, ONE);
        vm.expectRevert(SvmBridgeFees.BadAddress.selector);
        this.newFees(address(hub), address(0), 10, ONE);
        vm.expectRevert(SvmBridgeFees.BadAmount.selector);
        this.newFees(address(hub), treasury, 101, ONE);
    }
}
