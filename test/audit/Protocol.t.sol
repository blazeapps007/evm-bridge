// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";
import {Apportion} from "../../src/lib/Apportion.sol";

/// Both chains together, seen by an attacker. Proofs of the second audit; those that were fixed since show the fix.
/// The five validators of BaseTest hold 2500, 2500, 2500, 2499 and 1 of 10000 staked.
contract ProtocolAudit is BaseTest {
    address constant A0 = address(0);

    function start_(address by) internal returns (bytes32) {
        vm.prank(by);
        hub.startSetUpdate();
        return sets.pendingHash();
    }

    function signSet(bytes32 h, uint256[] memory w) internal {
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < w.length; ++i) {
            T.Sig memory s = sign(vals[w[i]].signer, d);
            vm.prank(vals[w[i]].signer);
            hub.signSet(h, s);
        }
    }

    function queueSet(bytes32 h) public {
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory next = setOf(h);
        T.Sig[] memory s = stored(cur, hub.setDigest(h));
        vm.prank(messenger);
        minter.updateValidatorSet(next, cur, s);
    }

    function applyQueued() public {
        vm.prank(messenger);
        minter.applySet();
    }

    function confirmSet(bytes32 h, uint256[] memory w) internal {
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmSetUpdate(h, messenger);
        }
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function honest() internal pure returns (uint256[] memory) {
        return who(0, 1, 2, 3);
    }

    // ------------------------------------------------------------------ P-1

    /// An outsider stakes 34% of what is staked (about 1,700 US dollars when 5,000 are bonded), gets just over 25% of
    /// the weight, and takes the stake back. Nothing at all reaches 7500 any more, and without its own
    /// signature its weight could never be removed. Two thirds can now do that, after 28 days in public.
    function test_P1_twoThirdsCanRemoveAQuarterThatIsGone() public {
        sendOut(T.STEEM, bob, 1_000 * ONE);
        uint256 whale = addValidator("whale", 3_400 * ONE);
        registerKey(whale);
        vm.warp(block.timestamp + 24 hours);
        bytes32 h = start_(vals[0].signer);
        signSet(h, honest()); // the oracles do this by themselves: the weights match the stake
        queueSet(h);
        vm.warp(block.timestamp + 6 hours);
        applyQueued();
        confirmSet(h, honest());
        assertEq(minter.setHash(), h);
        assertEq(sets.weightIn(h, vals[whale].signer), 2537);

        // The stake is withdrawn; the bridge has no slashing. From here the whale simply does nothing.
        STAKING.set(vals[whale].op, 0, 1);
        uint256 id = outSteem(alice, bob, 100 * ONE, 0);
        vm.prank(bob);
        uint256 back = minter.returnTokens(T.STEEM, 400 * ONE, bob);
        signWithdrawal(id, all5());
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7463, 7500));
        this.deliverExternal(id);
        confirmReturn(back, all5());
        vm.expectRevert(SvmBridgeHub.Unknown.selector); // burned on BNB, never final here
        pay(back);
        // New code can't be voted in either, on any chain.
        address code = release("Minter", 3);
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), all5());
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7463, 7500));
        this.carryExternal(n);
        n = vote(T.UPGRADE_LOCAL, address(hub), uint160(release("Hub", 3)), all5());
        vm.warp(block.timestamp + 48 hours);
        vm.expectRevert(SvmBridgeVotes.NotPassed.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        // They can still pause (6700), but then not resume.
        carry(vote(T.PAUSE, A0, 0, all5()));
        n = vote(T.UNPAUSE, A0, 0, all5());
        vm.warp(block.timestamp + 49 hours);
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7463, 7500));
        this.carryExternal(n);
        assertTrue(hub.paused() && minter.paused());

        // The way out works while paused too.
        bytes32 next = start_(vals[0].signer);
        assertEq(sets.weightIn(next, vals[whale].signer), 0, "the hub knows it has left");
        signSet(next, all5());
        this.queueSet(next);
        vm.expectRevert(SvmBridgeHub.NotPassed.selector); // it can't be in effect on BNB yet
        this.confirmExternal(next);
        vm.warp(block.timestamp + 28 days - 1);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        this.applyQueued();
        vm.warp(block.timestamp + 1);
        applyQueued();
        assertEq(minter.setHash(), next);
        confirmSet(next, who(0, 1, 2));
        assertEq(sets.activeHash(), next);
        n = vote(T.UNPAUSE, A0, 0, all5());
        carry(n);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertTrue(!hub.paused() && !minter.paused());
        deliver(id); // the signatures from before count again
        confirmReturn(back, who(0)); // anyone who confirmed before can have it counted again
        pay(back);
        backed();
    }

    function confirmExternal(bytes32 h) external {
        confirmSet(h, honest());
    }

    function all5() internal pure returns (uint256[] memory w) {
        w = new uint256[](5);
        for (uint256 i; i < 5; ++i) {
            w[i] = i;
        }
    }

    // ------------------------------------------------------------------ P-2

    function direct(uint256 nonce, uint256[] memory keys, T.ValidatorSet memory set)
        internal
        view
        returns (T.Sig[] memory out)
    {
        bytes32 d = T.digest(minter.domainSeparator(), T.hashAction(nonce, T.PAUSE, A0, 0));
        out = new T.Sig[](keys.length);
        uint256 n;
        for (uint256 i; i < set.signers.length; ++i) {
            for (uint256 k; k < keys.length; ++k) {
                if (vm.addr(keys[k]) != set.signers[i]) continue;
                (uint8 v, bytes32 r, bytes32 s) = vm.sign(keys[k], d);
                out[n++] = T.Sig(uint16(i), v, r, s);
            }
        }
    }

    /// Copied keys with 7499 (6700 is enough) can't mint anything. But their owners couldn't replace them either: a pause
    /// deleted the waiting set, as often as the thief liked. It still deletes an upgrade, until the new keys count.
    function test_P2_stolen67PercentCantStopKeyReplacement() public {
        sendOut(T.STEEM, bob, 1_000 * ONE);
        uint256[] memory stolen = new uint256[](3);
        (stolen[0], stolen[1], stolen[2]) = (vals[0].key, vals[1].key, vals[3].key); // 2500 + 2500 + 2499
        address thiefSends = vals[3].signer;
        T.ValidatorSet memory old = activeSet();
        address oldKey = vals[3].signer;

        // All the owners register new keys, and every old key signs the new set.
        address[5] memory was;
        for (uint256 i; i < 5; ++i) {
            was[i] = vals[i].signer;
            (vals[i].signer, vals[i].key) = makeAddrAndKey(string.concat("fresh", vm.toString(i)));
            keyFor[vals[i].signer] = vals[i].key;
            registerKey(i);
        }
        vm.warp(block.timestamp + 24 hours);
        bytes32 h = start_(was[0]);
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 5; ++i) {
            T.Sig memory s = sign(was[i], d);
            vm.prank(was[i]);
            hub.signSet(h, s);
        }
        address code = release("Minter", 3);
        uint256 number = 1_000_000;
        this.queueSet(h); // all 10000 signed it
        for (uint256 round; round < 5; ++round) {
            vm.warp(block.timestamp + 1 hours);
            uint256 nonce = at(++number);
            T.Sig[] memory p = direct(nonce, stolen, old);
            vm.prank(thiefSends);
            minter.pause(nonce, old, p);
        }
        assertEq(minter.setHash(), T.setHash(old));
        assertTrue(minter.paused());

        // An upgrade doesn't survive that, whoever signed it.
        vm.warp(block.timestamp + 1); // proposed after the last pause
        uint256 up = at(2_000_000);
        bytes32 ad =
            T.digest(minter.domainSeparator(), T.hashAction(up, T.UPGRADE_REMOTE, address(minter), uint160(code)));
        T.Sig[] memory us = new T.Sig[](5);
        for (uint256 i; i < 5; ++i) {
            us[i] = sign(old.signers[i], ad);
            us[i].index = uint16(i);
        }
        vm.prank(messenger);
        minter.queueUpgrade(up, address(minter), code, old, us);
        vm.warp(block.timestamp + 48 hours - 1);
        uint256 last = at(++number + 2_000_000);
        T.Sig[] memory q = direct(last, stolen, old);
        vm.prank(oldKey);
        minter.pause(last, old, q);
        vm.warp(block.timestamp + 1);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
        // But the set was never stopped.
        applyQueued();
        assertEq(minter.setHash(), h);
        last = at(++number + 3_000_000);
        q = direct(last, stolen, old);
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        vm.prank(oldKey);
        minter.pause(last, old, q); // the stolen keys count for nothing now
    }

    // ------------------------------------------------------------------ P-3

    /// As `checkWeights` in the oracle: same members, and no weight off by more than 50.
    function oracleSigns(bytes32 h) internal view returns (bool) {
        (address[] memory ops, uint256[] memory stakes) = sets.stakesNow();
        address[] memory signers = new address[](ops.length);
        for (uint256 i; i < ops.length; ++i) {
            signers[i] = sets.keyOf(ops[i]);
        }
        uint16[] memory w = Apportion.weights(signers, stakes);
        T.ValidatorSet memory s = setOf(h);
        if (s.signers.length != signers.length) return false;
        for (uint256 i; i < signers.length; ++i) {
            uint256 a = w[i];
            uint256 b = s.weights[i];
            if (signers[i] != s.signers[i] || (a > b ? a - b : b - a) > 50) return false;
        }
        return true;
    }

    /// The validator with 1 of 10000 is a messenger. In one block it stakes 0.6% more, starts the set update, and takes
    /// the stake back. The set matches the stake of no block, so no oracle signs it. Nobody could start another for 24
    /// hours, and it did that every day. Now anybody else can after an hour, and it can't be first again for two days.
    function test_P3_unsignedSetIsReplacedAfterAnHour() public {
        joinMessenger(4);
        STAKING.set(vals[3].op, 0, 1); // a validator with 25% left: this update is really needed
        vm.warp(sets.lastChange() + 24 hours); // the first possible second; honest oracles wait 5 more
        STAKING.set(vals[4].op, 61 * ONE, 3);
        bytes32 h = start_(vals[4].op);
        STAKING.set(vals[4].op, 1 * ONE, 3);
        assertFalse(oracleSigns(h), "before, and at the end of the block, the stake was different");
        uint256 t = vm.getBlockTimestamp();
        vm.warp(t + 1 hours - 1);
        vm.expectRevert(SvmBridgeSets.TooEarly.selector);
        this.startExternal(vals[1].signer);
        vm.warp(t + 1 hours);
        vm.expectRevert(SvmBridgeSets.TooEarly.selector); // not the one who made this one
        this.startExternal(vals[4].op);
        h = start_(vals[1].signer); // no messenger, and doesn't have to wait two days
        assertTrue(oracleSigns(h));
        vm.warp(t + 3 hours);
        vm.expectRevert(SvmBridgeSets.TooEarly.selector); // barred
        this.startExternal(vals[4].op);
        signSet(h, who(0, 1, 2));
        vm.expectRevert(SvmBridgeSets.TooEarly.selector); // the validators signed this one, so it stays
        this.startExternal(vals[2].signer);
        queueSet(h);
        vm.warp(vm.getBlockTimestamp() + 6 hours);
        applyQueued();
        confirmSet(h, who(0, 1, 2));
        assertEq(sets.weightIn(sets.activeHash(), vals[3].signer), 0);
        // The validators have no vote to take a messenger off the list.
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.REMOVE_MESSENGER, vals[4].op, 0);
        vm.expectRevert(SvmBridgeHub.BadAction.selector);
        vm.prank(vals[0].signer);
        hub.dropMessenger(vals[4].op);
    }

    function startExternal(address by) external returns (bytes32) {
        return start_(by);
    }

    /// A bridge key that was replaced could still start set updates, if its operator was a messenger.
    function test_P3_replacedKeyCantStartSetUpdates() public {
        address old = vals[0].signer;
        (vals[0].signer, vals[0].key) = makeAddrAndKey("fresh");
        keyFor[vals[0].signer] = vals[0].key;
        registerKey(0);
        vm.warp(block.timestamp + 24 hours);
        bytes32 h = start_(old);
        T.Sig memory mine = sign(old, hub.setDigest(h));
        vm.prank(old);
        hub.signSet(h, mine);
        signSet(h, who(1, 2));
        queueSet(h);
        vm.warp(block.timestamp + 6 hours);
        applyQueued();
        confirmSet(h, who(0, 1, 2));
        assertEq(sets.weightIn(sets.activeHash(), old), 0);
        STAKING.set(vals[4].op, 500 * ONE, 3);
        vm.warp(block.timestamp + 24 hours);
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        this.startExternal(old);
        start_(vals[0].signer);
    }

    // ------------------------------------------------------------------ P-4

    /// SteemVM counts from its own pause, BNB from when the pause arrived. An upgrade proposed in between passes and is
    /// dead on BNB. The same one couldn't be proposed again for 21 days; now it can a day after it passed.
    function test_P4_upgradeBetweenTheTwoPauses() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 10);
        address code = release("Minter", 3);
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2));
        vm.warp(block.timestamp + 20);
        carry(p); // half a minute later
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(n);
        uint256 made = votes.action(n).createdAt;
        vm.warp(made + 1 days - 1);
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector);
        vm.prank(vals[1].signer);
        votes.propose(T.UPGRADE_REMOTE, address(minter), uint160(code));
        vm.warp(made + 1 days);
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2)));
    }

    // ------------------------------------------------------------------ P-5

    /// BNB took the new set, SteemVM hasn't confirmed it yet. A pause passes on SteemVM with the old weights and is
    /// too light for BNB. The oracles that didn't sign it consider it done. (Go: TestAudit2_P5)
    function test_P5_pauseDuringAHandoverTooLightForBnb() public {
        uint256 i5 = addValidator("new", 2_000 * ONE);
        registerKey(i5);
        vm.warp(block.timestamp + 24 hours);
        bytes32 h = start_(vals[0].signer);
        signSet(h, honest());
        queueSet(h);
        vm.warp(block.timestamp + 6 hours);
        applyQueued();
        uint256 n = vote(T.PAUSE, A0, 0, who(0, 1, 3)); // 7499 of the old set, 6249 of the new one
        assertTrue(hub.paused());
        T.ValidatorSet memory next = setOf(h);
        T.Sig[] memory s = stored(next, hub.actionDigest(n));
        uint256 nonce = N(n);
        vm.expectPartialRevert(BridgeMinter.NotEnoughWeight.selector);
        vm.prank(messenger);
        minter.pause(nonce, next, s);
        signOne(n, 2); // if a fourth one signs after all, it works
        s = stored(next, hub.actionDigest(n));
        vm.prank(messenger);
        minter.pause(nonce, next, s);
        assertTrue(minter.paused());
    }

    // ------------------------------------------------------------------ P-6

    /// A set that was replaced before anybody carried it stays valid on BNB. If it goes first, the one with the new
    /// keys has to be made again.
    function test_P6_replacedSetTakesThePlaceOfTheNewKeys() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 500 * ONE, 3);
        bytes32 a = start_(vals[0].signer);
        signSet(a, who(0, 1, 2)); // old keys, not carried yet
        address stolen = vals[1].signer;
        (address fresh, uint256 key) = makeAddrAndKey("fresh");
        Val memory was = vals[1];
        (vals[1].signer, vals[1].key) = (fresh, key);
        keyFor[fresh] = key;
        registerKey(1);
        vals[1].signer = was.signer; // still signs with the old one
        vals[1].key = was.key;
        vm.warp(block.timestamp + 24 hours);
        bytes32 b = start_(vals[0].signer);
        signSet(b, who(0, 1, 2));
        queueSet(a); // any messenger can choose this one
        vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
        this.queueSet(b);
        vm.warp(block.timestamp + 6 hours);
        applyQueued();
        confirmSet(a, who(0, 1, 2));
        assertEq(sets.weightIn(minter.setHash(), stolen) > 0, true);
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(vals[0].signer);
        hub.startSetUpdate(); // one more day with the stolen key
    }

    // ------------------------------------------------------------- measurements

    /// What a return costs on BNB, and what confirming and paying it costs each validator on SteemVM.
    function test_measure_returns() public {
        sendOut(T.STEEM, bob, 1_000 * ONE);
        vm.startPrank(bob);
        for (uint256 i; i < 11; ++i) {
            vm.cool(address(minter));
            vm.cool(address(wSTEEM));
            minter.returnTokens(T.STEEM, ONE, bob);
        }
        vm.stopPrank();
        emit log_named_uint("returnTokens, without 21k", vm.lastCallGas().gasTotalUsed);
        SvmBridgeHub.ReturnFact[] memory f = new SvmBridgeHub.ReturnFact[](10);
        for (uint256 i; i < 10; ++i) {
            f[i] = returnFact(i + 1)[0];
        }
        for (uint256 i; i < 3; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmReturns(f);
            emit log_named_uint("confirmReturns of 10", vm.lastCallGas().gasTotalUsed);
        }
        pay(1);
        emit log_named_uint("payOut", vm.lastCallGas().gasTotalUsed);
    }
}

