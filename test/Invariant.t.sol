// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// Random mixes of transfers both ways, returns, payouts, repeats, stake changes, limits, pauses, upgrades and
/// time. However they interleave, minted must never exceed locked, custody must hold what it owes, both sides
/// must agree on the validator set, and the bridge must be able to pause, resume and pay afterwards.
contract InvariantTest is BaseTest {
    uint256 public delivered;
    uint256 public paidOut;
    uint256[] openIds;
    uint256 confirmed;
    uint32 usdtId;
    MockToken usdt;

    function setUp() public override {
        (bridgeFeeBps, messengerFee) = (10, 4 * ONE / 10);
        super.setUp();
        usdt = new MockToken("Tether USD", "USDT", 6);
        usdt.mint(alice, 1e15);
        vm.prank(alice);
        usdt.approve(address(vault), type(uint256).max);
        usdtId = addToken(T.Token(REMOTE, address(usdt), 6, "Tether USD", "USDT", 20_000e6, 5_000e6, 1e6));
        bytes4[] memory f = new bytes4[](14);
        f[0] = this.doOut.selector;
        f[1] = this.doDeliver.selector;
        f[2] = this.doReturn.selector;
        f[3] = this.doConfirm.selector;
        f[4] = this.doPay.selector;
        f[5] = this.doTime.selector;
        f[6] = this.doLimit.selector;
        f[7] = this.doDeposit.selector;
        f[8] = this.doPause.selector;
        f[9] = this.doResume.selector;
        f[10] = this.doStake.selector;
        f[11] = this.doUpgrade.selector;
        f[12] = this.doClaim.selector;
        f[13] = this.doReport.selector;
        targetSelector(FuzzSelector(address(this), f));
        targetContract(address(this));
        targetSender(makeAddr("fuzzer")); // forge empties its senders' accounts, so it mustn't pick alice
    }

    function doOut(uint256 amount, uint8 which, uint256 fee) public {
        fee = bound(fee, book.messengerFee(), 6 * ONE);
        if (which % 4 == 0) {
            openIds.push(outSbd(alice, bob, bound(amount, ONE / 10, 50 * ONE), fee));
        } else if (which % 4 == 1) {
            openIds.push(outToken(T.SHERPA, alice, bob, bound(amount, 100 * ONE, 500_000 * ONE), fee));
        } else if (which % 4 == 2) {
            uint256 have = ERC20(custody.tokenOf(usdtId)).balanceOf(alice);
            if (have < 1e6) return;
            openIds.push(outToken(usdtId, alice, bob, bound(amount, 1e6, have < 5_000e6 ? have : 5_000e6), fee));
        } else {
            openIds.push(outSteem(alice, bob, bound(amount, ONE, 5_000 * ONE), fee));
        }
    }

    /// Anyone who may have earned something: a validator, or the treasury.
    function doClaim(uint256 who_, uint256 asset, uint256 by) public {
        who_ = who_ % (vals.length + 1);
        address account = who_ == vals.length ? treasury : vals[who_].op;
        uint32[] memory all = custody.assets();
        vm.prank(vals[by % vals.length].signer);
        hub.claimFees(account, all[asset % all.length]);
    }

    function doReport(uint256 i, uint256 fee) public {
        vm.prank(vals[i % vals.length].signer);
        book.reportFee(bound(fee, 1, 5 * ONE));
    }

    function doDeposit(uint256 amount) public {
        vm.prank(alice);
        minter.depositTokens(usdtId, bound(amount, 1e6, 5_000e6), alice);
    }

    function doDeliver(uint256 pick) public {
        if (openIds.length == 0) return;
        uint256 id = openIds[pick % openIds.length]; // may already be delivered: must then fail
        if (!minter.delivered(id)) {
            (address[] memory signers,,) = hub.signaturesOf(hub.withdrawalDigest(id));
            if (signers.length == 0) signWithdrawal(id, who(0, 1, 2, 3));
        }
        deliver(id);
        ++delivered;
        confirmDelivery(id, who(0, 1, 2, 3));
    }

    function doReturn(uint256 amount, uint8 which) public {
        uint32 asset = which % 3;
        T.Token memory t = firstTokens()[asset];
        uint256 have = WrappedToken(minter.tokenOf(asset)).balanceOf(bob);
        amount = bound(amount, t.minAmount, t.dailyLimit);
        if (amount > have) return;
        vm.prank(bob);
        minter.returnTokens(asset, amount, alice);
    }

    function doConfirm() public {
        if (confirmed == minter.returnCount()) return;
        confirmReturn(++confirmed, who(0, 1, 2, 3));
    }

    function doPay(uint256 pick) public {
        if (confirmed == 0) return;
        vm.prank(vals[0].signer);
        hub.payOut(address(minter), 1 + pick % confirmed); // may repeat: must then fail
        ++paidOut;
    }

    function doTime(uint256 t) public {
        vm.warp(block.timestamp + bound(t, 1 minutes, 30 hours));
    }

    function doLimit(uint256 value, bool useCap) public {
        value = bound(value, 1_000 * ONE, 30_000 * ONE);
        vm.warp(block.timestamp + 3 hours); // a validator may only propose so often
        uint256 n = vote(useCap ? T.SET_CAP : T.SET_DAILY_LIMIT, address(0), value, who(0, 1, 2, 3));
        if (value % 2 == 0 || value > (useCap ? custody.capOf(0) : custody.dailyLimitOf(0))) {
            carry(n); // a raise has to
            confirmAction(n, messenger, who(0, 1, 2, 3));
        }
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    /// Sometimes only one side hears of a pause, or one validator leaves a vote open.
    function doPause(uint8 how) public {
        if (how > 80) return; // not too often, or nothing else happens
        uint256 n = vote(T.PAUSE, address(0), 0, how % 4 == 0 ? who(3) : who(0, 1, 2, 3));
        if (how % 4 > 1) carry(n);
    }

    function doResume(bool fast) public {
        uint256 last = minter.lastPause() > votes.pauseNonce() ? minter.lastPause() : votes.pauseNonce();
        uint256 n = vote(T.UNPAUSE, address(0), last, who(0, 1, 2, 3));
        if (!fast) vm.warp(block.timestamp + 48 hours);
        if (hub.paused()) {
            vm.prank(vals[0].signer);
            hub.applyVote(n);
        }
        if (minter.paused()) carry(n);
    }

    /// The four large validators keep over 90%, so the others can't block anything here.
    function doStake(uint256 which, uint256 stake) public {
        STAKING.set(vals[which % 5].op, which % 5 == 4 ? bound(stake, 1, 500 * ONE) : bound(stake, 2_400 * ONE, 2_600 * ONE), 3);
        vm.warp(block.timestamp + 24 hours);
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 4; ++i) {
            T.Sig memory one = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, one);
        }
        T.ValidatorSet memory cur = activeSet();
        installSet(setOf(h), cur, stored(cur, d));
        for (uint256 i; i < 4 && sets.activeHash() != h; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, messenger);
        }
    }

    /// New code for one contract on either side, in the middle of whatever is going on.
    function doUpgrade(uint8 which) public {
        uint256[] memory w = who(0, 1, 2, 3);
        which %= 32;
        if (which == 0) upgradeRemote(address(minter), next("Minter", minter), w);
        else if (which == 1) upgradeRemote(address(vault), next("Vault", vault), w);
        else if (which == 2) upgradeLocal(address(hub), next("Hub", hub), w);
        else if (which == 3) upgradeLocal(address(custody), next("Custody", custody), w);
        else if (which == 4) upgradeLocal(address(votes), next("Votes", votes), w);
    }

    function next(string memory part, Upgradable now_) internal returns (address) {
        return release(part, now_.bridgeRelease() + 1);
    }

    /// Whatever happened, the validators can stop the bridge, start it again and move funds both ways.
    function recovers() internal {
        vm.stopPrank(); // a step that reverted may have left one
        vm.warp(block.timestamp + 25 hours);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3)));
        assertTrue(hub.paused() && minter.paused());
        this.doResume(true);
        assertFalse(hub.paused() || minter.paused());
        vm.warp(block.timestamp + 1); // a raise in the very second of the pause would count as older
        for (uint32 a; a < 2; ++a) {
            uint256 v = a == 0 ? T.SET_CAP : T.SET_DAILY_LIMIT;
            uint256 n = vote(uint8(v), address(0), (90_000 + uint256(a)) * ONE, who(0, 1, 2, 3));
            carry(n);
            confirmAction(n, messenger, who(0, 1, 2, 3));
            vm.prank(vals[0].signer);
            hub.applyVote(n);
            vm.warp(block.timestamp + 48 hours);
            vm.prank(messenger);
            minter.applySetting(N(n));
        }
        uint256 id = outSteem(alice, bob, 6 * ONE, book.messengerFee());
        signWithdrawal(id, who(0, 1, 2, 3));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2, 3));
        vm.prank(bob);
        uint256 number = minter.returnTokens(T.STEEM, 5 * ONE, alice);
        confirmReturn(number, who(0, 1, 2, 3));
        pay(number);
        backed();
    }

    function test_recovers() public {
        recovers();
    }

    function invariant_alwaysBacked() public view {
        backed();
        assertEq(minter.setHash(), sets.activeHash(), "the two sides hold different sets");
        assertEq(hub.minter(), address(minter));
        uint32[] memory all = custody.assets();
        for (uint256 k; k < all.length; ++k) {
            uint32 a = all[k];
            uint256 fees = book.validatorPool(a) + book.owed(treasury, a);
            for (uint256 i; i < vals.length; ++i) {
                fees += book.owed(vals[i].op, a);
            }
            for (uint256 i = 1; i <= custody.lastId(); ++i) {
                SvmBridgeHub.Withdrawal memory w = hub.withdrawal(i);
                if (w.delivered) continue;
                if (a == w.asset) fees += w.bridgeFee;
                if (a == T.STEEM) fees += w.fee;
            }
            assertEq(custody.fees(a), fees, "fees don't add up");
        }
    }

    function afterInvariant() public {
        recovers();
    }
}
