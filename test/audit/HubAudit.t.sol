// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BaseTest} from "../Base.t.sol";
import {console} from "forge-std/console.sol";
import {BridgeTypes as T} from "../../src/lib/BridgeTypes.sol";
import {Apportion} from "../../src/lib/Apportion.sol";
import {IStaking} from "../../src/interfaces/IStaking.sol";
import {SvmBridgeHub} from "../../src/SvmBridgeHub.sol";
import {SvmBridgeCustody} from "../../src/SvmBridgeCustody.sol";
import {SvmBridgeSets} from "../../src/SvmBridgeSets.sol";
import {BridgeMinter} from "../../src/BridgeMinter.sol";

/// Accepts STEEM in one block and burns all gas in the next: gas estimation runs on block n, the transaction on n + 1.
contract GasBurner {
    uint256 public immutable parity;

    constructor(uint256 parity_) {
        parity = parity_;
    }

    receive() external payable {
        if (block.number % 2 == parity) {
            uint256 stop = gasleft() - 10_800_000; // makes the estimate large, then accepts
            while (gasleft() > stop) {}
            return;
        }
        while (true) {}
    }
}

/// Proofs for the review of the SteemVM side. Validator 4 has weight 1 of 10000.
contract HubAuditTest is BaseTest {
    address constant A0 = address(0);

    function apply_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function sigsOf(uint256 n) internal view returns (T.ValidatorSet memory set, T.Sig[] memory s) {
        set = activeSet();
        s = stored(set, hub.actionDigest(n));
    }

    /// One weight-1 validator makes 256 votes nobody wants, of a kind that is never carried to BNB.
    function flood(uint256 count) internal returns (uint256 gasEach) {
        gasEach = gasleft();
        for (uint256 i = 1; i <= count; ++i) {
            voteOne(hub.actionCount() + 1, T.SET_RELAY_REWARD, A0, i, 4); // a kind BNB never takes
        }
        gasEach = (gasEach - gasleft()) / count;
    }

    // ------------------------------------------------------------------ H-1

    function test_H1_oneValidatorDisablesPauseAndMigrationOnBNB() public {
        assertEq(activeSet().weights.length, 5);
        console.log("gas per junk vote (with test overhead)", flood(256));

        uint256 p = vote(T.PAUSE, A0, 0, all()); // every validator votes to pause
        assertTrue(hub.paused());
        (T.ValidatorSet memory set, T.Sig[] memory s) = sigsOf(p);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(p, set, s);

        // Stolen keys keep minting unbacked tokens, a full daily limit each day.
        for (uint256 day; day < 3; ++day) {
            uint256 id = 1_000_000 + day;
            bytes32 d = T.digest(minter.domainSeparator(), T.hashDeliver(id, 0, bob, 5_000 * ONE));
            T.Sig[] memory forged = bundle(set, d, who(0, 1, 2));
            vm.prank(relayer);
            minter.deliver(id, 0, bob, 5_000 * ONE, set, forged);
            vm.warp(block.timestamp + 26 hours);
        }
        assertEq(wSTEEM.balanceOf(bob), 15_000 * ONE);
        assertEq(custody.locked(T.STEEM), 0);

        // Replacing the contract is blocked in the same way.
        BridgeMinter next;
        T.ValidatorSet memory none;
        next = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(minter), new T.Token[](0), [uint256(1), 1, 1]
        );
        uint256 m = vote(T.MIGRATE, address(next), 0, all());
        (set, s) = sigsOf(m);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.migrate(m, address(next), set, s);

        // No action number that BNB still accepts can move BNB forward: they are all hub-only kinds, and expire.
        vm.warp(block.timestamp + 7 days);
        uint256 last = minter.highestNonce() + 256;
        assertLt(last, p);
        for (uint256 n = 2; n <= last; ++n) {
            SvmBridgeHub.Action memory a = hub.action(n);
            assertEq(a.kind, T.SET_RELAY_REWARD);
            T.Sig memory x = sign(vals[0].signer, hub.actionDigest(n));
            vm.expectRevert(SvmBridgeHub.Expired.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, a.kind, a.target, a.value, x);
        }
    }

    // ------------------------------------------------------------------ H-2

    function test_H2_repauseMakesUnpauseImpossible() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2)); // passed, waits 48 h
        vm.warp(block.timestamp + 24 hours);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2))); // something new was found: pause again
        vm.warp(block.timestamp + 365 days);

        vm.expectRevert(SvmBridgeHub.Expired.selector);
        apply_(u);
        // A new vote can't start either, however many want it.
        uint256 n = hub.actionCount() + 1;
        bytes32 d = T.digest(minter.domainSeparator(), T.hashAction(n, T.UNPAUSE, A0, 0));
        for (uint256 i; i < 5; ++i) {
            T.Sig memory x = sign(vals[i].signer, d);
            vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
            vm.prank(vals[i].signer);
            hub.signAction(n, T.UNPAUSE, A0, 0, x);
        }
        (T.ValidatorSet memory set, T.Sig[] memory s) = sigsOf(u);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.unpause(u, set, s);
        assertTrue(hub.paused() && minter.paused());

        // The only way out: 75% falsely report that the dead vote was carried to BNB.
        confirmAction(u, relayer, who(0, 1, 2));
        vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
    }

    /// The same, started by one weight-1 validator: later votes join its old unpause vote.
    function test_H2_oneValidatorPreparesIt() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(4));
        vm.warp(block.timestamp + 1 hours);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        voteOpen(u, who(0, 1, 2, 3)); // no other unpause vote can exist, so everyone joins this one
        vm.warp(block.timestamp + 365 days);
        vm.expectRevert(SvmBridgeHub.Expired.selector);
        apply_(u);
        uint256 n = hub.actionCount() + 1;
        T.Sig memory x = sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.UNPAUSE, A0, 0)));
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        hub.signAction(n, T.UNPAUSE, A0, 0, x);
    }

    // ------------------------------------------------------------------ H-3

    /// Anyone can make every validator burn its gas money with a return whose payout always fails.
    function test_H3_recipientBurnsValidatorsGas() public {
        sendOut(T.STEEM, alice, ONE);
        GasBurner b = new GasBurner(block.number % 2);
        vm.prank(alice);
        minter.returnTokens(T.STEEM, ONE, address(b)); // costs 1 STEEM and BNB gas
        confirmReturn(1, who(0, 1, 2));

        uint256 snap = vm.snapshotState();
        vm.prank(vals[1].signer);
        uint256 g = gasleft();
        hub.payOut{gas: 16_777_216}(address(minter), 1); // eth_estimateGas on block n: works
        g -= gasleft();
        vm.revertToState(snap);

        uint256 limit = g + g / 2 + 250_000; // hub.go sendOnce
        assertLt(limit, 16_777_216, "SteemVM allows no more gas in one transaction (EIP-7825)");
        uint256 spent;
        for (uint256 i; i < 8; ++i) { // runner.go: 8 tries in the first 64 minutes, then hourly
            vm.roll(block.number + (i == 0 ? 1 : 2));
            vm.prank(vals[1].signer);
            uint256 before = gasleft();
            (bool ok,) = address(hub).call{gas: limit}(abi.encodeCall(hub.payOut, (address(minter), 1)));
            spent += before - gasleft();
            assertFalse(ok);
        }
        assertFalse(hub.returnState(address(minter), 1).paid);
        console.log("estimate", g, "gas limit", limit);
        console.log("one validator, one return, first hour: gas", spent);
        uint256 cost = spent * 1.25 gwei;
        console.log("in STEEM x 1000", cost / 1e15);
        assertGt(cost * 7, ONE); // seven such returns empty a bridge key that holds 1 STEEM
    }

    // ------------------------------------------------------------------ M-1

    /// While paused, one validator opens another pause vote. After the unpause the next alarm joins it, and BNB refuses.
    function test_M1_oldPauseVoteIsUselessOnBNB() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 trap = vote(T.PAUSE, A0, 0, who(4));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
        vm.warp(block.timestamp + 6 days);

        // A new vote can't be opened while the trap is open.
        uint256 n = hub.actionCount() + 1;
        T.Sig memory x = sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.PAUSE, A0, 0)));
        vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        hub.signAction(n, T.PAUSE, A0, 0, x);

        voteOpen(trap, who(0, 1, 2, 3));
        assertTrue(hub.paused());
        (T.ValidatorSet memory set, T.Sig[] memory s) = sigsOf(trap);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(trap, set, s);
        assertFalse(minter.paused());
    }

    // ------------------------------------------------------------------ M-2

    /// One validator takes the next action number first, every block.
    function test_M2_votesCanBeKeptFromStarting() public {
        for (uint256 b; b < 20; ++b) {
            uint256 n = hub.actionCount() + 1; // what an honest oracle read and signed
            T.Sig memory x = sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashAction(n, T.PAUSE, A0, 0)));
            voteOne(n, T.SET_RELAY_REWARD, A0, b, 4);
            vm.expectRevert(SvmBridgeHub.BadAction.selector);
            vm.prank(vals[0].signer);
            hub.signAction(n, T.PAUSE, A0, 0, x);
            vm.roll(block.number + 1);
        }
        assertFalse(hub.paused());
    }

    // ------------------------------------------------------------------ M-3

    function test_M3_oneValidatorBreaksTheRpcList() public {
        uint256 used;
        uint256 n;
        bytes memory pad = new bytes(100);
        for (uint256 i; i < 100; ++i) {
            pad[i] = "a";
        }
        for (; n < 1_300; ++n) {
            string memory url = string.concat("https://", vm.toString(1_000_000 + n), string(pad));
            vm.prank(vals[4].signer);
            uint256 g = gasleft();
            hub.describeRpc("a-provider-name-of-32-bytes-xxxx", url);
            used += g - gasleft();
        }
        vm.cool(address(rpcs));
        uint256 start = gasleft();
        rpcs.list();
        console.log("entries", n, "gas list()", start - gasleft());
        vm.cool(address(rpcs));
        (bool ok,) = address(rpcs).staticcall{gas: 25_000_000}(abi.encodeCall(rpcs.list, ()));
        assertFalse(ok, "the default JSON-RPC gas cap is too small now");
        console.log("attacker's gas", used);
        console.log("in STEEM x 1000 at 1 gwei", used * 1 gwei / 1e15);
        vm.cool(address(rpcs));
        start = gasleft();
        rpcs.providersWithout(0);
        console.log("gas providersWithout()", start - gasleft());
    }

    // ------------------------------------------------------------------ M-4

    function test_M4_joinAndLeaveDrainsRewards() public {
        vm.prank(alice);
        hub.fundRewards{value: 20 * ONE}();
        Val memory v = vals[4];
        uint256 rounds;
        while (hub.rewardPool() != 0) {
            joinRelayer(4); // oracles approve by themselves; carried by itself
            vm.prank(v.signer);
            hub.leaveRelayer();
            uint256 n = hub.actionCount();
            voteOpen(n, who(0, 1, 2)); // also approved without an operator
            (T.ValidatorSet memory set, T.Sig[] memory s) = sigsOf(n);
            vm.prank(v.op);
            minter.removeRelayer(n, v.op, set, s);
            confirmAction(n, v.op, who(0, 1, 2));
            ++rounds;
        }
        uint256 before = v.op.balance;
        vm.prank(v.op);
        hub.claimFees(v.op);
        assertEq(v.op.balance - before, 20 * ONE);
        assertEq(rounds, 5);
    }

    // ------------------------------------------------------------------ M-5

    /// Copied keys stay valid during a pause, because keys can't be replaced until it ends, and can end it themselves.
    function test_M5_pauseKeepsStolenKeysAlive() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        // The operators register new keys at once.
        for (uint256 i; i < 3; ++i) {
            (vals[i].signer, vals[i].key) = makeAddrAndKey(string.concat("fresh", vm.toString(i)));
            keyFor[vals[i].signer] = vals[i].key;
            registerKey(i);
        }
        vm.warp(block.timestamp + 48 hours);
        assertTrue(sets.updateNeeded());
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(vals[3].signer);
        hub.startSetUpdate();
        // The new keys count for nothing.
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(1);
        // The thief, with the old three keys only, unpauses both chains.
        for (uint256 i; i < 3; ++i) {
            (vals[i].signer, vals[i].key) = makeAddrAndKey(string.concat("val", vm.toString(i), "-bridge"));
        }
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
    }

    // ------------------------------------------------------------------ M-6

    /// Oracles recompute a set from the state at the END of its block and want exactly the same weights
    /// (runner.go checkSet). A small delegation later in that block makes all of them refuse.
    function test_M6_smallDelegationBlocksSetUpdate() public {
        STAKING.set(vals[0].op, 3500 * ONE, 3);
        vm.warp(block.timestamp + 25 hours);
        vm.prank(relayer);
        hub.startSetUpdate();
        SvmBridgeSets.SetData memory d = sets.getSet(sets.pendingHash());
        STAKING.set(vals[1].op, 2502 * ONE, 3); // anyone: 0.02% of the stake, delegated and kept
        assertEq(d.height, block.number);
        (address[] memory ops, uint256[] memory stakes) = sets.stakesNow();
        address[] memory signers = new address[](ops.length);
        for (uint256 i; i < ops.length; ++i) {
            signers[i] = sets.keyOf(ops[i]);
        }
        uint16[] memory w = Apportion.weights(signers, stakes);
        bool same = true;
        for (uint256 i; i < w.length; ++i) {
            assertEq(signers[i], d.signers[i]);
            if (w[i] != d.weights[i]) same = false;
        }
        assertFalse(same, "every oracle refuses this set");
        // And the next try is only possible after the interval.
        vm.warp(block.timestamp + 23 hours);
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(relayer);
        hub.startSetUpdate();
    }

    // ------------------------------------------------------------------ M-7

    /// A raise that passed before a pause survives it: one validator applies it afterwards.
    function test_M7_raiseSurvivesPause() public {
        uint256 c = vote(T.SET_CAP, A0, 1e9 * ONE, who(0, 1, 2));
        uint256 l = vote(T.SET_DAILY_LIMIT, A0, 1e9 * ONE, who(0, 1, 2));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, all());
        apply_(u);
        carry(u);
        vm.warp(block.timestamp + 200 days);
        vm.startPrank(vals[4].signer);
        hub.applyVote(c);
        hub.applyVote(l);
        vm.stopPrank();
        carry(c);
        carry(l);
        vm.warp(block.timestamp + 48 hours);
        assertEq(custody.capOf(T.STEEM), 1e9 * ONE);
        assertEq(custody.dailyLimitOf(T.STEEM), 1e9 * ONE);
        vm.startPrank(relayer);
        minter.applySetting(c);
        minter.applySetting(l);
        vm.stopPrank();
        assertEq(minter.assetInfo(0).dailyLimit, 1e9 * ONE);
    }

    // -------------------------------------------------------------------- Low

    /// A vote that failed (7499) and expired is completed on BNB months later by one weight-1 validator.
    function test_L1_expiredVoteStillWorksOnBNB() public {
        uint256 n = vote(T.SET_CAP, A0, 1e9 * ONE, who(0, 1, 3)); // 7499
        assertEq(hub.action(n).passedAt, 0);
        vm.warp(block.timestamp + 120 days);
        joinRelayer(4);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = bundle(set, hub.actionDigest(n), who(0, 1, 3, 4)); // three of them are public on the hub
        vm.prank(vals[4].op);
        minter.queueSetting(n, T.SET_CAP, A0, 1e9 * ONE, set, s);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(vals[4].op);
        minter.applySetting(n);
        assertEq(minter.assetInfo(0).cap, 1e9 * ONE);
        assertEq(custody.capOf(0), 25_000 * ONE);
    }

    /// The only relayer leaves: BNB lets only a listed relayer carry the removal, and its client stops carrying.
    function test_L2_lastRelayerIsLockedOut() public {
        vm.prank(vals[0].signer);
        hub.leaveRelayer();
        voteOpen(hub.actionCount(), who(0, 1, 2));
        vm.warp(block.timestamp + 365 days);
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(vals[0].signer);
        hub.registerRelayer(0, address(0));
        vm.expectRevert(SvmBridgeHub.NotRelayer.selector);
        vm.prank(vals[0].signer);
        hub.leaveRelayer();
    }

    /// One stolen bridge key takes everything its relayer has earned.
    function test_L3_stolenBridgeKeyTakesFees() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 100 * ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        address thief = makeAddr("thief");
        vm.startPrank(vals[0].signer);
        hub.registerRelayer(0, thief);
        hub.claimFees(relayer);
        vm.stopPrank();
        assertEq(thief.balance, 100 * ONE);
    }

    /// A limit of 2^255 or more turns negative and stops every payout.
    function test_L4_hugeDailyLimitStopsPayouts() public {
        uint256 n = vote(T.SET_DAILY_LIMIT, A0, type(uint256).max, who(0, 1, 2));
        apply_(n);
        vm.warp(block.timestamp + 72 hours);
        sendOut(T.STEEM, alice, 10 * ONE);
        vm.warp(block.timestamp + 26 hours);
        vm.prank(alice);
        minter.returnTokens(T.STEEM, ONE, bob);
        confirmReturn(1, who(0, 1, 2));
        vm.expectRevert(SvmBridgeCustody.DailyLimitExceeded.selector);
        vm.prank(vals[0].signer);
        hub.payOut(address(minter), 1);
    }
}