/// What a set update costs with a full validator set. The staking precompile's list is answered by the test itself, so it
/// costs next to nothing here; on SteemVM its work comes on top.
abstract contract SetUpdateGas is BaseTest {
    uint256 constant TX_LIMIT = 1 << 24; // EIP-7825, in force on SteemVM; `maxTxGas` in the oracle

    function size() internal pure virtual returns (uint256);

    /// Three large ones, so that BaseTest can start; the rest are equal.
    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](size());
        for (uint256 i; i < s.length; ++i) {
            s[i] = i < 3 ? 2600 * ONE : 2200 * ONE / (s.length - 3);
        }
    }

    function intrinsic(bytes memory data) internal pure returns (uint256 gas) {
        gas = 21_000;
        for (uint256 i; i < data.length; ++i) {
            gas += data[i] == 0 ? 4 : 16;
        }
    }

    /// Gas of `startSetUpdate` without the staking precompile's own work.
    function startCost() internal returns (uint256) {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[3].op, 300 * ONE, 3);
        bytes memory q =
            abi.encodeCall(IStaking.validators, ("BOND_STATUS_BONDED", IStaking.PageRequest("", 0, 500, false, false)));
        (, bytes memory answer) = address(STAKING).staticcall(q);
        vm.mockCall(address(STAKING), q, answer);
        vm.cool(address(hub));
        vm.cool(address(sets));
        vm.prank(vals[0].signer);
        hub.startSetUpdate();
        return uint256(vm.lastCallGas().gasTotalUsed) + 21_000;
    }
}

