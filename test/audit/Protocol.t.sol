// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// @dev Accepts STEEM in a simulation (eth_estimateGas has gas price 0) and burns everything when it's real.
contract HostileRecipient {
    uint256 sink;

    receive() external payable {
        if (tx.gasprice == 0) {
            uint256 stop = gasleft() - 10_600_000;
            while (gasleft() > stop) sink = uint256(keccak256(abi.encode(sink)));
        } else {
            while (true) sink = uint256(keccak256(abi.encode(sink)));
        }
    }
}

/// @dev Cross-chain attack scenarios: hub, custody and minter together. val4 has weight 1 of 10000.
contract ProtocolAuditTest is BaseTest {
    address constant A0 = address(0);
    uint256 constant TINY = 4;
    address thief = makeAddr("thief");

    function apply_(uint256 nonce, uint256 i) internal {
        vm.prank(vals[i].signer);
        hub.applyVote(nonce);
    }

    /// @dev Stolen keys sign a delivery nobody requested; the relayer (or a thief that listed itself) sends it.
    function forge_(uint256 fakeId, uint256 amount, address from) internal {
        T.ValidatorSet memory set = activeSet();
        bytes32 d = T.digest(minter.domainSeparator(), T.hashDeliver(fakeId, T.STEEM, thief, amount));
        T.Sig[] memory s = bundle(set, d, who(0, 1, 2));
        vm.prank(from);
        minter.deliver(fakeId, T.STEEM, thief, amount, set, s);
    }

    function hubSpam(uint256 n) internal {
        for (uint256 i; i < n; ++i) {
            // A hub-only kind: BNB can never carry these, so they never raise its highestNonce.
            vote(T.SET_RELAY_REWARD, address(0), 1e30 + i, who(TINY));
        }
    }

    // ------------------------------------------------------------------ P-01

    /// One validator with weight 1 creates 257 junk votes. No action made afterwards fits BNB's nonce window.
    function test_P01_oneValidatorDisablesPauseOnBNB() public {
        assertEq(sets.weightIn(sets.activeHash(), vals[TINY].signer), 1);
        uint256 g = gasleft();
        hubSpam(257);
        emit log_named_uint("gas for 257 junk votes", g - gasleft());

        uint256 p = vote(T.PAUSE, address(0), 0, all());
        assertTrue(hub.paused());
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(p));
        vm.expectRevert(BridgeMinter.StaleNonce.selector); // 100% of the weight isn't enough
        vm.prank(relayer);
        minter.pause(p, set, s);
        assertFalse(minter.paused());

        // SteemVM says paused, BNB goes on minting, day after day.
        forge_(1_000_001, 5_000 * ONE, relayer);
        vm.warp(block.timestamp + 25 hours);
        forge_(1_000_002, 5_000 * ONE, relayer);
        assertEq(wSTEEM.totalSupply(), 10_000 * ONE);
        assertEq(custody.locked(T.STEEM), 0);

        // The same goes for replacing the contract, relayers and limits.
        BridgeMinter next = new BridgeMinter(
            T.ValidatorSet(0, new address[](0), new uint16[](0)), address(hub), address(custody), LOCAL,
            address(minter), new T.Token[](0), [uint256(48 hours), 48 hours, 7 days]
        );
        uint256 m = vote(T.MIGRATE, address(next), 0, all());
        s = stored(set, hub.actionDigest(m));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.migrate(m, address(next), set, s);

        // The only way out: 75% sign, outside the hub, an action with a number the hub uses for something else.
        uint256 mid = minter.highestNonce() + 256;
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(mid, T.PAUSE, address(0), 0)), who(0, 1, 2));
        vm.prank(relayer);
        minter.pause(mid, set, s);
        assertTrue(minter.paused());
    }

    /// Control: with one number of the window left, the same pause works.
    function test_P01b_control() public {
        hubSpam(255);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }

    // ------------------------------------------------------------------ P-02

    /// A vote names its own number, and any member can take that number first.
    function test_P02_oneValidatorStopsNewVotes() public {
        for (uint256 k; k < 50; ++k) {
            uint256 n = hub.actionCount() + 1; // what the honest oracle reads and signs
            T.Sig memory s = sign(
                vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.PAUSE, address(0), 0))
            );
            hubSpam_(k); // lands first, with a slightly higher gas price
            vm.prank(vals[0].signer);
            vm.expectRevert(SvmBridgeHub.BadAction.selector);
            hub.signAction(n, T.PAUSE, address(0), 0, s);
            vm.roll(block.number + 1);
        }
        assertFalse(hub.paused());
    }

    function hubSpam_(uint256 k) internal {
        vote(T.SET_RELAY_REWARD, address(0), 2e30 + k, who(TINY));
    }

    // ------------------------------------------------------------------ P-03

    /// A pause vote opened while already paused keeps its low number. After the unpause it's the only pause vote
    /// the hub allows, and BNB refuses it.
    function test_P03_strayPauseVoteBlocksNextPauseOnBNB() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 stray = vote(T.PAUSE, address(0), 0, who(TINY)); // or an operator's `bridge pause`, a bit late
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u, 0);
        carry(u);
        assertFalse(hub.paused() || minter.paused());

        // Emergency. A new pause vote is refused, so everyone joins the stray one, as the oracles do.
        uint256 n = hub.actionCount() + 1;
        T.Sig memory one =
            sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.PAUSE, address(0), 0)));
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        hub.signAction(n, T.PAUSE, address(0), 0, one);
        voteOpen(stray, who(0, 1, 2, 3));
        assertTrue(hub.paused());

        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(stray));
        vm.expectRevert(BridgeMinter.StaleNonce.selector); // with 100% of the weight
        vm.prank(relayer);
        minter.pause(stray, set, s);
        assertFalse(minter.paused());
        forge_(1_000_001, 5_000 * ONE, relayer); // BNB still mints for stolen keys
        assertGt(wSTEEM.totalSupply(), custody.locked(T.STEEM));

        // Only a second full round of votes reaches BNB. The oracles don't cast one: the hub is paused already.
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }

    /// Control: without the stray vote the second pause reaches BNB.
    function test_P03b_control() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u, 0);
        carry(u);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }

    // ------------------------------------------------------------------ P-04

    /// Pause, vote to unpause, pause again: the passed unpause vote can't be used and can't be replaced.
    function test_P04_secondPauseMakesThePauseFinal() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2)); // waits for its 48 hours
        vm.warp(block.timestamp + 1 hours);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        checkStuck(u);
    }

    /// The same if the first unpause vote had one signature: the CLI's `bridge unpause` joins it.
    function test_P04b_oneOldUnpauseVoteIsEnough() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(TINY));
        vm.warp(block.timestamp + 1 hours);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        voteOpen(u, who(0, 1, 2)); // passes now, after the second pause, and still counts as made before it
        checkStuck(u);
    }

    function checkStuck(uint256 u) internal {
        uint256 t0 = block.timestamp;
        for (uint256 d = 3; d < 1_000; d += 200) {
            vm.warp(t0 + d * 1 days);
            vm.expectRevert(SvmBridgeHub.Expired.selector);
            vm.prank(vals[0].signer);
            hub.applyVote(u);
            uint256 n = hub.actionCount() + 1;
            T.Sig memory s =
                sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.UNPAUSE, address(0), 0)));
            vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, T.UNPAUSE, address(0), 0, s);
        }
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory all_ = stored(set, hub.actionDigest(u));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.unpause(u, set, all_);
        vm.expectRevert(BridgeMinter.IsPaused.selector);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 10 * ONE, bob);
        assertTrue(hub.paused() && minter.paused());

        // Way out without a chain upgrade: 75% falsely report that BNB accepted the dead vote.
        confirmAction(u, relayer, who(0, 1, 2));
        uint256 again = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        apply_(again, 0);
        carry(again);
        assertFalse(hub.paused() || minter.paused());
    }

    // ------------------------------------------------------------------ P-05

    /// Anyone returns 1 STEEM to a contract that burns all gas it's given. Every oracle pays for it, again and again.
    function test_P05_hostileRecipientDrainsOracleKeys() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        HostileRecipient evil = new HostileRecipient();
        vm.prank(bob);
        minter.returnTokens(T.STEEM, ONE, address(evil));
        confirmReturn(1, who(0, 1, 2));

        vm.txGasPrice(0); // the oracle's eth_estimateGas
        uint256 snap = vm.snapshotState();
        uint256 g = gasleft();
        vm.prank(vals[0].signer);
        hub.payOut{gas: 25_000_000}(address(minter), 1);
        uint256 estimate = g - gasleft();
        vm.revertToState(snap);

        uint256 price = 1.25 gwei; // 1 gwei floor, times 5/4
        vm.txGasPrice(price);
        uint256 limit = estimate + estimate / 2 + 250_000; // hub.go sendOnce
        assertLe(limit, 1 << 24, "over SteemVM's gas cap per transaction (EIP-7825)");
        uint256 perTry;
        for (uint256 i; i < 5; ++i) {
            g = gasleft();
            vm.prank(vals[i].signer);
            (bool ok,) = address(hub).call{gas: limit}(abi.encodeCall(hub.payOut, (address(minter), 1)));
            perTry = g - gasleft();
            assertFalse(ok);
        }
        assertFalse(hub.returnState(address(minter), 1).paid);
        emit log_named_uint("estimated gas", estimate);
        emit log_named_uint("gas burned per try", perTry);
        emit log_named_decimal_uint("STEEM per try and validator", perTry * price, 18);
        emit log_named_uint("tries until 1 STEEM is gone", ONE / (perTry * price));
        assertLt(ONE / (perTry * price), 60);
    }

    // ------------------------------------------------------------------ P-06

    /// 7500 of stolen keys replace the validator set first. Then the owners' pause means nothing on BNB.
    function test_P06_stolenKeysReplaceTheSetAndCannotBePaused() public {
        T.ValidatorSet memory old = activeSet();
        bytes32 dom = minter.domainSeparator();
        (address me, uint256 key) = makeAddrAndKey("thief-key");
        // The thief lists itself, so it needs no help from a relayer.
        T.Sig[] memory s = bundle(old, T.digest(dom, T.hashAction(200, T.ADD_RELAYER, me, 0)), who(0, 1, 2));
        vm.prank(me);
        minter.addRelayer(200, me, old, s);
        T.ValidatorSet memory mine = T.ValidatorSet(old.nonce + 1, new address[](1), new uint16[](1));
        (mine.signers[0], mine.weights[0]) = (me, 10_000);
        s = bundle(old, T.digest(dom, T.hashSetStruct(mine)), who(0, 1, 2));
        vm.prank(me);
        minter.updateValidatorSet(mine, old, s);

        // Every honest key signs the pause. SteemVM stops, BNB can't.
        uint256 p = vote(T.PAUSE, address(0), 0, all());
        assertTrue(hub.paused());
        s = stored(old, hub.actionDigest(p));
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        vm.prank(relayer);
        minter.pause(p, old, s);

        // The limit is raised after 48 hours, then the supply is anything the thief wants.
        T.Sig[] memory one = new T.Sig[](1);
        for (uint256 k; k < 2; ++k) {
            uint8 kind = k == 0 ? T.SET_CAP : T.SET_DAILY_LIMIT;
            one[0] = one_(key, T.digest(dom, T.hashAction(201 + k, kind, A0, 1e27)));
            vm.prank(me);
            minter.queueSetting(201 + k, kind, A0, 1e27, mine, one);
        }
        vm.warp(block.timestamp + 48 hours);
        vm.startPrank(me);
        minter.applySetting(201);
        minter.applySetting(202);
        vm.stopPrank();
        one[0] = one_(key, T.digest(dom, T.hashDeliver(7_000_000, T.STEEM, me, 1e27)));
        vm.prank(me);
        minter.deliver(7_000_000, T.STEEM, me, 1e27, mine, one);
        assertEq(wSTEEM.balanceOf(me), 1e27); // a billion wSTEEM, nothing locked
        assertEq(custody.locked(T.STEEM), 0);
    }

    function one_(uint256 key, bytes32 d) internal pure returns (T.Sig memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, d);
        return T.Sig(0, v, r, s);
    }

    // ------------------------------------------------------------------ P-07

    /// A raise passed before the pause is carried during it. It outlives the pause and skips its 48 hours.
    function test_P07a_raiseSurvivesPauseOnBNB() public {
        uint256 raise = vote(T.SET_DAILY_LIMIT, A0, 20_000 * ONE, who(0, 1, 2));
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2))); // urgent, so relayers send it first
        vm.warp(block.timestamp + 1);
        carry(raise); // accepted while paused
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u, 0);
        carry(u);
        vm.prank(relayer);
        minter.applySetting(raise);
        assertEq(minter.assetInfo(T.STEEM).dailyLimit, 20_000 * ONE);
        assertEq(custody.dailyLimitOf(T.STEEM), 5_000 * ONE);
    }

    /// A pause cancelled the raise on BNB, but one validator still starts it on SteemVM. Transfers above BNB's
    /// limit are then accepted and locked, and BNB can never deliver them.
    function test_P07b_oneValidatorMakesLimitsDiffer() public {
        uint256 raise = vote(T.SET_DAILY_LIMIT, A0, 10_000 * ONE, who(0, 1, 2));
        carry(raise);
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u, 0);
        carry(u);
        vm.expectRevert(BridgeMinter.IsPaused.selector); // cancelled for good
        vm.prank(relayer);
        minter.applySetting(raise);

        apply_(raise, TINY); // weight 1
        vm.warp(block.timestamp + 48 hours);
        assertEq(custody.dailyLimitOf(T.STEEM), 10_000 * ONE);

        uint256 id = outSteem(alice, bob, 8_000 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        for (uint256 d; d < 60; ++d) {
            vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
            vm.prank(relayer);
            minter.deliver(id, T.STEEM, bob, 8_000 * ONE, set, s);
            vm.warp(block.timestamp + 1 days);
        }
        assertEq(custody.locked(T.STEEM), 8_000 * ONE);
    }

    // ------------------------------------------------------------------ P-08

    /// A listed validator with weight 1 leaves and joins in a loop. Oracles approve both without an operator, and
    /// it carries both itself, so it collects the reward each time.
    function test_P08_relayerCyclingDrainsRewards() public {
        vm.deal(address(this), 100 * ONE);
        hub.fundRewards{value: 100 * ONE}();
        joinRelayer(TINY);
        address op = vals[TINY].op;
        uint256 start = block.timestamp;
        uint256 rounds;
        while (hub.rewardPool() > 0) {
            vm.prank(vals[TINY].signer);
            hub.leaveRelayer();
            uint256 n = hub.actionCount();
            voteOpen(n, who(0, 1, 2)); // automatic
            T.ValidatorSet memory set = activeSet();
            T.Sig[] memory s = stored(set, hub.actionDigest(n));
            vm.prank(op);
            minter.removeRelayer(n, op, set, s);
            confirmAction(n, op, who(0, 1, 2));
            joinRelayer(TINY);
            ++rounds;
        }
        assertEq(infoOf(op).owed, 100 * ONE);
        vm.prank(op);
        hub.claimFees(op);
        assertEq(op.balance, 100 * ONE);
        assertEq(block.timestamp, start); // nothing in the contracts slows it down
        emit log_named_uint("rounds", rounds);
    }

    // ------------------------------------------------------------------ P-09

    /// The RPC list only grows, and any validator can add to it.
    function test_P09_oneValidatorBreaksTheRpcList() public {
        string memory pad = "https://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/";
        uint256 used;
        uint256 n = 1_500;
        coolRpcs();
        (bool before,) = address(rpcs).staticcall{gas: 25_000_000}(abi.encodeCall(rpcs.list, ()));
        assertTrue(before);
        for (uint256 i; i < n; ++i) {
            vm.prank(vals[TINY].signer);
            uint256 g = gasleft();
            hub.describeRpc("spam-spam-spam-spam-spam-spam-32", string.concat(pad, vm.toString(i)));
            used += g - gasleft();
        }
        emit log_named_uint("gas to add them", used);
        coolRpcs();
        (bool ok,) = address(rpcs).staticcall{gas: 25_000_000}(abi.encodeCall(rpcs.list, ()));
        assertFalse(ok, "list() still fits the node's 25M eth_call cap");
        coolRpcs();
        uint256 g0 = gasleft();
        assertEq(rpcs.list().length, n + 4); // it works with more gas, so gas is the reason
        emit log_named_uint("gas for list()", g0 - gasleft());
        // Voting a bad provider out walks the same list.
        coolRpcs();
        g0 = gasleft();
        rpcs.canSet(keccak256(abi.encode("one", "https://one.example")), false);
        emit log_named_uint("gas for canSet(remove)", g0 - gasleft());
    }

    function coolRpcs() internal {
        vm.cool(address(rpcs));
    }

    // ------------------------------------------------------------------ P-10

    /// Lowering a daily limit strands every larger transfer on its way, in both directions.
    function test_P10_lowerLimitStrandsTransfers() public {
        sendOut(T.STEEM, bob, 5_000 * ONE);
        vm.warp(block.timestamp + 25 hours);
        uint256 id = outSteem(alice, bob, 4_000 * ONE, ONE);
        signWithdrawal(id, who(0, 1, 2));
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 3_000 * ONE, bob); // burned
        confirmReturn(1, who(0, 1, 2));
        vm.warp(block.timestamp + 25 hours);
        uint256 n = vote(T.SET_DAILY_LIMIT, A0, 1_000 * ONE, who(0, 1, 2));
        apply_(n, 0);
        carry(n);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        for (uint256 d; d < 30; ++d) {
            vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
            vm.prank(relayer);
            minter.deliver(id, T.STEEM, bob, 4_000 * ONE, set, s);
            vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
            vm.prank(vals[0].signer);
            hub.payOut(address(minter), 1);
            vm.warp(block.timestamp + 1 days);
        }
    }

    // ------------------------------------------------------------------ P-11

    /// 1 STEEM a day keeps a transfer of the full daily limit waiting for as long as someone likes.
    function test_P11_dustStarvesALargeTransfer() public {
        uint256 first = outSteem(alice, thief, ONE, ONE);
        signWithdrawal(first, who(0, 1, 2));
        deliver(first);
        uint256 big = outSteem(alice, bob, 5_000 * ONE, ONE);
        signWithdrawal(big, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(big));
        for (uint256 d; d < 30; ++d) {
            for (uint256 h; h < 24; h += 6) {
                vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
                vm.prank(relayer);
                minter.deliver(big, T.STEEM, bob, 5_000 * ONE, set, s);
                vm.warp(block.timestamp + 6 hours);
            }
            uint256 id = outSteem(alice, thief, ONE, ONE);
            signWithdrawal(id, who(0, 1, 2));
            deliver(id);
        }
        assertFalse(minter.delivered(big));
    }

    // ------------------------------------------------------------------ P-12

    /// The cap can be filled in one block with transfers no relayer will take.
    function test_P12_zeroFeeTransfersFillTheCap() public {
        for (uint256 i; i < 5; ++i) {
            outSteem(alice, alice, 5_000 * ONE, 0);
        }
        vm.deal(bob, 100 * ONE);
        vm.expectRevert(SvmBridgeCustody.CapExceeded.selector);
        vm.prank(bob);
        hub.bridgeOut{value: 11 * ONE}(T.STEEM, bob, 10 * ONE, ONE);
    }

    // ------------------------------------------------------------------ P-13

    /// A replacement contract starts unpaused and with an empty daily window.
    function test_P13_migrationLiftsThePause() public {
        T.ValidatorSet memory none;
        vm.chainId(REMOTE);
        BridgeMinter next = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(minter), new T.Token[](0),
            [uint256(48 hours), 48 hours, 7 days]
        );
        vm.chainId(LOCAL);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        sendOut(T.STEEM, bob, 5_000 * ONE); // today's limit is used up
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
        vm.prank(relayer);
        minter.applySetting(m);
        confirmAction(m, relayer, who(0, 1, 2));
        minter = next;
        assertTrue(hub.paused());
        assertFalse(next.paused()); // nobody voted for that
        assertEq(next.netMinted(T.STEEM), 0);
        forge_(1_000_001, 5_000 * ONE, relayer); // a second daily limit on the same day, while paused
        assertEq(wSTEEM.totalSupply(), 10_000 * ONE);
    }

    // ------------------------------------------------------------------ P-14

    /// While paused, a stolen key can't be replaced: both halves of a set update are refused.
    function test_P14_noKeyRotationWhilePaused() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        (address k, uint256 pk) = makeAddrAndKey("val0-new-key");
        keyFor[k] = pk;
        vals[0].signer = k;
        registerKey(0);
        vm.warp(block.timestamp + 30 days);
        assertTrue(sets.updateNeeded());
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(vals[1].signer);
        hub.startSetUpdate();
    }

    /// The hub switches to a proposed set on its own members' word: the old set never signed it, BNB doesn't have it.
    function test_P15_newSetConfirmsItselfUnsigned() public {
        uint256 whale = addValidator("whale", 40_000 * ONE);
        registerKey(whale);
        vm.warp(block.timestamp + 25 hours);
        vm.prank(relayer);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        STAKING.set(vals[whale].op, 0, 1); // the stake was only there for that block
        vm.prank(vals[whale].signer);
        hub.confirmSetUpdate(h, relayer);
        assertEq(sets.activeHash(), h);
        assertTrue(minter.setHash() != h);
        (address[] memory signers,,) = hub.signaturesOf(hub.setDigest(h));
        assertEq(signers.length, 0);
    }

    // ------------------------------------------------------------------ P-16

    /// Gas of a set update with a full validator set, without what the staking stand-in itself uses.
    function test_P16_setUpdateGasWith100Validators() public {
        grow(30);
        assertLt(grow(60), 1 << 24);
        assertLt(grow(68), 1 << 24);
        assertGt(grow(78), 1 << 24); // SteemVM refuses such a transaction (EIP-7825)
        assertGt(grow(100), 1 << 24);
    }

    function grow(uint256 total) internal returns (uint256 limit) {
        for (uint256 i = vals.length; i < total; ++i) {
            addValidator(string.concat("dust", vm.toString(i)), ONE / 1_000); // each gets the minimum weight
        }
        vm.warp(block.timestamp + 60 hours);
        uint256 snap = vm.snapshotState();
        uint256 g = gasleft();
        STAKING.validators("BOND_STATUS_BONDED", IStaking.PageRequest("", 0, 500, false, false));
        uint256 mock = g - gasleft();
        vm.cool(address(sets));
        vm.prank(relayer);
        g = gasleft();
        hub.startSetUpdate();
        uint256 used = g - gasleft();
        emit log_named_uint("validators", total);
        emit log_named_uint("  startSetUpdate gas, without the mock", used - mock);
        limit = (used - mock) * 3 / 2 + 250_000; // hub.go sendOnce
        emit log_named_uint("  gas limit the oracle asks for", limit);
        vm.revertToState(snap);
    }

    // ------------------------------------------------------------------ P-17

    /// A stolen bridge key redirects its validator's relay fees and collects them.
    function test_P17_bridgeKeyTakesRelayFees() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 7 * ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        vm.startPrank(vals[0].signer);
        hub.registerRelayer(0, thief);
        hub.claimFees(vals[0].op);
        vm.stopPrank();
        assertEq(thief.balance, 7 * ONE);
    }

    // ------------------------------------------------------------------ P-18

    /// A vote that was overtaken by a newer one counts as open forever, so the same value can't be voted again.
    function test_P18_overtakenVoteBlocksItsValue() public {
        vote(T.SET_CAP, A0, 20_000 * ONE, who(0, 1, 2)); // passed, not applied yet
        uint256 newer = vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2));
        apply_(newer, 0);
        carry(newer);
        confirmAction(newer, relayer, who(0, 1, 2));
        vm.warp(block.timestamp + 365 days);
        uint256 n = hub.actionCount() + 1;
        T.Sig memory s =
            sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.SET_CAP, A0, 20_000 * ONE)));
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        hub.signAction(n, T.SET_CAP, A0, 20_000 * ONE, s);
    }
}