/// Gas of a set update by number of validators. SteemVM allows 100 validators and 16,777,216 gas per transaction.
abstract contract ManyValidators is BaseTest {
    function count() internal pure virtual returns (uint256);

    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](count());
        (s[0], s[1], s[2]) = (26_000 * ONE, 26_000 * ONE, 26_000 * ONE);
        for (uint256 i = 3; i < s.length; ++i) {
            s[i] = (22_000 * ONE) / (s.length - 3) + i;
        }
    }

    function test_M8_setUpdateGas() public {
        STAKING.set(vals[0].op, 20_000 * ONE, 3);
        vm.warp(block.timestamp + 25 hours);
        vm.cool(address(sets));
        vm.cool(address(hub));
        vm.prank(relayer);
        uint256 g = gasleft();
        hub.startSetUpdate();
        g -= gasleft();
        vm.cool(address(STAKING));
        uint256 mock = gasleft();
        STAKING.validators("", IStaking.PageRequest("", 0, 500, false, false));
        mock -= gasleft();
        g -= mock; // the stand-in for the staking precompile is not counted at all
        console.log("validators", count(), "gas", g);
        console.log("limit the oracle asks for", g + g / 2 + 250_000);
        assertEq(g > 16_600_000, count() >= 100, "about the limit even without the precompile");
        assertEq(g + g / 2 + 250_000 > 16_777_216, count() >= 75, "oracle limit");
    }
}

contract Validators20 is ManyValidators {
    function count() internal pure override returns (uint256) {
        return 20;
    }
}

contract Validators50 is ManyValidators {
    function count() internal pure override returns (uint256) {
        return 50;
    }
}

contract Validators75 is ManyValidators {
    function count() internal pure override returns (uint256) {
        return 75;
    }
}

contract Validators100 is ManyValidators {
    function count() internal pure override returns (uint256) {
        return 100;
    }
}