contract SetUpdateGas100 is SetUpdateGas {
    function size() internal pure override returns (uint256) {
        return 100;
    }

    /// P-9: SteemVM refuses a transaction with more than 16,777,216 gas. With 100 members this needed more; now the set
    /// has at most 50.
    function test_P9_aFullSetFitsInOneTransaction() public {
        uint256 cost = startCost();
        emit log_named_uint("startSetUpdate, 100 validators, without the precompile", cost);
        assertLt(cost, TX_LIMIT * 2 / 3);
        assertEq(setOf(sets.pendingHash()).signers.length, 50);
    }

    function test_measure_setUpdateOnBnb() public {
        startCost();
        bytes32 h = sets.pendingHash();
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory next = setOf(h);
        uint256[] memory w = new uint256[](78);
        for (uint256 i; i < 78; ++i) {
            w[i] = i < 3 ? i : 100 - i;
        }
        T.Sig[] memory s = bundle(cur, hub.setDigest(h), w);
        vm.cool(address(minter));
        vm.prank(messenger);
        minter.updateValidatorSet(next, cur, s);
        emit log_named_uint(
            "updateValidatorSet on BNB",
            vm.lastCallGas().gasTotalUsed + intrinsic(abi.encodeCall(minter.updateValidatorSet, (next, cur, s)))
        );
    }
}

contract SetUpdateGas75 is SetUpdateGas {
    function size() internal pure override returns (uint256) {
        return 75;
    }

    function test_measure_start75() public {
        emit log_named_uint("startSetUpdate, 75 validators, without the precompile", startCost());
    }
}

contract SetUpdateGas50 is SetUpdateGas {
    function size() internal pure override returns (uint256) {
        return 50;
    }

    function test_measure_start50() public {
        emit log_named_uint("startSetUpdate, 50 validators, without the precompile", startCost());
    }
}

contract SetUpdateGas13 is SetUpdateGas {
    function size() internal pure override returns (uint256) {
        return 13;
    }

    function test_measure_start13() public {
        emit log_named_uint("startSetUpdate, 13 validators, without the precompile", startCost());
    }
}
