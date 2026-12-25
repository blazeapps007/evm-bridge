// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Audit of the BNB side, 24 December 2026. BNB01 to BNB09 are findings; where one was fixed since, the test shows the
/// fix. `ok` tests found no problem.
contract BnbSideTest is BaseTest {
    address constant A0 = address(0);

    /// @dev The compiler may read block.timestamp once per function, so tests that move time ask the cheatcode.
    function stamp(uint256 number) internal view returns (uint256) {
        return T.nonceAt(vm.getBlockTimestamp(), number);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function proposeExternal(uint8 kind, address target, uint256 value) external returns (uint256) {
        vm.prank(vals[0].signer);
        return votes.propose(kind, target, value);
    }

    /// @dev Signatures of any keys, over any set. No vote on SteemVM is needed for them.
    function raw(T.ValidatorSet memory set, bytes32 structHash, address[] memory keys)
        internal
        view
        returns (T.Sig[] memory out)
    {
        bytes32 d = T.digest(minter.domainSeparator(), structHash);
        out = new T.Sig[](keys.length);
        uint256 n;
        for (uint256 i; i < set.signers.length; ++i) {
            for (uint256 k; k < keys.length; ++k) {
                if (keys[k] != set.signers[i]) continue;
                out[n] = sign(keys[k], d);
                out[n++].index = uint16(i);
            }
        }
        assembly {
            mstore(out, n)
        }
    }

    function rotate(uint256 i) internal {
        (address k, uint256 pk) = makeAddrAndKey(string.concat("new-key-", vm.toString(i)));
        keyFor[k] = pk;
        vals[i].signer = k;
        registerKey(i);
    }

    /// @dev Keys of validators 0, 1 and 3 (7499 of 10000) are stolen. All five keep their own copies.
    function stolen() internal view returns (address[] memory s) {
        s = new address[](3);
        (s[0], s[1], s[2]) = (vals[0].signer, vals[1].signer, vals[3].signer);
    }

    function thiefPauses(address[] memory keys, uint256 nonce) internal {
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = raw(set, T.hashAction(nonce, T.PAUSE, A0, 0), keys);
        vm.prank(keys[0]);
        minter.pause(nonce, set, s);
    }

    // ------------------------------------------------------------------ BNB-01

    /// SPEC 3.1: "Set updates work while paused, so stolen bridge keys can be replaced." Keys with 6700 weight, which
    /// can't mint anything, stopped that for good: each pause deleted the waiting set. One that 90% signed now stays.
    function test_BNB01_stolenPauseKeysCantStopKeyRotation() public {
        address[] memory thief = stolen();
        T.ValidatorSet memory cur = activeSet();
        address[] memory everyone = cur.signers;
        rotate(0);
        rotate(1);
        rotate(3);
        vm.warp(vm.getBlockTimestamp() + 24 hours);
        vm.prank(messenger);
        hub.startSetUpdate();
        T.ValidatorSet memory next = setOf(sets.pendingHash());
        T.Sig[] memory s = raw(cur, T.hashSetStruct(next), everyone); // every validator signs
        bytes32 before = minter.setHash();
        // With only 75% of the signatures, a pause still deletes it.
        T.Sig[] memory few = new T.Sig[](4);
        uint256 n;
        for (uint256 i; i < 5; ++i) {
            if (cur.signers[i] != thief[0]) few[n++] = s[i];
        }
        vm.prank(messenger);
        minter.updateValidatorSet(next, cur, few);
        thiefPauses(thief, stamp(999)); // never voted on SteemVM, sent from a stolen key
        assertEq(minter.snapshot(1, 0, 1, new uint256[](0)).nextSet.readyAt, 0);
        vm.prank(messenger);
        minter.updateValidatorSet(next, cur, s);
        for (uint256 i; i < 6; ++i) {
            thiefPauses(thief, stamp(1000 + i));
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(messenger);
            minter.applySet();
            vm.warp(vm.getBlockTimestamp() + 1 hours);
        }
        assertEq(minter.setHash(), before);
        assertTrue(minter.paused());
        vm.prank(messenger);
        minter.applySet();
        assertEq(minter.setHash(), T.setHash(next));
    }

    /// The same pause deletes a repair of the contract itself, whatever weight signed it.
    function test_BNB01_stolenPauseKeysStopRepairsToo() public {
        address[] memory thief = stolen();
        T.ValidatorSet memory cur = activeSet();
        address code = release("Minter", 3);
        for (uint256 i = 1; i < 10; ++i) {
            thiefPauses(thief, stamp(1000 + i));
            vm.warp(vm.getBlockTimestamp() + 1);
            uint256 nonce = stamp(2000 + i);
            T.Sig[] memory s =
                raw(cur, T.hashAction(nonce, T.UPGRADE_REMOTE, address(minter), uint160(code)), cur.signers);
            vm.prank(messenger);
            minter.queueUpgrade(nonce, address(minter), code, cur, s);
            vm.warp(vm.getBlockTimestamp() + 48 hours - 1);
        }
        thiefPauses(thief, stamp(1010));
        vm.warp(vm.getBlockTimestamp() + 1);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
    }

    /// A pause signed with a nonce one hour ahead also stops an unpause that every validator signed.
    function test_BNB01_futurePauseStopsEvenAFullUnpause() public {
        T.ValidatorSet memory cur = activeSet();
        uint256 ahead = T.nonceAt(vm.getBlockTimestamp() + 1 hours, 1000);
        thiefPauses(stolen(), ahead);
        uint256 nonce = stamp(1001);
        T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.UNPAUSE, A0, ahead), cur.signers);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(messenger);
        minter.unpause(nonce, ahead, cur, s);
        vm.warp(vm.getBlockTimestamp() + 1 hours);
        vm.prank(messenger);
        minter.unpause(nonce, ahead, cur, s);
        assertFalse(minter.paused());
    }

    /// With 7500 the thief could also take the only place in the queue, and keep honest messengers off the list. The
    /// owners' set, signed by 90%, takes that place back.
    function test_BNB01_ownersSetTakesThePlaceInTheQueue() public {
        address me = makeAddr("thief");
        T.ValidatorSet memory cur = activeSet();
        address[] memory keys = new address[](3);
        (keys[0], keys[1], keys[2]) = (vals[0].signer, vals[1].signer, vals[2].signer);
        uint256 ahead = T.nonceAt(vm.getBlockTimestamp() + 1 hours, 1);
        T.Sig[] memory s = raw(cur, T.hashAction(ahead, T.ADD_MESSENGER, me, 0), keys);
        vm.prank(me);
        minter.addMessenger(ahead, me, cur, s);
        s = raw(cur, T.hashAction(ahead, T.REMOVE_MESSENGER, messenger, 0), keys);
        vm.prank(me);
        minter.removeMessenger(ahead, messenger, cur, s);
        thiefPauses(cur.signers, stamp(5)); // the validators pause
        T.ValidatorSet memory own = T.ValidatorSet(setNo(2), new address[](1), new uint16[](1));
        (own.signers[0], own.weights[0]) = (me, 10_000);
        s = raw(cur, T.hashSetStruct(own), keys);
        vm.prank(me);
        minter.updateValidatorSet(own, cur, s);
        // Everyone signs to put the messenger back: refused for an hour, and the thief can repeat it.
        uint256 nonce = stamp(6);
        s = raw(cur, T.hashAction(nonce, T.ADD_MESSENGER, messenger, 0), cur.signers);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(messenger);
        minter.addMessenger(nonce, messenger, cur, s);
        // Later it comes back, and brings the owners' set.
        vm.warp(vm.getBlockTimestamp() + 2 hours);
        nonce = stamp(7);
        s = raw(cur, T.hashAction(nonce, T.ADD_MESSENGER, messenger, 0), cur.signers);
        vm.prank(messenger);
        minter.addMessenger(nonce, messenger, cur, s);
        T.ValidatorSet memory good = T.ValidatorSet(setNo(2), cur.signers, cur.weights);
        s = raw(cur, T.hashSetStruct(good), cur.signers);
        vm.prank(messenger);
        minter.updateValidatorSet(good, cur, s);
        assertEq(minter.snapshot(1, 0, 1, new uint256[](0)).nextSet.hash, T.setHash(good));
        s = raw(cur, T.hashSetStruct(own), keys);
        vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
        vm.prank(me);
        minter.updateValidatorSet(own, cur, s);
    }

    // ------------------------------------------------------------------ BNB-02

    /// SteemVM is paused, and BNB ten minutes later. A repair proposed in between is refused by BNB for good. SteemVM
    /// counted it as open and refused the same proposal until it was 21 days old; now it takes one a day later.
    function test_BNB02_deadVoteIsReplacedAfterADay() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.warp(vm.getBlockTimestamp() + 5 minutes);
        address code = release("Minter", 3);
        uint256 u = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2));
        vm.warp(vm.getBlockTimestamp() + 5 minutes);
        carry(p);
        vm.warp(vm.getBlockTimestamp() + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u);
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector);
        this.proposeExternal(T.UPGRADE_REMOTE, address(minter), uint160(code));
        vm.warp(vm.getBlockTimestamp() + 1 days);
        this.proposeExternal(T.UPGRADE_REMOTE, address(minter), uint160(code));
    }

    /// A close that took effect on SteemVM but reached BNB too late couldn't be voted again: "no change".
    function test_BNB02_closeThatMissedBnbCanBeRepeated() public {
        uint256 n = vote(T.SET_TOKEN_OPEN, T.assetTarget(T.SHERPA), 0, who(0, 1, 2));
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        uint256 made = vm.getBlockTimestamp();
        vm.warp(made + 14 days);
        vm.expectRevert(SvmBridgeVotes.NoChange.selector); // BNB still takes the first one
        this.proposeExternal(T.SET_TOKEN_OPEN, T.assetTarget(T.SHERPA), 0);
        vm.warp(made + 14 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(n);
        assertTrue(minter.assetInfo(T.SHERPA).open);
        n = voteAndCarry(T.SET_TOKEN_OPEN, T.assetTarget(T.SHERPA), 0);
        assertFalse(minter.assetInfo(T.SHERPA).open);
        vm.warp(made + 60 days);
        vm.expectRevert(SvmBridgeVotes.NoChange.selector);
        this.proposeExternal(T.SET_TOKEN_OPEN, T.assetTarget(T.SHERPA), 0);
    }

    // ------------------------------------------------------------------ BNB-03

    /// A pause lifted on SteemVM before anyone carried it: one validator with the least weight could still pause BNB with
    /// it for two days. Now BNB can be told in advance, with the 90% that also lift a pause at once.
    function test_BNB03_liftedPauseIsOverOnBnbToo() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3)); // 9999
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        assertFalse(hub.paused());
        carry(u);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(p);
        assertFalse(minter.paused());
        // The same unpause does nothing twice, and doesn't stand in the way of the next pause.
        vm.expectRevert(BridgeMinter.NotPaused.selector);
        this.carryExternal(u);
        vm.warp(vm.getBlockTimestamp() + 1);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }

    /// 75% isn't enough for that while BNB runs: stolen keys could end pauses before they arrive.
    function test_L23_inAdvanceNeeds90Percent() public {
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 7_500, 9_000));
        this.carryExternal(u);
    }

    // ------------------------------------------------------------------ BNB-04

    /// A signed validator set had no date, so one messenger could bring an outdated one instead of the new one.
    function test_BNB04_outdatedSetIsRefused() public {
        T.ValidatorSet memory cur = activeSet();
        STAKING.set(vals[4].op, 500 * ONE, 3);
        vm.warp(vm.getBlockTimestamp() + 24 hours);
        vm.prank(messenger);
        hub.startSetUpdate();
        T.ValidatorSet memory a = setOf(sets.pendingHash());
        T.Sig[] memory sa = raw(cur, T.hashSetStruct(a), cur.signers);
        rotate(3); // its key was stolen
        vm.warp(vm.getBlockTimestamp() + 90 days);
        vm.prank(messenger);
        hub.startSetUpdate();
        T.ValidatorSet memory b = setOf(sets.pendingHash());
        T.Sig[] memory sb = raw(cur, T.hashSetStruct(b), cur.signers);
        vm.startPrank(messenger);
        vm.expectRevert(BridgeMinter.Expired.selector);
        minter.updateValidatorSet(a, cur, sa); // 90 days old
        minter.updateValidatorSet(b, cur, sb);
        vm.warp(vm.getBlockTimestamp() + 6 hours);
        minter.applySet();
        vm.stopPrank();
        assertEq(minter.setHash(), T.setHash(b));
    }

    // ------------------------------------------------------------------ BNB-05

    /// A daily limit under the minimum closes the way home as well. BNB still obeys one that validators sign by hand, but it
    /// can't be proposed any more.
    function test_BNB05_dailyLimitUnderTheMinimumIsRefused() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        this.proposeExternal(T.SET_DAILY_LIMIT, A0, ONE - 1);
        T.ValidatorSet memory cur = activeSet();
        uint256 nonce = stamp(99);
        T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.SET_DAILY_LIMIT, A0, ONE - 1), cur.signers);
        vm.prank(messenger);
        minter.queueSetting(nonce, T.SET_DAILY_LIMIT, A0, ONE - 1, cur, s);
        vm.startPrank(bob);
        vm.expectRevert(BridgeMinter.BadAmount.selector);
        minter.returnTokens(T.STEEM, ONE, bob);
        vm.expectRevert(BridgeMinter.BadAmount.selector);
        minter.returnTokens(T.STEEM, ONE - 1, bob);
        vm.stopPrank();
    }

    // ------------------------------------------------------------------ BNB-06

    /// What waits on BNB never expires: SteemVM's 21 days don't exist here.
    function test_BNB06_queuedChangesNeverExpire() public {
        address code = release("Minter", 3);
        uint256 r = vote(T.SET_CAP, A0, 30_000 * ONE, who(0, 1, 2));
        carry(r);
        carry(vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2)));
        vm.warp(vm.getBlockTimestamp() + 365 days);
        vm.startPrank(messenger);
        minter.applySetting(N(r));
        minter.applyUpgrade();
        vm.stopPrank();
        assertEq(minter.assetInfo(0).cap, 30_000 * ONE);
        assertEq(BridgeProxy(payable(address(minter))).currentCode(), code);
    }

    // ------------------------------------------------------------------ BNB-07

    /// `init` accepts a vault that somebody else can upgrade. `proxyRights` shows it; `bridge verify-deployment` checks it.
    function test_BNB07_vaultWithAnotherUpgraderIsAccepted() public {
        address deployer = makeAddr("other-deployer");
        T.ValidatorSet memory set = activeSet();
        vm.chainId(REMOTE);
        vm.startPrank(deployer);
        address code = address(new BridgeMinter());
        address vaultCode = address(new BridgeVault());
        address at_ = vm.computeCreateAddress(deployer, vm.getNonce(deployer) + 1);
        BridgeProxy v = new BridgeProxy(vaultCode, at_, deployer, abi.encodeCall(BridgeVault.init, (at_)));
        BridgeProxy m = new BridgeProxy(
            code,
            A0,
            A0,
            abi.encodeCall(
                BridgeMinter.init,
                (set, BridgeVault(address(v)), address(hub), address(custody), LOCAL, firstTokens(), delays())
            )
        );
        assertEq(address(m), at_);
        v.upgradeCode(release("Vault", 2)); // no vote, no wait
        vm.stopPrank();
        assertTrue(v.mayUpgrade(deployer));
        (address upgrader, address other,) = v.proxyRights();
        assertEq(upgrader, address(m));
        assertEq(other, deployer);
    }

    // ------------------------------------------------------------------ BNB-08

    /// Turns are a habit of the oracles, not a rule here: any listed messenger can take any delivery and its fee.
    function test_BNB08_turnsAreNotEnforced() public {
        joinMessenger(1);
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.prank(vals[1].op); // copies the waiting transaction and pays more gas
        minter.deliver(id, 0, bob, 10 * ONE, set, s);
        vm.prank(messenger);
        vm.expectRevert(BridgeMinter.AlreadyDelivered.selector);
        minter.deliver(id, 0, bob, 10 * ONE, set, s);
        assertEq(minter.deliveriesFrom(0, 1)[0].messenger, vals[1].op);
    }

    // ------------------------------------------------------------------ BNB-09

    /// A token BNB accepted but SteemVM never lists (for example because the vault makes another address than
    /// `wrappedAt`) can't be listed again under a new number.
    function test_BNB09_tokenHalfListedStaysSo() public {
        MockToken t = new MockToken("Extra", "EXT", 18);
        T.Token memory info = T.Token(LOCAL, address(t), 18, "Extra", "EXT", 10 * ONE, 10 * ONE, ONE);
        vm.startPrank(vals[0].signer);
        uint32 a = tokens.describe(info);
        uint32 b = tokens.describe(info);
        vm.stopPrank();
        carry(vote(T.ADD_TOKEN, T.assetTarget(a), uint256(T.tokenHash(info)), who(0, 1, 2)));
        assertFalse(tokens.isListed(a));
        uint256 n = vote(T.ADD_TOKEN, T.assetTarget(b), uint256(T.tokenHash(info)), who(0, 1, 2));
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        this.carryExternal(n);
    }

    // ------------------------------------------------------------- no problem found

    /// The bare code behind the proxies does nothing for anyone, not even with a made-up set and valid signatures.
    function test_ok_bareCodeIsUseless() public {
        BridgeMinter m = BridgeMinter(BridgeProxy(payable(address(minter))).currentCode());
        BridgeVault v = BridgeVault(BridgeProxy(payable(address(vault))).currentCode());
        T.ValidatorSet memory own = T.ValidatorSet(0, new address[](1), new uint16[](1));
        (own.signers[0], own.weights[0]) = (vals[0].signer, 10_000);
        uint256 nonce = stamp(1);
        bytes32 h = T.digest(m.domainSeparator(), T.hashAction(nonce, T.PAUSE, A0, 0));
        T.Sig[] memory s = new T.Sig[](1);
        s[0] = sign(vals[0].signer, h);
        vm.startPrank(vals[0].signer);
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        m.pause(nonce, own, s);
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        m.addMessenger(nonce, vals[0].signer, own, s);
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        m.removeMessenger(nonce, vals[0].signer, own, s);
        vm.expectRevert(BridgeMinter.OnlyMessenger.selector);
        m.applyUpgrade();
        vm.expectRevert(BridgeMinter.OnlyMessenger.selector);
        m.applySet();
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        m.returnTokens(0, 1, bob);
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        m.depositTokens(0, 1, bob);
        vm.expectRevert(BridgeVault.OnlyController.selector);
        v.release(address(sbd), bob, 1);
        vm.expectRevert(BridgeVault.OnlyController.selector);
        v.createWrapped(1, "a", "b", 18);
        vm.stopPrank();
        m.onUpgrade();
        v.onUpgrade();
        minter.onUpgrade();
        vault.onUpgrade();
        backed();
    }

    /// Two votes of one second: the number decides, whatever the order they're carried in.
    function test_ok_twoActionsOfOneSecond() public {
        uint256 first = vote(T.SET_MIN_AMOUNT, A0, 2 * ONE, who(0, 1, 2));
        uint256 second = vote(T.SET_MIN_AMOUNT, A0, 3 * ONE, who(0, 1, 2));
        assertEq(T.timeOf(N(first)), T.timeOf(N(second)));
        carry(second);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(first);
        assertEq(minter.assetInfo(0).minAmount, 3 * ONE);
    }

    /// Age limits to the second, for a pause and for the rest.
    function test_ok_ageLimits() public {
        T.ValidatorSet memory cur = activeSet();
        uint256 t = vm.getBlockTimestamp();
        uint256[4] memory times = [t + 1 hours, t + 1 hours + 1, t - 14 days, t - 14 days - 1];
        for (uint256 i; i < 4; ++i) {
            uint256 snap = vm.snapshotState();
            uint256 nonce = T.nonceAt(times[i], 9);
            T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.SET_MIN_AMOUNT, A0, 5), cur.signers);
            if (i % 2 == 1) vm.expectRevert(BridgeMinter.Expired.selector);
            vm.prank(messenger);
            minter.queueSetting(nonce, T.SET_MIN_AMOUNT, A0, 5, cur, s);
            vm.revertToState(snap);
        }
        (times[2], times[3]) = (t - 2 days, t - 2 days - 1);
        for (uint256 i; i < 4; ++i) {
            uint256 snap = vm.snapshotState();
            uint256 nonce = T.nonceAt(times[i], 9);
            T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.PAUSE, A0, 0), cur.signers);
            if (i % 2 == 1) vm.expectRevert(BridgeMinter.Expired.selector);
            vm.prank(messenger);
            minter.pause(nonce, cur, s);
            vm.revertToState(snap);
        }
    }

    /// Everything signed for one message is refused as any other, with the same fields.
    function test_ok_kindsDontMix() public {
        T.ValidatorSet memory cur = activeSet();
        uint256 nonce = stamp(50);
        address m = makeAddr("m");
        T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.ADD_MESSENGER, m, 0), cur.signers);
        vm.prank(messenger);
        vm.expectRevert(T.BadSignature.selector);
        minter.removeMessenger(nonce, m, cur, s);
        s = raw(cur, T.hashAction(nonce, T.UNPAUSE, A0, 0), cur.signers);
        vm.prank(messenger);
        vm.expectRevert(T.BadSignature.selector);
        minter.pause(nonce, cur, s);
        s = raw(cur, T.hashAction(nonce, T.SET_CAP, A0, 7), cur.signers);
        vm.prank(messenger);
        vm.expectRevert(T.BadSignature.selector);
        minter.queueSetting(nonce, T.SET_DAILY_LIMIT, A0, 7, cur, s);
        vm.prank(messenger);
        vm.expectRevert(T.BadSignature.selector);
        minter.queueSetting(nonce, T.SET_CAP, T.assetTarget(1), 7, cur, s);
    }

    /// "No limit" is the largest uint128. Up to it everything works, and nothing gets past it.
    function test_ok_noLimitExtremes() public {
        carry(vote(T.SET_CAP, A0, T.MAX_AMOUNT, who(0, 1, 2)));
        carry(vote(T.SET_DAILY_LIMIT, A0, T.MAX_AMOUNT, who(0, 1, 2)));
        vm.warp(vm.getBlockTimestamp() + 48 hours);
        uint256[2] memory open = [N(votes.count() - 1), N(votes.count())];
        vm.startPrank(messenger);
        minter.applySetting(open[0]);
        minter.applySetting(open[1]);
        vm.stopPrank();
        T.ValidatorSet memory cur = activeSet();
        uint256[4] memory bad = [T.MAX_AMOUNT + 1, uint256(1) << 255, type(uint256).max, T.MAX_AMOUNT + (uint256(1) << 128)];
        for (uint256 i; i < 4; ++i) {
            T.Sig[] memory b = raw(cur, T.hashDeliver(90 + i, 0, bob, bad[i]), cur.signers);
            vm.prank(messenger);
            vm.expectRevert(BridgeMinter.CapExceeded.selector);
            minter.deliver(90 + i, 0, bob, bad[i], cur, b);
        }
        for (uint256 i; i < 3; ++i) { // all of it, back, and again within one day
            T.Sig[] memory s = raw(cur, T.hashDeliver(80 + i, 0, bob, T.MAX_AMOUNT), cur.signers);
            vm.prank(messenger);
            minter.deliver(80 + i, 0, bob, T.MAX_AMOUNT, cur, s);
            vm.prank(bob);
            minter.returnTokens(0, T.MAX_AMOUNT, bob);
        }
        assertEq(minter.netMinted(0), 0);
    }

    /// A listed token whose own code calls the bridge back, as a messenger that holds valid signatures.
    function test_ok_reentryThroughTheVault() public {
        HookToken t = new HookToken();
        uint32 id = addToken(T.Token(REMOTE, address(t), 18, "Hook", "HK", 1_000 * ONE, 100 * ONE, ONE));
        t.mint(alice, 100 * ONE);
        vm.startPrank(alice);
        t.approve(address(vault), type(uint256).max);
        minter.depositTokens(id, 50 * ONE, bob);
        vm.stopPrank();
        T.ValidatorSet memory cur = activeSet();
        uint256 nonce = stamp(500);
        T.Sig[] memory s = raw(cur, T.hashAction(nonce, T.ADD_MESSENGER, address(t), 0), cur.signers);
        vm.prank(messenger);
        minter.addMessenger(nonce, address(t), cur, s);
        T.Sig[] memory one = raw(cur, T.hashDeliver(70, id, bob, 10 * ONE), cur.signers);
        T.Sig[] memory two = raw(cur, T.hashDeliver(71, id, bob, 10 * ONE), cur.signers);
        // The same delivery again, and another one, from inside the first.
        t.setHook(address(minter), abi.encodeCall(minter.deliver, (70, id, bob, 10 * ONE, cur, one)));
        vm.prank(messenger);
        minter.deliver(70, id, bob, 10 * ONE, cur, one);
        assertEq(t.last(), bytes4(keccak256("ReentrancyGuardReentrantCall()")));
        t.setHook(address(minter), abi.encodeCall(minter.deliver, (71, id, bob, 10 * ONE, cur, two)));
        T.Sig[] memory three = raw(cur, T.hashDeliver(72, id, bob, 10 * ONE), cur.signers);
        vm.prank(messenger);
        minter.deliver(72, id, bob, 10 * ONE, cur, three);
        assertEq(t.last(), bytes4(keccak256("ReentrancyGuardReentrantCall()")));
        // What others read in the middle of it already counts the payout.
        assertEq(t.lockedSeen(), 30 * ONE);
        assertEq(vault.locked(address(t)), 30 * ONE);
        assertEq(t.balanceOf(address(vault)), 30 * ONE);
    }

    /// Gas with far more validators than SteemVM has: every call stays under 2^24, the most one transaction may use.
    function test_ok_gasWithManyValidators() public {
        uint256[2] memory sizes = [uint256(100), 500];
        for (uint256 z; z < 2; ++z) {
            uint256 n = sizes[z];
            T.ValidatorSet memory set = bigSet(n);
            vm.chainId(REMOTE);
            address from = makeAddr("big-deployer");
            vm.startPrank(from);
            (BridgeMinter m,) = newMinter(from, set, address(hub), address(custody), LOCAL, firstTokens(), delays());
            vm.stopPrank();
            vm.chainId(LOCAL);
            address me = makeAddr("big-messenger");
            uint256 nonce = stamp(1);
            T.Sig[] memory s = bigSigs(m, set, T.hashAction(nonce, T.ADD_MESSENGER, me, 0));
            vm.prank(me);
            m.addMessenger(nonce, me, set, s);
            s = bigSigs(m, set, T.hashDeliver(1, 0, bob, ONE));
            measure(me, m, abi.encodeCall(m.deliver, (1, 0, bob, ONE, set, s)), "deliver", n);
            T.ValidatorSet memory next = T.ValidatorSet(setNo(2), set.signers, set.weights);
            s = bigSigs(m, set, T.hashSetStruct(next));
            measure(me, m, abi.encodeCall(m.updateValidatorSet, (next, set, s)), "updateValidatorSet", n);
        }
    }

    function measure(address me, BridgeMinter m, bytes memory data, string memory what, uint256 n) internal {
        uint256 cost = 21_000;
        for (uint256 i; i < data.length; ++i) {
            cost += data[i] == 0 ? 10 : 40; // EIP-7623 floor, the higher of the two prices
        }
        vm.prank(me);
        uint256 g = gasleft();
        (bool ok,) = address(m).call(data);
        cost += g - gasleft();
        assertTrue(ok);
        emit log_named_uint(string.concat(what, ", validators ", vm.toString(n)), cost);
        assertLt(cost, 1 << 24);
    }

    function bigSet(uint256 n) internal returns (T.ValidatorSet memory set) {
        address[] memory a = new address[](n);
        for (uint256 i; i < n; ++i) {
            uint256 pk = uint256(keccak256(abi.encode("big", i)));
            a[i] = vm.addr(pk);
            keyFor[a[i]] = pk;
        }
        uint256[] memory w = new uint256[](n);
        for (uint256 i; i < n; ++i) {
            w[i] = uint160(a[i]);
        }
        w = vm.sort(w);
        uint16[] memory weights = new uint16[](n);
        for (uint256 i; i < n; ++i) {
            (a[i], weights[i]) = (address(uint160(w[i])), uint16(10_000 / n));
        }
        return T.ValidatorSet(1, a, weights);
    }

    function bigSigs(BridgeMinter m, T.ValidatorSet memory set, bytes32 h) internal view returns (T.Sig[] memory s) {
        s = new T.Sig[](set.signers.length * 3 / 4);
        for (uint256 i; i < s.length; ++i) {
            s[i] = sign(set.signers[i], T.digest(m.domainSeparator(), h));
            s[i].index = uint16(i);
        }
    }
}

contract HookToken is ERC20 {
    address to_;
    bytes data_;
    bytes4 public last;
    uint256 public lockedSeen;

    constructor() ERC20("Hook", "HK") {}

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }

    function setHook(address to, bytes calldata data) external {
        (to_, data_) = (to, data);
    }

    function _update(address from, address to, uint256 v) internal override {
        super._update(from, to, v);
        if (to_ == address(0)) return;
        (bool ok, bytes memory out) = to_.call(data_);
        last = ok ? bytes4(0) : bytes4(out);
        lockedSeen = BridgeMinter(to_).vault().locked(address(this));
    }
}
