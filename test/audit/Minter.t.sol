// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// WBNB's old-style fallback: accepts any call and returns nothing.
contract WbnbLike {
    fallback() external payable {}
}

contract MinterAuditTest is BaseTest {
    address thief = makeAddr("thief");

    // ---------------------------------------------------------------- helpers

    function sigs(bytes32 structHash, uint256[] memory w) internal view returns (T.Sig[] memory) {
        return bundle(activeSet(), T.digest(minter.domainSeparator(), structHash), w);
    }

    function act(uint256 nonce, uint8 kind, address target, uint256 value) internal view returns (T.Sig[] memory) {
        return sigs(T.hashAction(nonce, kind, target, value), who(0, 1, 2));
    }

    /// The thief lists itself as relayer with copied keys, without touching the hub.
    function thiefJoins() internal {
        uint256 n = minter.highestNonce() + 1;
        T.Sig[] memory s = act(n, T.ADD_RELAYER, thief, 0);
        T.ValidatorSet memory set = activeSet();
        vm.prank(thief);
        minter.addRelayer(n, thief, set, s);
    }

    function pauseOnHub() internal returns (uint256 n) {
        n = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        assertTrue(hub.paused());
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function voteExternal(uint256 n, uint8 kind, address target, uint256 value, uint256 i) external {
        voteOne(n, kind, target, value, i);
    }

    function replacement(BridgeMinter prev) internal returns (BridgeMinter next) {
        T.ValidatorSet memory none;
        vm.chainId(REMOTE);
        next = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(prev), new T.Token[](0),
            [uint256(48 hours), 48 hours, 7 days]
        );
        vm.chainId(LOCAL);
    }

    function listUsdt() internal returns (uint32 id, MockToken usdt) {
        usdt = new MockToken("Tether USD", "USDT", 18);
        usdt.mint(alice, 1_000_000 * ONE);
        id = addToken(
            T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", 10_000 * ONE, 1_000 * ONE, ONE)
        );
    }

    // ------------------------------------------------------------- M-01 (High)

    /// One validator with weight 1 of 10000 creates 257 votes nobody signs. From then on every new vote has a nonce
    /// more than 256 above the highest one BNB has seen, so BNB refuses all of them: pause, unpause, migrate,
    /// relayers, limits. After 7 days no vote inside the window can pass either.
    function test_M01_oneValidatorDisablesPauseAndEveryAction() public {
        assertEq(sets.count(sets.activeHash(), _one(vals[4].signer)), 1, "attacker weight");
        uint256 seen = minter.highestNonce();
        uint256 used = gasleft();
        for (uint256 i; i < 257; ++i) {
            voteOne(hub.actionCount() + 1, T.SET_CAP, T.assetTarget(0), 25_000 * ONE + 1 + i, 4);
        }
        used -= gasleft();
        emit log_named_uint("gas for all 257 votes", used);

        // Everybody votes to pause. SteemVM pauses, BNB can't.
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3));
        assertTrue(hub.paused());
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(p);
        assertFalse(minter.paused());
        // Migration and relayer changes are blocked the same way.
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2, 3));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(m);

        // After a week the votes inside BNB's window have expired, so nothing can move highestNonce again.
        vm.warp(block.timestamp + 7 days + 1);
        for (uint256 n = seen + 1; n <= seen + 256; ++n) {
            SvmBridgeHub.Action memory a = hub.action(n);
            assertEq(a.passedAt, 0);
            if (n % 64 != 0) continue; // the call is the same for all of them
            T.Sig memory s = sign(vals[0].signer, hub.actionDigest(n));
            vm.expectRevert(SvmBridgeHub.Expired.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, a.kind, a.target, a.value, s);
        }
        p = vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(p);
        assertEq(minter.highestNonce(), seen);
    }

    function _one(address a) internal pure returns (address[] memory r) {
        r = new address[](1);
        r[0] = a;
    }

    /// The same without an attacker, only slower: relayer requests nobody approves (and votes about SteemVM only) use up nonces.
    function test_M01b_unapprovedRelayerRequestsUseUpTheWindow() public {
        uint256 seen = minter.highestNonce();
        // The Go client asks again whenever its request expires without approval.
        for (uint256 week; hub.actionCount() <= seen + 256; ++week) {
            for (uint256 i = 1; i < 5; ++i) {
                vm.prank(vals[i].signer);
                hub.registerRelayer(0, address(0));
            }
            vm.warp(block.timestamp + 7 days + 1);
        }
        uint256 p = pauseOnHub();
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(p);
    }

    // ------------------------------------------------------------------- M-02

    /// Copied keys with 7500 weight: the first transaction replaces the validator set on BNB by the thief's own
    /// key. The real validators can never pause again, so the limits only slow the thief down.
    function test_M02_setTakeoverLocksValidatorsOut() public {
        (uint32 id, MockToken usdt) = listUsdt();
        vm.startPrank(alice);
        usdt.approve(address(vault), type(uint256).max);
        for (uint256 i; i < 5; ++i) {
            minter.depositTokens(id, 1_000 * ONE, bob);
        }
        vm.stopPrank();
        vm.warp(block.timestamp + 25 hours);
        thiefJoins();
        (address me, uint256 key) = makeAddrAndKey("thief key");
        T.ValidatorSet memory set = activeSet();
        T.ValidatorSet memory mine;
        mine.nonce = set.nonce + 1;
        mine.signers = _one(me);
        mine.weights = new uint16[](1);
        mine.weights[0] = 10_000;
        T.Sig[] memory s = sigs(T.hashSetStruct(mine), who(0, 1, 2));
        vm.prank(thief);
        minter.updateValidatorSet(mine, set, s);

        // The owners react at once, all of them. SteemVM pauses; BNB doesn't know them any more.
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3));
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        this.carryExternal(p);

        // 48 hours later the limits are gone: the whole vault is emptied and wSTEEM minted without backing.
        uint256 n = minter.highestNonce();
        address[2] memory target = [T.assetTarget(id), T.assetTarget(0)];
        for (uint256 i; i < 2; ++i) {
            _mine(key, mine, ++n, T.SET_DAILY_LIMIT, target[i], 1e30);
        }
        _mine(key, mine, ++n, T.SET_CAP, target[1], 1e30);
        vm.warp(block.timestamp + 48 hours);
        for (uint256 i = n - 2; i <= n; ++i) {
            vm.prank(thief);
            minter.applySetting(i);
        }
        _deliver(key, mine, 1e18, id, 5_000 * ONE);
        _deliver(key, mine, 1e18 + 1, 0, 1e30);
        assertEq(usdt.balanceOf(thief), 5_000 * ONE, "five daily limits: everything the vault had");
        assertEq(vault.locked(address(usdt)), 0);
        assertEq(wSTEEM.balanceOf(thief), 1e30, "unbacked");
    }

    function _my(uint256 key, bytes32 structHash) internal view returns (T.Sig[] memory s) {
        s = new T.Sig[](1);
        (uint8 v, bytes32 r, bytes32 ss) = vm.sign(key, T.digest(minter.domainSeparator(), structHash));
        s[0] = T.Sig(0, v, r, ss);
    }

    function _mine(uint256 key, T.ValidatorSet memory set, uint256 n, uint8 kind, address target, uint256 v) internal {
        T.Sig[] memory s = _my(key, T.hashAction(n, kind, target, v));
        vm.prank(thief);
        minter.queueSetting(n, kind, target, v, set, s);
    }

    function _deliver(uint256 key, T.ValidatorSet memory set, uint256 id, uint32 asset, uint256 amount) internal {
        T.Sig[] memory s = _my(key, T.hashDeliver(id, asset, thief, amount));
        vm.prank(thief);
        minter.deliver(id, asset, thief, amount, set, s);
    }

    // ------------------------------------------------------------------- M-03

    /// BNB accepts a raise during a pause and lets its 48 hours run. When the pause ends the raise applies in the
    /// same block. SteemVM refuses the same raise.
    function test_M03_raiseQueuedDuringPauseAppliesAtUnpause() public {
        uint256 p = pauseOnHub();
        carry(p);
        vm.warp(block.timestamp + 1);
        uint256 a = vote(T.SET_DAILY_LIMIT, T.assetTarget(0), 1_000_000 * ONE, who(0, 1, 2));
        uint256 b = vote(T.SET_CAP, T.assetTarget(0), 1_000_000 * ONE, who(0, 1, 2));
        carry(a); // accepted although paused
        carry(b);
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(a);
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        carry(u);
        vm.startPrank(relayer);
        minter.applySetting(a); // no time between the end of the pause and the higher limit
        minter.applySetting(b);
        vm.stopPrank();
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = sigs(T.hashDeliver(1e18, 0, thief, 1_000_000 * ONE), who(0, 1, 2));
        vm.prank(relayer);
        minter.deliver(1e18, 0, thief, 1_000_000 * ONE, set, s);
        assertEq(wSTEEM.balanceOf(thief), 1_000_000 * ONE, "200 daily limits, unbacked, in the block of the unpause");
    }

    // ------------------------------------------------------------------- M-04

    /// MAX_NONCE_JUMP limits one step, not many. With the 6700 weight that pausing needs, a pause can
    /// be put thousands of nonces ahead of the hub, so no vote made on the hub can lift it.
    function test_M04_chainedJumpsMakeAPauseUnliftable() public {
        T.ValidatorSet memory set = activeSet();
        for (uint256 i; i < 40; ++i) {
            uint256 n = minter.highestNonce() + 256;
            T.Sig[] memory s = act(n, T.PAUSE, address(0), 0);
            vm.prank(relayer);
            minter.pause(n, set, s);
        }
        assertGt(minter.highestNonce(), 10_000);
        pauseOnHub();
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        assertLt(u, 10);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(u); // 9999 of 10000 want it
        // The way out is a migration, which takes 7 days.
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2, 3));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        vm.prank(relayer);
        minter.applySetting(m);
        assertFalse(next.paused());
    }

    // ------------------------------------------------------------------- M-05

    /// Deliveries of zero use up ids without touching the daily limit. Every waiting transfer (and any future id)
    /// is lost for good: no refund on SteemVM, and a replacement minter still sees the id as delivered.
    function test_M05_zeroDeliveriesDestroyWaitingTransfers() public {
        uint256[4] memory ids;
        for (uint256 i; i < 4; ++i) {
            ids[i] = outSteem(alice, bob, 5_000 * ONE, 0);
        }
        T.ValidatorSet memory set = activeSet();
        for (uint256 id = 1; id <= 20; ++id) { // 4 real ones and 16 that don't exist yet
            T.Sig[] memory s = sigs(T.hashDeliver(id, 0, thief, 0), who(0, 1, 2));
            vm.prank(relayer);
            minter.deliver(id, 0, thief, 0, set, s);
        }
        assertEq(minter.netMinted(0), 0, "the daily limit saw nothing");
        for (uint256 i; i < 4; ++i) {
            signWithdrawal(ids[i], who(0, 1, 2));
            vm.expectRevert(BridgeMinter.AlreadyDelivered.selector);
            this.deliverExternal(ids[i]);
        }
        assertEq(custody.locked(0), 20_000 * ONE, "four daily limits stuck");
        BridgeMinter next = replacement(minter);
        assertTrue(next.delivered(ids[0]) && next.delivered(20));
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    // ------------------------------------------------------------------- M-06

    /// migrate() only checks that the target has code. A target that accepts any call (WBNB, many wallets) passes
    /// adopt() too, and every token and the vault then belong to a contract that can do nothing with them.
    function test_M06_migrationToAPermissiveContractBricksEverything() public {
        (uint32 id, MockToken usdt) = listUsdt();
        vm.startPrank(alice);
        usdt.approve(address(vault), type(uint256).max);
        minter.depositTokens(id, 1_000 * ONE, bob);
        vm.stopPrank();
        WbnbLike wrong = new WbnbLike();
        uint256 n = vote(T.MIGRATE, address(wrong), 0, who(0, 1, 2));
        carry(n);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2))); // a pause doesn't stop it
        vm.warp(block.timestamp + 7 days);
        vm.prank(relayer);
        minter.applySetting(n);
        assertEq(wSTEEM.minter(), address(wrong));
        assertEq(vault.controller(), address(wrong));
        assertEq(usdt.balanceOf(address(vault)), 1_000 * ONE, "locked for good");
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.Migrated.selector);
        this.carryExternal(m);
    }

    // -------------------------------------------------------------- Low / Info

    /// A pause needs a listed relayer. With none left, 7499 of 10000 can't pause: adding a relayer needs 7500.
    function test_L01_noPauseWithoutARelayer() public {
        uint256 n = minter.highestNonce() + 1;
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = act(n, T.REMOVE_RELAYER, relayer, 0);
        vm.prank(relayer);
        minter.removeRelayer(n, relayer, set, s);
        s = sigs(T.hashAction(n + 1, T.PAUSE, address(0), 0), who(0, 1, 3)); // 7499
        vm.prank(vals[0].op);
        vm.expectRevert(BridgeMinter.OnlyRelayer.selector);
        minter.pause(n + 1, set, s);
        s = sigs(T.hashAction(n + 2, T.ADD_RELAYER, vals[1].op, 0), who(0, 1, 3));
        vm.prank(vals[1].op);
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7499, 7500));
        minter.addRelayer(n + 2, vals[1].op, set, s);
    }

    /// The new contract starts unpaused with an empty daily window, and a raise still waiting is lost.
    function test_L02_migrationDropsPauseWindowAndRaises() public {
        BridgeMinter next = replacement(minter);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days - 1 hours);
        sendOut(0, bob, 5_000 * ONE); // the whole day's limit
        uint256 r = vote(T.SET_CAP, T.assetTarget(0), 90_000 * ONE, who(0, 1, 2));
        carry(r);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1 hours);
        vm.prank(relayer);
        minter.applySetting(m);
        assertTrue(minter.paused() && hub.paused());
        assertFalse(next.paused());
        assertEq(next.netMinted(0), 0);
        minter = next;
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = sigs(T.hashDeliver(99, 0, bob, 5_000 * ONE), who(0, 1, 2));
        vm.prank(relayer);
        next.deliver(99, 0, bob, 5_000 * ONE, set, s);
        assertEq(wSTEEM.balanceOf(bob), 10_000 * ONE, "two daily limits within an hour, while SteemVM is paused");
        (,, uint64 q,,) = next.queued(r);
        assertEq(q, 0);
    }

    /// A limit of 2^255 or more turns negative in the comparison: nothing can be delivered.
    function test_L03_hugeDailyLimitStopsDeliveries() public {
        uint256 n = vote(T.SET_DAILY_LIMIT, T.assetTarget(0), type(uint256).max, who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(relayer);
        minter.applySetting(n);
        uint256 id = outSteem(alice, bob, ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
    }

    /// A pause that passed on SteemVM but wasn't carried before it was lifted there stays usable by any relayer.
    function test_L04_uncarriedPauseCanBeUsedLater() public {
        uint256 p = pauseOnHub();
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3)); // 9999: at once
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        assertFalse(hub.paused());
        vm.expectRevert(BridgeMinter.NotPaused.selector); // so it can't outdate the pause
        this.carryExternal(u);
        vm.warp(block.timestamp + 365 days);
        carry(p);
        assertTrue(minter.paused() && !hub.paused());
    }

    /// Migration cost grows with every token ever listed; a token can't be taken off the list.
    function test_L05_migrationGas() public {
        uint256[3] memory g;
        for (uint256 round; round < 3; ++round) {
            uint256 snap = vm.snapshotState();
            uint32 first = 1000;
            uint256 extra = round * 20;
            for (uint32 i; i < extra; ++i) {
                T.Token memory t = T.Token(
                    LOCAL, address(uint160(0x100000 + i)), 18, "Some longer token name", "TOKEN", ONE, ONE, 1
                );
                uint256 k = minter.highestNonce() + 1;
                T.ValidatorSet memory set = activeSet();
                T.Sig[] memory s = act(k, T.ADD_TOKEN, T.assetTarget(first + i), uint256(T.tokenHash(t)));
                vm.chainId(REMOTE);
                vm.prank(relayer);
                minter.addToken(k, first + i, t, set, s);
                vm.chainId(LOCAL);
            }
            BridgeMinter next = replacement(minter);
            uint256 n = minter.highestNonce() + 1;
            T.ValidatorSet memory set2 = activeSet();
            T.Sig[] memory s2 = act(n, T.MIGRATE, address(next), 0);
            vm.prank(relayer);
            minter.migrate(n, address(next), set2, s2);
            vm.warp(block.timestamp + 7 days);
            _cool(minter, next, extra, first);
            vm.prank(relayer);
            uint256 before = gasleft();
            minter.applySetting(n);
            g[round] = before - gasleft();
            emit log_named_uint("tokens", 3 + extra);
            emit log_named_uint("  applySetting gas", g[round]);
            vm.revertToState(snap);
        }
        emit log_named_uint("gas per extra token", (g[2] - g[1]) / 20);
    }

    function _cool(BridgeMinter a, BridgeMinter b, uint256 extra, uint32 first) internal {
        for (uint32 i; i < extra; ++i) {
            vm.cool(a.tokenOf(first + i));
        }
        vm.cool(address(vault));
        vm.cool(address(b));
        vm.cool(address(a));
    }
}
