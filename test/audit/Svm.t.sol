// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";
import {VmSafe} from "forge-std/Vm.sol";

/// A bridge key may be a contract. This one is created twice for the same operator.
contract KeyContract {
    function register(SvmBridgeSets s, address op, uint8 v, bytes32 r, bytes32 t) external {
        s.registerBridgeKey(op, v, r, t);
    }

    function start(SvmBridgeHub h) external {
        h.startSetUpdate();
    }
}

contract Attack {
    /// All in one transaction: change the key, compute the set, change the key back.
    function run(
        SvmBridgeHub hub,
        SvmBridgeSets sets,
        address op,
        KeyContract now_,
        KeyContract other,
        uint8[2] calldata v,
        bytes32[2] calldata r,
        bytes32[2] calldata s
    ) external {
        other.register(sets, op, v[0], r[0], s[0]);
        other.start(hub);
        now_.register(sets, op, v[1], r[1], s[1]);
    }
}

contract SvmAuditTest is BaseTest {
    uint256 constant PRECOMPILE_LIMIT = 20; // cosmos/evm v0.7.5, x/vm/types/call.go: MaxPrecompileCalls

    function regSig(uint256 i, address key, uint256 nonce) internal view returns (uint8 v, bytes32 r, bytes32 s) {
        bytes32 h = keccak256(abi.encode(T.REGISTER_TYPEHASH, vals[i].op, key, nonce));
        return vm.sign(vals[i].opKey, T.digest(sets.domainSeparator(), h));
    }

    // ------------------------------------------------------------------ SVM-1

    /// One listed messenger of the smallest weight makes every set update unusable, for as long as it likes.
    function test_SVM1_oneMessengerBlocksEverySetUpdate() public {
        joinMessenger(4); // weight 1 of 10000
        Attack a = new Attack();
        (KeyContract k1, KeyContract k2) = (new KeyContract(), new KeyContract());
        {
            (uint8 v, bytes32 r, bytes32 s) = regSig(4, address(k1), sets.keyNonce(vals[4].op));
            k1.register(sets, vals[4].op, v, r, s);
        }
        // A real reason for an update: a validator joined with a third of the stake.
        addValidator("newcomer", 5_000 * ONE);
        registerKey(5);
        bytes32 active = sets.activeHash();

        for (uint256 day; day < 5; ++day) {
            vm.warp(sets.lastChange() + 24 hours); // the first block in which anybody may start an update
            vm.roll(block.number + 14_400);
            uint8[2] memory v;
            bytes32[2] memory r;
            bytes32[2] memory s;
            uint256 n = sets.keyNonce(vals[4].op);
            (v[0], r[0], s[0]) = regSig(4, address(k2), n);
            (v[1], r[1], s[1]) = regSig(4, address(k1), n + 1);
            address before = sets.keyOf(vals[4].op);
            a.run(hub, sets, vals[4].op, k1, k2, v, r, s);

            // What oracles compare it with: the key at the end of the block before, of this block, and now.
            assertEq(sets.keyOf(vals[4].op), before);
            SvmBridgeSets.SetData memory p = sets.getSet(sets.pendingHash());
            bool found;
            for (uint256 i; i < p.signers.length; ++i) {
                assertTrue(p.signers[i] != before, "the set holds the key every oracle knows");
                if (p.signers[i] == address(k2)) found = true;
            }
            assertTrue(found, "the set holds a key that was gone when the block ended");

            // The honest messenger is refused until the next day, when the same happens again.
            vm.warp(block.timestamp + 24 hours - 1);
            vm.prank(messenger);
            vm.expectRevert(SvmBridgeHub.TooEarly.selector);
            hub.startSetUpdate();
        }
        assertEq(sets.activeHash(), active, "no update for five days");
        // And nobody can vote such a messenger out.
        address bad = vals[4].op;
        vm.startPrank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        votes.propose(T.REMOVE_MESSENGER, bad, 0);
        vm.expectRevert(SvmBridgeHub.BadAction.selector);
        hub.dropMessenger(bad);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------ SVM-2

    function stakingCalls() internal returns (uint256 n) {
        VmSafe.AccountAccess[] memory acc = vm.stopAndReturnStateDiff();
        for (uint256 i; i < acc.length; ++i) {
            if (acc[i].account == address(STAKING) && acc[i].kind == VmSafe.AccountAccessKind.StaticCall) ++n;
        }
    }

    function activateNow() internal {
        vm.warp(sets.lastChange() + 24 hours);
        vm.prank(messenger);
        hub.startSetUpdate();
        T.ValidatorSet memory next = setOf(sets.pendingHash());
        T.ValidatorSet memory old = activeSet();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory s = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, s);
        }
        installSet(next, old, stored(old, d));
        for (uint256 i; i < 3; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, messenger);
        }
        assertEq(sets.activeHash(), h);
    }

    /// Twenty members that leave (or are jailed) between two updates need 21 precompile calls. The chain allows 20 in one
    /// transaction (the Go test shows that on the real chain code), so no update can be computed any more.
    function test_SVM2_twentyDepartedMembersNeedTooManyPrecompileCalls() public {
        for (uint256 i; i < 20; ++i) {
            addValidator(string.concat("sybil", vm.toString(i)), ONE); // 1 STEEM each
        }
        activateNow();
        assertEq(activeSet().signers.length, 25);
        for (uint256 i = 5; i < 25; ++i) {
            STAKING.set(vals[i].op, 0, 1); // left
        }
        vm.startStateDiffRecording();
        sets.stakesNow();
        uint256 n = stakingCalls();
        assertEq(n, 21);
        assertGt(n, PRECOMPILE_LIMIT);

        // What the chain does with call number 21: it reverts, and so does every path to a new set.
        SvmBridgeSets.SetData memory a = sets.getSet(sets.activeHash());
        address last;
        for (uint256 i; i < a.operators.length; ++i) {
            if (STAKING.status(a.operators[i]) == 1) last = a.operators[i];
        }
        vm.mockCallRevert(
            address(STAKING), abi.encodeCall(IStaking.validator, (last)), "max calls to precompiles (20) reached"
        );
        vm.warp(block.timestamp + 48 hours);
        vm.prank(messenger);
        vm.expectRevert("max calls to precompiles (20) reached");
        hub.startSetUpdate();
        vm.expectRevert("max calls to precompiles (20) reached");
        sets.updateNeeded();
    }

    // ------------------------------------------------------------------ SVM-4

    /// The minimum in dollars is gone when the price can't be read, and the sender can make sure of that: 20 calls to any
    /// precompile first, then bridgeOut in the same transaction.
    function test_SVM4_senderSwitchesTheDollarMinimumOff() public {
        vm.etch(address(PRICES), type(MockPrices).runtimeCode);
        PRICES.set("STEEM/USD_External", 0.04e18, block.timestamp);
        vote(T.SET_MIN_USD, address(0), 5e18, who(0, 1, 2));
        uint256 v = votes.count();
        vm.prank(vals[0].signer);
        hub.applyVote(v);
        assertEq(tokens.minimumOf(T.STEEM), 125 * ONE);

        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeTokens.TooSmall.selector, 125 * ONE));
        hub.bridgeOut{value: ONE}(T.STEEM, bob, ONE, 0);

        // The 21st precompile call of a transaction reverts and leaves the gas.
        vm.mockCallRevert(
            address(PRICES),
            abi.encodeWithSignature("getPrice(string)", "STEEM/USD_External"),
            "max calls to precompiles (20) reached"
        );
        vm.prank(alice);
        uint256 id = hub.bridgeOut{value: ONE}(T.STEEM, bob, ONE, 0);
        assertEq(hub.withdrawal(id).amount, ONE); // $0.04 instead of $5
        // SHERPA: 100 instead of 31,250 (its transfer makes no precompile call either).
        assertEq(outToken(T.SHERPA, alice, bob, 100 * ONE, 0), id + 1);
    }

    // ------------------------------------------------------------------ SVM-5

    /// A repair proposed after SteemVM paused but before the pause reached BNB is refused there, yet blocks the same
    /// proposal on SteemVM until 21 days have passed.
    function test_SVM5_deadOnBnbButStillOpenHere() public {
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        vm.warp(block.timestamp + 60);
        address code = address(new BridgeMinter());
        uint256 u = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2));
        vm.warp(block.timestamp + 60);
        carry(p);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u);
        vm.warp(block.timestamp + 20 days);
        assertTrue(votes.isOpen(u));
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector);
        votes.propose(T.UPGRADE_REMOTE, address(minter), uint160(code));
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    // ------------------------------------------------------------------ SVM-6

    /// SteemVM took the unpause and nobody carried it for 14 days: BNB stays paused, and the vote for the same pause
    /// can't be opened again.
    function test_SVM6_unpauseThatNobodyCarriedCantBeRepeated() public {
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        carry(p);
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        vm.warp(block.timestamp + 14 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u);
        uint256 latest = minter.lastPause(); // what `bridge unpause` names
        vm.startPrank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.NotPaused.selector);
        votes.propose(T.UNPAUSE, address(0), latest);
        votes.propose(T.UNPAUSE, address(0), latest + 1); // a made-up number works
        vm.stopPrank();
        assertTrue(minter.paused());
        assertFalse(hub.paused());
    }

    // ------------------------------------------------------------------ SVM-9

    /// Gas of the signature that completes a pause, with 50 tokens, against one that doesn't.
    function test_SVM9_pauseGasWith50Tokens() public {
        for (uint256 i = 3; i < 50; ++i) {
            MockToken t = new MockToken("T", "T", 18);
            addToken(T.Token(LOCAL, address(t), 18, "T", "T", 1000 * ONE, 100 * ONE, ONE));
            vm.warp(block.timestamp + 1 days);
        }
        assertEq(tokens.listed().length, 50);
        vm.prank(vals[0].signer);
        uint256 n = votes.propose(T.PAUSE, address(0), 0);
        signOne(n, 0);
        T.Sig memory s1 = sign(vals[1].signer, hub.actionDigest(n));
        T.Sig memory s2 = sign(vals[2].signer, hub.actionDigest(n));
        cool();
        vm.prank(vals[1].signer);
        uint256 g = gasleft();
        hub.signAction(n, s1);
        uint256 plain = g - gasleft();
        // The deciding signature with the gas limit an oracle worked out just before: out of gas.
        uint256 snap = vm.snapshotState();
        cool();
        vm.prank(vals[2].signer);
        (bool ok,) = address(hub).call{gas: (plain + 21_000) * 3 / 2 + 250_000 - 21_000}(
            abi.encodeCall(SvmBridgeHub.signAction, (n, s2))
        );
        assertFalse(ok);
        vm.revertToState(snap);
        cool();
        vm.prank(vals[2].signer);
        g = gasleft();
        hub.signAction(n, s2);
        uint256 last = g - gasleft();
        assertTrue(hub.paused());
        emit log_named_uint("signature that doesn't complete it", plain);
        emit log_named_uint("signature that completes it", last);
        emit log_named_uint("gas limit the oracle sets (1.5 x (estimate + 21000) + 250000)", (plain + 21_000) * 3 / 2 + 250_000);
    }

    function cool() internal {
        vm.cool(address(hub));
        vm.cool(address(votes));
        vm.cool(address(sets));
        vm.cool(address(custody));
        vm.cool(address(tokens));
        vm.cool(address(book));
    }

    // ------------------------------------------------------------------ SVM-7

    /// The messenger fee has no upper bound. Half of the weight that reports can set it so high that nobody can send,
    /// while a pause would need 6700 and every other setting 7500. Here: 5000, with 2500 silent.
    function test_SVM7_halfTheReportersStopTransfersToBnb() public {
        vm.prank(vals[2].signer);
        book.reportFee(ONE);
        for (uint256 i; i < 2; ++i) {
            vm.prank(vals[i].signer);
            book.reportFee(T.MAX_AMOUNT);
        }
        assertEq(book.messengerFee(), T.MAX_AMOUNT);
        vm.prank(alice);
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeFees.FeeTooLow.selector, T.MAX_AMOUNT));
        hub.bridgeOut{value: 101 * ONE}(T.STEEM, bob, ONE, 100 * ONE);
    }

    // ------------------------------------------------------------------ SVM-8

    /// Any validator can put a raise into effect here before BNB has it.
    function test_SVM8_raiseHereBeforeBnbLocksATransfer() public {
        uint256 n = vote(T.SET_DAILY_LIMIT, address(0), 10_000 * ONE, who(0, 1, 2));
        vm.prank(vals[4].signer); // weight 1
        hub.applyVote(n);
        vm.warp(block.timestamp + 48 hours);
        uint256 id = outSteem(alice, bob, 8_000 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }
}

