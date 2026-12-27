// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";
import {Apportion} from "../../src/lib/Apportion.sol";

/// Tests that were missing: each one fails for a small change to the contracts that no other test noticed (mutation
/// testing, 24 December 2026).
contract MissingTest is BaseTest {
    address constant A0 = address(0);
    uint256 constant TINY = 4;
    /// Half of the order of secp256k1, the largest `s` that's accepted.
    uint256 constant HALF = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;

    function apply_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function facts(uint256 n) internal view returns (SvmBridgeHub.CarriedFact[] memory f) {
        f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(n, messenger);
    }

    function direct(uint256 nonce, uint8 kind, address target, uint256 value)
        internal
        view
        returns (T.ValidatorSet memory set, T.Sig[] memory s)
    {
        set = activeSet();
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(nonce, kind, target, value)), who(0, 1, 2));
    }

    // ------------------------------------------------------------------- hub

    /// A delivery counts at 7500 weight, not when the first validator says so. That one names who gets the fees.
    function test_deliveryNeeds7500() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, ONE);
        address liar = vals[3].signer;
        SvmBridgeHub.CarriedFact[] memory f = facts(id);
        f[0].messenger = liar;
        vm.prank(liar);
        hub.confirmDeliveries(f);
        assertFalse(hub.withdrawal(id).delivered);
        assertEq(book.owed(liar, T.STEEM), 0);
        confirmDelivery(id, who(0, 1));
        assertFalse(hub.withdrawal(id).delivered);
        confirmDelivery(id, who(2));
        assertTrue(hub.withdrawal(id).delivered);
        assertEq(book.owed(messenger, T.STEEM), ONE);
    }

    /// The same for what was carried to BNB.
    function test_carriedActionNeeds7500() public {
        uint256 n = vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2));
        SvmBridgeHub.CarriedFact[] memory f = facts(n);
        for (uint256 i; i < 3; ++i) {
            assertFalse(votes.action(n).carried);
            vm.prank(vals[i].signer);
            hub.confirmActions(f);
        }
        assertTrue(votes.action(n).carried);
    }

    /// Signing a pause that already passed adds a signature and nothing else: the 48 hours don't start again.
    function test_lateSignatureOnAPause() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        uint256 since = hub.pausedAt();
        vm.warp(block.timestamp + 10 hours);
        signOne(p, 3);
        assertEq(hub.pausedAt(), since);
        assertEq(votes.action(p).passedAt, since);
    }

    /// A setting in effect on SteemVM can still collect signatures: BNB may need more of them.
    function test_signAfterItIsInEffect() public {
        uint256 n = vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2));
        apply_(n);
        signOne(n, 3);
        (address[] memory by,,) = hub.signaturesOf(hub.actionDigest(n));
        assertEq(by.length, 4);
    }

    /// Every part of the configuration is compared, not only the first one.
    function test_everyWrongPartIsRefused() public {
        address code_ = deployCode("SvmBridgeHub.sol:SvmBridgeHub");
        address me = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 18);
        SvmBridgeHub.Config memory good = hubConfig(address(minter));
        SvmBridgeRpcs otherRpcs;
        SvmBridgeTokens otherTokens;
        SvmBridgeSets otherSets;
        {
            address[] memory a = new address[](1);
            uint256[] memory l = new uint256[](1);
            l[0] = ONE;
            T.Token[] memory one = new T.Token[](1);
            one[0] = T.Token(LOCAL, A0, 18, "STEEM", "STEEM", ONE, ONE, 1);
            good.custody = newCustody(me, 48 hours, a, l, l); // 2 contracts each
            good.tokens = newTokens(me, good.custody, bob, one);
            good.feeBook = newFees(me, bob, 0, 0);
            good.sets = SvmBridgeSets(proxy(deployCode("SvmBridgeSets.sol:SvmBridgeSets"), me, GOV, abi.encodeCall(SvmBridgeSets.init, (me, 1))));
            good.rpcs = newRpcs(me, rpcList());
            otherRpcs = newRpcs(me, rpcList());
            otherTokens = newTokens(me, good.custody, bob, one);
            otherSets = SvmBridgeSets(proxy(deployCode("SvmBridgeSets.sol:SvmBridgeSets"), me, GOV, abi.encodeCall(SvmBridgeSets.init, (me, 1))));
        }
        good.votes = SvmBridgeVotes(address(new BridgeProxy(
            address(votesCode()), me, GOV,
            abi.encodeCall(SvmBridgeVotes.init, (me, good.custody, good.sets, good.rpcs, good.tokens, 48 hours, 48 hours))
        )));
        assertEq(vm.computeCreateAddress(address(this), vm.getNonce(address(this))), me, "count the contracts above again");
        uint256 snap = vm.snapshotState();
        for (uint256 i; i < 11; ++i) {
            SvmBridgeHub.Config memory c = hubConfig(address(minter));
            (c.custody, c.tokens, c.feeBook, c.sets, c.rpcs, c.votes) =
                (good.custody, good.tokens, good.feeBook, good.sets, good.rpcs, good.votes);
            if (i == 0) c.custody = custody;
            if (i == 1) c.tokens = tokens;
            if (i == 2) c.feeBook = book;
            if (i == 3) c.sets = sets;
            if (i == 4) c.rpcs = rpcs;
            if (i == 5) c.votes = votes;
            if (i == 6) c.minter = A0;
            if (i == 7) c.remoteChainId = 97;
            if (i == 8) c.rpcs = otherRpcs; // made for this hub, but the votes use the other ones
            if (i == 9) c.tokens = otherTokens;
            if (i == 10) c.sets = otherSets;
            vm.expectRevert(SvmBridgeHub.BadConfig.selector);
            new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeHub.init, (c)));
            vm.revertToState(snap);
        }
        new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeHub.init, (good)));
    }

    /// A part made for another hub is refused, even if all the others were made to go with it.
    function test_partOfAnotherHubIsRefused() public {
        for (uint256 wrong; wrong < 7; ++wrong) {
            uint256 snap = vm.snapshotState();
            address me = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 13);
            SvmBridgeHub.Config memory c = hubConfig(address(minter));
            address[] memory a = new address[](1);
            uint256[] memory l = new uint256[](1);
            l[0] = ONE;
            T.Token[] memory one = new T.Token[](1);
            one[0] = T.Token(LOCAL, A0, 18, "STEEM", "STEEM", ONE, ONE, 1);
            c.custody = newCustody(wrong == 0 ? bob : me, 48 hours, a, l, l);
            c.tokens = newTokens(wrong == 1 ? bob : me, c.custody, bob, one);
            c.feeBook = newFees(wrong == 2 ? bob : me, bob, 0, 0);
            c.sets = SvmBridgeSets(
                proxy(deployCode("SvmBridgeSets.sol:SvmBridgeSets"), me, GOV, abi.encodeCall(SvmBridgeSets.init, (wrong == 3 ? bob : me, 1)))
            );
            c.rpcs = newRpcs(wrong == 4 ? bob : me, rpcList());
            c.votes = SvmBridgeVotes(
                proxy(
                    deployCode("SvmBridgeVotes.sol:SvmBridgeVotes"),
                    me,
                    GOV,
                    abi.encodeCall(
                        SvmBridgeVotes.init, (wrong == 5 ? bob : me, c.custody, c.sets, c.rpcs, c.tokens, 48 hours, 48 hours)
                    )
                )
            );
            address code_ = deployCode("SvmBridgeHub.sol:SvmBridgeHub");
            if (wrong < 6) vm.expectRevert(SvmBridgeHub.BadConfig.selector);
            address made = address(new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeHub.init, (c))));
            if (wrong == 6) assertEq(made, me); // nothing wrong: accepted
            vm.revertToState(snap);
        }
    }

    SvmBridgeVotes private _votesCode;

    function votesCode() internal returns (SvmBridgeVotes) {
        if (address(_votesCode) == A0) _votesCode = new SvmBridgeVotes();
        return _votesCode;
    }

    // ----------------------------------------------------------------- votes

    /// Joining and leaving are votes about the same thing: once a later one was carried, an older one is over.
    function test_joiningAndLeavingShareAGroup() public {
        vm.prank(vals[1].signer);
        hub.registerMessenger();
        uint256 join = votes.count();
        vm.prank(vals[1].signer);
        hub.leaveMessenger();
        uint256 leave = votes.count();
        assertTrue(votes.isOpen(join));
        voteOpen(leave, who(0, 1, 2));
        carry(leave);
        confirmAction(leave, messenger, who(0, 1, 2));
        assertFalse(votes.isOpen(join));
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        votes.toSign(join);
    }

    /// Nobody can sign a pause any more that an unpause named.
    function test_liftedPauseTakesNoSignatures() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        votes.toSign(p);
        apply_(vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3)));
        assertEq(votes.lifted(), votes.nonceOf(p));
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        votes.toSign(p);
    }

    function test_priceRateEdges() public {
        vote(T.SET_PRICE_RATE, A0, T.MAX_AMOUNT, who(0));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.SET_PRICE_RATE, A0, uint256(T.MAX_AMOUNT) + 1);
    }

    function test_minimumInDollarsEdges() public {
        vote(T.SET_MIN_USD, A0, 1_000 * ONE, who(0));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.SET_MIN_USD, A0, 1_000 * ONE + 1);
    }

    /// A newer vote about one token doesn't end a vote about another one.
    function test_votesAboutTwoTokens() public {
        uint256 steem = vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2));
        uint256 sbd_ = vote(T.SET_CAP, T.assetTarget(T.SBD), 60 * ONE, who(0, 1, 2));
        apply_(sbd_);
        carry(sbd_);
        apply_(steem);
        carry(steem);
        assertEq(custody.capOf(T.STEEM), 10_000 * ONE);
        assertEq(minter.assetInfo(T.STEEM).cap, 10_000 * ONE);
        assertEq(minter.assetInfo(T.SBD).cap, 60 * ONE);
    }

    /// The same for upgrades on BNB, where only one waits at a time: a newer one ends an older one, for whichever contract.
    function test_newerRemoteUpgradeEndsTheOlder() public {
        uint256 a = vote(T.UPGRADE_REMOTE, address(minter), uint160(bob), who(0));
        uint256 other = vote(T.UPGRADE_REMOTE, address(vault), uint160(bob), who(0));
        uint256 b = vote(T.UPGRADE_REMOTE, address(minter), uint160(release("Minter", 3)), who(0, 1, 2));
        assertTrue(votes.isOpen(a));
        carry(b);
        confirmAction(b, messenger, who(0, 1, 2));
        assertFalse(votes.isOpen(a));
        assertTrue(votes.isOpen(other)); // of the other contract
    }

    /// Messenger votes come from the hub only, whatever the value looks like.
    function test_onlyKnownKindsCanBeProposed() public {
        uint256 id = uint256(keccak256(abi.encode("one", "https://one-b.example")));
        votesRefuse(T.ADD_MESSENGER, id);
        votesRefuse(T.REMOVE_MESSENGER, id);
        votesRefuse(99, id);
    }

    function votesRefuse(uint8 kind, uint256 value) internal {
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(kind, A0, value);
    }

    /// After an unpause that named a pause only BNB knew, there's nothing left to lift: not that one, not an older one.
    function test_nothingLeftToLift() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 2);
        uint256 high = at(900);
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(high, T.PAUSE, A0, 0);
        vm.prank(messenger);
        minter.pause(high, set, s);
        apply_(vote(T.UNPAUSE, A0, high, who(0, 1, 2, 3)));
        assertEq(votes.lifted(), high);
        for (uint256 i; i < 3; ++i) {
            uint256 value = i == 0 ? high - 1 : votes.pauseNonce();
            if (i == 2) { // BNB isn't told yet, so this one still makes sense
                value = high;
                uint256 again = vote(T.UNPAUSE, A0, high, who(0, 1, 2, 3));
                carry(again);
                confirmAction(again, messenger, who(0, 1, 2));
            }
            vm.expectRevert(SvmBridgeVotes.NotPaused.selector);
            vm.prank(vals[0].signer);
            votes.propose(T.UNPAUSE, A0, value);
        }
    }

    /// Someone out of proposals can still ask for an unpause.
    function test_unpausingIsAlwaysPossible() public {
        for (uint256 i; i < 10; ++i) {
            vm.prank(vals[1].signer);
            votes.propose(T.SET_CAP, A0, 1 + i);
        }
        vm.expectRevert(SvmBridgeVotes.TooMany.selector);
        vm.prank(vals[1].signer);
        votes.propose(T.SET_CAP, A0, 0); // zero is like any other value
        vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vote(T.UNPAUSE, A0, 0, who(1));
    }

    /// What was signed in the second of the pause is older than the pause, for upgrades on BNB too.
    function test_upgradeFromTheSecondOfThePause() public {
        address code_ = release("Vault", 3);
        uint256 nonce = at(500);
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, T.UPGRADE_REMOTE, address(vault), uint160(code_));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.expectRevert(BridgeMinter.Expired.selector);
        vm.prank(messenger);
        minter.queueUpgrade(nonce, address(vault), code_, set, s);
    }

    function test_pauseVoteLastsADay() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0));
        vm.warp(block.timestamp + 1 days);
        assertTrue(votes.isOpen(p));
        vm.warp(block.timestamp + 1);
        assertFalse(votes.isOpen(p));
    }

    /// Messengers count their turns from the moment a transfer was ready, whoever signs later.
    function test_readyTimeStays() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        uint256 ready = vm.getBlockTimestamp(); // with via_ir, block.timestamp would be read again after the warp
        vm.warp(block.timestamp + 100);
        signWithdrawal(id, who(3));
        (,, uint64 reachedAt) = hub.signaturesOf(hub.withdrawalDigest(id));
        assertEq(reachedAt, ready);
    }

    /// Validators may confirm two votes in the other order than BNB got them. The newer one still counts.
    function test_confirmedInTheOtherOrder() public {
        uint256 a = vote(T.SET_CAP, A0, 9_000 * ONE, who(0, 1, 2));
        uint256 between = vote(T.SET_CAP, A0, 8_000 * ONE, who(0));
        uint256 b = vote(T.SET_CAP, A0, 7_000 * ONE, who(0, 1, 2));
        carry(a);
        carry(b);
        confirmAction(b, messenger, who(0, 1, 2));
        confirmAction(a, messenger, who(0, 1, 2));
        assertFalse(votes.isOpen(between));
    }

    /// The fixed minimum may be the whole daily limit, not more.
    function test_minimumUpToTheDailyLimit() public {
        vote(T.SET_MIN_AMOUNT, A0, 5_000 * ONE, who(0));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.SET_MIN_AMOUNT, A0, 5_000 * ONE + 1);
    }

    /// The longest name a price can have.
    function test_priceNameWith32Letters() public {
        vm.etch(address(PRICES), type(MockPrices).runtimeCode);
        PRICES.set("ABCDEFGHIJKLMNOPQRSTUVWXYZABC/USD", 7, block.timestamp); // 33 letters: another price
        PRICES.set("ABCDEFGHIJKLMNOPQRSTUVWXYZAB/USD", 5, block.timestamp);
        assertEq(tokens.priceNow("ABCDEFGHIJKLMNOPQRSTUVWXYZAB/USD"), 5);
    }

    function test_largestPriceAndFirstRate() public {
        vm.etch(address(PRICES), type(MockPrices).runtimeCode);
        PRICES.set("A", T.MAX_AMOUNT, block.timestamp);
        assertEq(tokens.priceNow("A"), T.MAX_AMOUNT);
        PRICES.set("A", uint256(T.MAX_AMOUNT) + 1, block.timestamp);
        assertEq(tokens.priceNow("A"), 0);
        uint32 id = addToken(T.Token(LOCAL, address(new MockToken("X", "X", 18)), 18, "X", "X", ONE, ONE, 1));
        (, uint256 rate) = tokens.priceRule(id);
        assertEq(rate, ONE);
    }

    /// Each first token has exactly one price rule.
    function test_oneRulePerToken() public {
        address code_ = deployCode("SvmBridgeTokens.sol:SvmBridgeTokens");
        T.Token[] memory list = firstTokens();
        for (uint256 n = 2; n < 5; n += 2) {
            SvmBridgeTokens.PriceRule[] memory rules = new SvmBridgeTokens.PriceRule[](n);
            vm.expectRevert(SvmBridgeTokens.BadToken.selector);
            new BridgeProxy(
                code_, A0, GOV, abi.encodeCall(SvmBridgeTokens.init, (address(hub), custody, REMOTE, bob, list, rules, 0, remoteNames()))
            );
        }
    }

    /// Oracles compare the last pause on both sides.
    function test_snapshotShowsTheLastPause() public {
        assertEq(minter.snapshot(1, 0, 1, new uint256[](0)).lastPause, 0);
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        carry(p);
        assertEq(minter.snapshot(1, 0, 1, new uint256[](0)).lastPause, N(p));
        assertEq(minter.snapshot(1, 0, 1, new uint256[](0)).pausedAt, block.timestamp);
    }

    /// Describing an address that's in use again changes nothing.
    function test_describeAnActiveRpc() public {
        vm.prank(vals[0].signer);
        bytes32 id = hub.describeRpc("two", "https://two.example");
        assertTrue(rpcs.get(id).active);
    }

    function test_sameRpcTwiceAtTheStart() public {
        SvmBridgeRpcs.Rpc[] memory list = rpcList();
        list[1] = list[0];
        address code_ = deployCode("SvmBridgeRpcs.sol:SvmBridgeRpcs");
        vm.expectRevert(SvmBridgeRpcs.BadRpc.selector);
        new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeRpcs.init, (address(hub), list)));
    }

    /// Someone who asks again, leaves and comes back is on the hub's list once.
    function test_messengerOnTheListOnce() public {
        for (uint256 i; i < 2; ++i) {
            vm.prank(vals[1].signer);
            hub.registerMessenger();
            vm.warp(block.timestamp + 7 days + 1);
        }
        joinMessenger(1);
        vm.prank(vals[1].signer);
        hub.leaveMessenger();
        uint256 n = votes.count();
        voteOpen(n, who(0, 1, 2));
        carry(n);
        confirmAction(n, messenger, who(0, 1, 2));
        joinMessenger(1);
        (address[] memory list,) = hub.messengers();
        assertEq(list.length, 2);
    }

    /// Settings that make no sense are refused at the start, and the largest that do aren't.
    function test_firstSettings() public {
        address code_ = deployCode("BridgeVault.sol:BridgeVault");
        vm.expectRevert(BridgeVault.BadController.selector);
        new BridgeProxy(code_, A0, A0, abi.encodeCall(BridgeVault.init, (A0)));
        address[] memory a = new address[](1);
        uint256[] memory cap = new uint256[](1);
        uint256[] memory limit = new uint256[](1);
        (cap[0], limit[0]) = (ONE, ONE + 1);
        code_ = deployCode("SvmBridgeCustody.sol:SvmBridgeCustody");
        vm.expectRevert(SvmBridgeCustody.BadAsset.selector);
        new BridgeProxy(code_, A0, GOV, abi.encodeCall(SvmBridgeCustody.init, (bob, GOV, 48 hours, a, cap, limit, new bool[](1))));
        SvmBridgeFees f = newFees(address(hub), bob, 100, T.MAX_AMOUNT);
        assertEq(f.bridgeFeeBps(), 100);
    }

    // ------------------------------------------------------------------ sets

    /// A member with a tiny weight leaves. The others' weights barely move, but the set has changed.
    function test_smallMemberLeaves() public {
        // Its key has to sort last, so that the others keep their places.
        uint256 pk = 1;
        while (uint160(vm.addr(pk)) >> 152 < 0xff) ++pk;
        (vals[TINY].signer, vals[TINY].key) = (vm.addr(pk), pk);
        keyFor[vm.addr(pk)] = pk;
        registerKey(TINY);
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[0].op, 2_600 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory s = sign(vals[i].signer, d);
            vm.prank(vals[i].signer);
            hub.signSet(h, s);
        }
        for (uint256 i; i < 3; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, messenger);
        }
        T.ValidatorSet memory now_ = activeSet();
        assertEq(now_.signers[4], vals[TINY].signer);
        assertFalse(sets.updateNeeded());
        STAKING.set(vals[TINY].op, ONE, 1);
        assertTrue(sets.updateNeeded());
    }

    /// Two members share the largest weight. The point a tiny one gets comes from the first of them, as in the Go code.
    function test_equalLargestWeights() public pure {
        address[] memory a = new address[](3);
        uint256[] memory s = new uint256[](3);
        (a[0], a[1], a[2]) = (address(1), address(2), address(3));
        (s[0], s[1], s[2]) = (1e30, 1e30, 1);
        uint16[] memory w = Apportion.weights(a, s);
        assertEq(w[0], 4_999);
        assertEq(w[1], 5_000);
        assertEq(w[2], 1);
        // And from the largest, not from the first.
        (a[0], a[1], a[2]) = (address(1), address(2), address(3));
        (s[0], s[1], s[2]) = (1, 1e30, 1e30);
        w = Apportion.weights(a, s);
        assertEq(w[0], 1);
        assertEq(w[1], 4_999);
        assertEq(w[2], 5_000);
        // Rounding, from the same calculation in Python.
        (a[0], a[1], a[2]) = (address(1), address(2), address(3));
        (s[0], s[1], s[2]) = (49, 29, 31);
        w = Apportion.weights(a, s);
        assertEq(w[0], 4_495);
        assertEq(w[1], 2_661);
        assertEq(w[2], 2_844);
    }

    // ---------------------------------------------------------------- minter

    /// One set after the other. BNB forgets the waiting set once it counts, or no other could follow.
    function test_twoSetsInARow() public {
        uint64 last;
        for (uint64 i = 2; i < 5; ++i) {
            T.ValidatorSet memory cur = activeSet();
            T.ValidatorSet memory next = activeSet();
            (cur.nonce, next.nonce) = (i == 2 ? cur.nonce : last, setNo(i));
            last = next.nonce;
            T.Sig[] memory s = bundle(cur, T.digest(minter.domainSeparator(), T.hashSetStruct(next)), who(0, 1, 2));
            installSet(next, cur, s);
            assertEq(minter.setNonce(), last);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(messenger);
            minter.applySet();
        }
    }

    /// A messenger's approval from before its removal can't bring it back.
    function test_oldApprovalAfterARemoval() public {
        uint256 old = at(300);
        (T.ValidatorSet memory set, T.Sig[] memory add) = direct(old, T.ADD_MESSENGER, bob, 0);
        (, T.Sig[] memory rem) = direct(at(301), T.REMOVE_MESSENGER, bob, 0);
        vm.startPrank(messenger);
        minter.removeMessenger(at(301), bob, set, rem);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        minter.addMessenger(old, bob, set, add);
        vm.stopPrank();
    }

    /// Approving a messenger again doesn't list it twice, or removing it would leave one entry behind.
    function test_messengerListedOnce() public {
        (T.ValidatorSet memory set, T.Sig[] memory add) = direct(at(300), T.ADD_MESSENGER, messenger, 0);
        (, T.Sig[] memory rem) = direct(at(301), T.REMOVE_MESSENGER, messenger, 0);
        vm.startPrank(messenger);
        minter.addMessenger(at(300), messenger, set, add);
        assertEq(minter.messengerCount(), 1);
        minter.removeMessenger(at(301), messenger, set, rem);
        assertEq(minter.messengerCount(), 0);
        assertFalse(minter.isMessenger(messenger));
        vm.stopPrank();
    }

    /// An upgrade runs once.
    function test_upgradeAppliedOnce() public {
        upgradeRemote(address(vault), release("Vault", 3), who(0, 1, 2));
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
    }

    /// A token from BNB that was closed there opens again.
    function test_reopenOnBNB() public {
        MockToken usdt = new MockToken("Tether USD", "USDT", 18);
        usdt.mint(alice, 100 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", 100 * ONE, 100 * ONE, ONE));
        vm.prank(alice);
        usdt.approve(address(vault), 100 * ONE);
        for (uint256 open; open < 2; ++open) {
            uint256 n = vote(T.SET_TOKEN_OPEN, T.assetTarget(id), open, who(0, 1, 2));
            carry(n);
            apply_(n);
            if (open == 0) vm.expectRevert(BridgeMinter.Closed.selector);
            vm.prank(alice);
            minter.depositTokens(id, 10 * ONE, bob);
        }
        assertEq(vault.locked(address(usdt)), 10 * ONE);
    }

    /// Oracles see a waiting set in the snapshot. That's how they notice stolen keys.
    function test_snapshotShowsTheWaitingSet() public {
        T.ValidatorSet memory cur = activeSet();
        T.ValidatorSet memory next = activeSet();
        next.nonce = setNo(2);
        T.Sig[] memory s = bundle(cur, T.digest(minter.domainSeparator(), T.hashSetStruct(next)), who(0, 1, 2));
        vm.prank(messenger);
        minter.updateValidatorSet(next, cur, s);
        BridgeMinter.NextSet memory n = minter.snapshot(1, 0, 1, new uint256[](0)).nextSet;
        assertEq(n.hash, T.setHash(next));
        assertEq(n.nonce, setNo(2));
        assertEq(n.level, 2);
        assertEq(n.readyAt, block.timestamp + 6 hours);
        assertEq(n.carrier, messenger);
    }

    /// BNB knows from an unpause which pauses are over, also ones it never saw.
    function test_pauseThatWasLiftedBeforeItArrived() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        uint256 second = vote(T.PAUSE, A0, 0, who(0, 1, 2)); // stays on SteemVM
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        carry(u);
        assertEq(minter.lifted(), votes.nonceOf(second));
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(votes.nonceOf(second), T.PAUSE, A0, 0);
        uint256 nonce = votes.nonceOf(second);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(messenger);
        minter.pause(nonce, set, s);
    }

    /// Each limit of a new token is checked on its own.
    function test_newTokenLimitsOneByOne() public {
        MockToken x = new MockToken("X", "X", 18);
        for (uint256 i; i < 2; ++i) {
            T.Token memory t = T.Token(REMOTE, address(x), 18, "X", "X", ONE, ONE, 1);
            if (i == 0) t.cap = uint256(T.MAX_AMOUNT) + 1;
            else t.dailyLimit = uint256(T.MAX_AMOUNT) + 1;
            (T.ValidatorSet memory set, T.Sig[] memory s) =
                direct(at(50), T.ADD_TOKEN, T.assetTarget(7), uint256(T.tokenHash(t)));
            uint256 nonce = at(50);
            vm.chainId(REMOTE);
            vm.expectRevert(BridgeMinter.BadAsset.selector);
            vm.prank(messenger);
            minter.addToken(nonce, 7, t, set, s);
            vm.chainId(LOCAL);
        }
    }

    /// 50 tokens at most, on BNB too: the oracles read them all in one call.
    function test_tokenLimitOnBNB() public {
        for (uint32 i = 3; i <= T.MAX_TOKENS; ++i) {
            T.Token memory t = T.Token(LOCAL, address(uint160(1_000 + i)), 18, "X", "X", ONE, ONE, 1);
            uint256 nonce = at(1_000 + i);
            (T.ValidatorSet memory set, T.Sig[] memory s) =
                direct(nonce, T.ADD_TOKEN, T.assetTarget(i), uint256(T.tokenHash(t)));
            vm.chainId(REMOTE);
            if (i == T.MAX_TOKENS) vm.expectRevert(BridgeMinter.BadAsset.selector);
            vm.prank(messenger);
            minter.addToken(nonce, i, t, set, s);
            vm.chainId(LOCAL);
        }
    }

    /// The proxy checks new code itself, whoever asks. This is also the gov address's only protection.
    function test_proxyRefusesOtherCode() public {
        address wrong = deployCode("BridgeVault.sol:BridgeVault");
        vm.expectRevert(BridgeProxy.BadCode.selector);
        vm.prank(address(hub));
        BridgeProxy(payable(address(custody))).upgradeCode(wrong);
        vm.expectRevert(BridgeProxy.BadCode.selector);
        vm.prank(GOV);
        BridgeProxy(payable(address(hub))).upgradeCode(wrong);
        vm.expectRevert(BridgeProxy.BadCode.selector);
        vm.prank(GOV);
        BridgeProxy(payable(address(hub))).upgradeCode(bob);
        // By vote only the next release; gov may also go back.
        address third = release("Custody", 4);
        vm.expectRevert(BridgeProxy.BadCode.selector);
        vm.prank(address(hub));
        BridgeProxy(payable(address(custody))).upgradeCode(third);
        vm.startPrank(GOV);
        BridgeProxy(payable(address(custody))).upgradeCode(third);
        BridgeProxy(payable(address(custody))).upgradeCode(release("Custody", 1));
        vm.stopPrank();
        assertEq(custody.bridgeRelease(), 1);
    }

    /// `s` may be exactly half the order, and not one more. The key is made to fit the signature.
    function test_largestS() public {
        this.checkS(HALF, true);
        this.checkS(HALF + 1, false);
    }

    function checkS(uint256 s, bool ok) external {
        uint256 n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141;
        uint256 r = 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798; // x of G: the secret number is 1
        bytes32 digest = keccak256("x");
        uint256 key = mulmod(addmod(s, n - uint256(digest) % n, n), power(r, n - 2, n), n);
        if (!ok) vm.expectRevert(T.BadSignature.selector);
        address got = this.recover(digest, 27, bytes32(r), bytes32(s));
        if (ok) assertEq(got, vm.addr(key));
    }

    function power(uint256 b, uint256 e, uint256 n) internal pure returns (uint256 r) {
        for (r = 1; e != 0; e >>= 1) {
            if (e & 1 == 1) r = mulmod(r, b, n);
            b = mulmod(b, b, n);
        }
    }

    function recover(bytes32 d, uint8 v, bytes32 r, bytes32 s) external pure returns (address) {
        return T.recover(d, v, r, s);
    }

    // --------------------------------------------------------------- custody

    /// The oracle gives a payout at most 1,000,000 gas. That has to be enough.
    function test_payoutFitsTheOraclesGas() public {
        sendOut(T.STEEM, bob, 10 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 2 * ONE, alice);
        confirmReturn(1, who(0, 1, 2));
        uint256 before = alice.balance;
        vm.prank(vals[0].signer);
        hub.payOut{gas: 1_000_000 - 21_000}(address(minter), 1);
        assertEq(alice.balance - before, 2 * ONE);
    }

    /// Custody holds nothing of a token from BNB, so it counts nothing as locked.
    function test_wrappedTokensAreNeverLocked() public {
        MockToken usdt = new MockToken("Tether USD", "USDT", 18);
        usdt.mint(alice, 100 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", 100 * ONE, 100 * ONE, ONE));
        vm.startPrank(alice);
        usdt.approve(address(vault), 100 * ONE);
        minter.depositTokens(id, 100 * ONE, alice);
        vm.stopPrank();
        confirmReturn(1, who(0, 1, 2));
        pay(1);
        outToken(id, alice, bob, 60 * ONE, 0);
        assertEq(custody.locked(id), 0);
    }

    // ------------------------------------------------------------------ fees

    function report(uint256 i, uint256 fee) internal {
        vm.prank(vals[i].signer);
        book.reportFee(fee);
    }

    function test_largestReport() public {
        vm.expectRevert(SvmBridgeFees.BadAmount.selector);
        report(0, uint256(T.MAX_AMOUNT) + 1);
        report(0, T.MAX_AMOUNT);
    }

    /// A report counts for a day and no longer.
    function test_oldReportsDontCount() public {
        for (uint256 i; i < 4; ++i) {
            report(i, ONE);
        }
        assertEq(book.messengerFee(), ONE);
        vm.warp(block.timestamp + 1 days + 1);
        report(0, 2 * ONE);
        report(1, 2 * ONE);
        assertEq(book.messengerFee(), ONE); // half of the weight isn't enough
        report(2, 3 * ONE);
        assertEq(book.messengerFee(), 2 * ONE);
        vm.warp(block.timestamp + 1 days);
        report(0, 3 * ONE); // the reports from 1 and 2 are exactly a day old and still count
        assertEq(book.messengerFee(), 3 * ONE);
    }

    /// What an account could claim: its own weight counts, not somebody else's.
    function test_claimableByWeight() public {
        apply_after(vote(T.SET_BRIDGE_FEE, A0, 100, who(0, 1, 2)));
        uint256 id = outSteem(alice, bob, 1_000 * ONE, 0); // 10 STEEM in fees, 2.5 for the validators
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        uint32[] memory a = new uint32[](1);
        assertEq(book.claimable(vals[1].op, a)[0], 25 * ONE / 10 / 4);
        assertEq(book.claimable(vals[TINY].op, a)[0], 25 * ONE / 10 / 10_000);
        assertEq(book.claimable(bob, a)[0], 0);
        assertEq(book.claimable(messenger, a)[0], 5 * ONE + 25 * ONE / 10 / 4);
    }

    function apply_after(uint256 n) internal {
        vm.warp(block.timestamp + 48 hours);
        apply_(n);
    }
}

/// The fee moves once exactly 6700 weight has reported.
contract MissingQuorumTest is BaseTest {
    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](5);
        (s[0], s[1], s[2], s[3], s[4]) = (3_700 * ONE, 2_999 * ONE, 2_000 * ONE, ONE, 1_300 * ONE);
    }

    function test_reportsFrom6700() public {
        for (uint256 i; i < 5; ++i) {
            if (i == 2 || i == 4) continue;
            assertEq(book.messengerFee(), 0);
            vm.prank(vals[i].signer);
            book.reportFee(ONE);
        }
        assertEq(book.messengerFee(), ONE);
    }
}