contract SvmGasTest is BaseTest {
    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](100);
        for (uint256 i; i < 100; ++i) {
            s[i] = (i < 3 ? 2600 : 22) * ONE + i;
        }
    }

    function test_gas100() public {
        uint256 g = gasleft();
        sets.stakesNow();
        emit log_named_uint("stakesNow (mock staking)", g - gasleft());
        for (uint256 i; i < 100; ++i) {
            STAKING.set(vals[i].op, (100 - i) * ONE, 3);
            (vals[i].signer, vals[i].key) = makeAddrAndKey(string.concat("new", vm.toString(i)));
            keyFor[vals[i].signer] = vals[i].key;
            registerKey(i);
        }
        vm.warp(block.timestamp + 1 days);
        vm.cool(address(hub));
        vm.cool(address(sets));
        vm.prank(messenger);
        g = gasleft();
        hub.startSetUpdate();
        emit log_named_uint("startSetUpdate, 100 members", g - gasleft());
    }

    /// The other functions whose work grows with the set, right after a change of the set, for 100 members.
    function test_gas100Others() public {
        // Everybody confirms the same ten transfers; the last one recounts all of them.
        uint256[] memory ids = new uint256[](10);
        for (uint256 i; i < 10; ++i) {
            ids[i] = outSteem(alice, bob, ONE, 0);
        }
        uint256 worst;
        for (uint256 k; k < 100; ++k) {
            T.Sig[] memory s = new T.Sig[](10);
            for (uint256 i; i < 10; ++i) {
                s[i] = sign(vals[k].signer, hub.withdrawalDigest(ids[i]));
            }
            if (k == 99) {
                // Pretend the tallies are from an older set: a new hash with the same members.
                bytes32 h = sets.activeHash();
                for (uint256 i; i < 10; ++i) {
                    bytes32 slot = keccak256(abi.encode(hub.withdrawalDigest(ids[i]), uint256(13)));
                    assertEq(vm.load(address(hub), slot), h);
                    vm.store(address(hub), slot, bytes32(uint256(1)));
                }
            }
            vm.cool(address(hub));
            vm.cool(address(sets));
            vm.prank(vals[k].signer);
            uint256 g = gasleft();
            hub.signWithdrawals(ids, s);
            g -= gasleft();
            if (g > worst) worst = g;
        }
        emit log_named_uint("signWithdrawals, 10 at once, 100 voters, recount", worst);
        for (uint256 k; k < 100; ++k) {
            vm.cool(address(book));
            vm.cool(address(sets));
            vm.prank(vals[k].signer);
            uint256 g = gasleft();
            book.reportFee(ONE + (100 - k));
            g -= gasleft();
            if (k == 99) emit log_named_uint("reportFee, 100 reports", g);
        }
        // A pool for 100 validators who were never credited before.
        vm.deal(address(custody), address(custody).balance + ONE);
        vm.store(address(custody), keccak256(abi.encode(uint256(0), uint256(9))), bytes32(ONE));
        vm.prank(address(hub));
        book.deliveredBy(messenger, 0, ONE, 0);
        vm.cool(address(book));
        vm.cool(address(sets));
        vm.prank(vals[50].signer);
        uint256 g2 = gasleft();
        hub.claimFees(vals[50].op, 0);
        emit log_named_uint("claimFees, split between 100", g2 - gasleft());
    }
}

/// Used by oracle/go/evmbridge/audit2chain on the real chain code: makes `n` price reads, then one more call.
contract Burner {
    function run(uint256 n, address target, bytes calldata data) external view returns (bool ok, bytes memory out) {
        for (uint256 i; i < n; ++i) {
            address(0x902).staticcall(abi.encodeWithSignature("getPrice(string)", "x"));
        }
        (ok, out) = target.staticcall(data);
    }
}
