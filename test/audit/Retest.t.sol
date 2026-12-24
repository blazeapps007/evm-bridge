// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Second look at the findings of 23 December 2026, on the upgradable contracts. Each test attacks a fix in a way the
/// first report didn't describe. Names start with the old finding. `open` in a name means the test shows a problem that is
/// still there: after a fix it has to be turned around.
contract RetestTest is BaseTest {
    address constant A0 = address(0);
    uint256 constant TINY = 4; // weight 1 of 10000

    function apply_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function applyExternal(uint256 n) external {
        apply_(n);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    /// Signatures made without the hub, as a thief would.
    function direct(uint256 nonce, uint8 kind, address target, uint256 value, uint256[] memory w)
        internal
        view
        returns (T.ValidatorSet memory set, T.Sig[] memory s)
    {
        set = activeSet();
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(nonce, kind, target, value)), w);
    }

    function directPause(uint256 nonce, address by, uint256[] memory w) internal {
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, T.PAUSE, A0, 0, w);
        vm.prank(by);
        minter.pause(nonce, set, s);
    }

    function signNext(uint256[] memory w) internal returns (bytes32 h) {
        h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < w.length; ++i) {
            T.Sig memory one = sign(vals[w[i]].signer, d);
            vm.prank(vals[w[i]].signer);
            hub.signSet(h, one);
        }
    }

    function confirmSet(bytes32 h, uint256[] memory w) internal {
        for (uint256 i; i < w.length; ++i) {
            vm.prank(vals[w[i]].signer);
            hub.confirmSetUpdate(h, messenger);
        }
    }

    function newKey(uint256 i, string memory name) internal {
        (address k, uint256 pk) = makeAddrAndKey(name);
        keyFor[k] = pk;
        (vals[i].signer, vals[i].key) = (k, pk);
        registerKey(i);
    }

    // -------------------------------------------------------------------- H-1

    /// Fees are a second way to send STEEM to a stranger's contract. It gets 100,000 gas there too.
    function test_H1_payeeThatBurnsGas() public {
        uint256 id = outSteem(alice, bob, 10 * ONE, 7 * ONE);
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        confirmDelivery(id, who(0, 1, 2));
        address burner = address(new Burner());
        vm.prank(messenger);
        book.setPayee(burner);
        uint256 g = gasleft();
        vm.expectRevert(SvmBridgeCustody.TransferFailed.selector);
        vm.prank(vals[1].signer);
        hub.claimFees(messenger, 0);
        assertLt(g - gasleft(), 700_000);
        vm.prank(messenger);
        book.setPayee(alice); // nothing is lost
        uint256 before = alice.balance;
        vm.prank(vals[1].signer);
        hub.claimFees(messenger, 0);
        assertEq(alice.balance - before, 7 * ONE);
    }

    /// The payer sends too little gas for the recipient, which notices and gives up at once, so enough is left to book the
    /// payout as refused. Only the check in `release` prevents that.
    function test_H1_payerCantMakeTheRecipientGiveUp() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        Careful r = new Careful();
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 2 * ONE, address(r));
        confirmReturn(1, who(0, 1, 2));
        bytes memory call_ = abi.encodeCall(hub.payOut, (address(minter), 1));
        uint256 snap = vm.snapshotState();
        for (uint256 g = 60_000; g < 500_000; g += 5_000) {
            vm.prank(vals[0].signer);
            (bool ok,) = address(hub).call{gas: g}(call_);
            if (ok) assertEq(custody.unclaimed(address(r)), 0, "paid, but the recipient had too little gas");
            vm.revertToState(snap);
        }
        pay(1);
        assertEq(address(r).balance, 2 * ONE);
    }

    /// The recipient uses its gas to call back in. Whatever it tries, it's paid once.
    function test_H1_recipientCallsBack() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        CallsBack r = new CallsBack(hub, custody, address(minter));
        vm.startPrank(bob);
        minter.returnTokens(T.STEEM, 2 * ONE, address(r));
        minter.returnTokens(T.STEEM, 3 * ONE, address(r));
        vm.stopPrank();
        confirmReturn(1, who(0, 1, 2));
        confirmReturn(2, who(0, 1, 2));
        pay(1);
        pay(2);
        assertEq(address(r).balance + custody.unclaimed(address(r)), 5 * ONE);
        assertEq(r.worked(), 0);
        backed();
    }

    // -------------------------------------------------------------------- H-2

    /// One validator uses every way to create something, for a month. Everything that matters still works.
    function test_H2_safetyFunctionsAfterTheJunk() public {
        MockToken junk = new MockToken("Junk", "JUNK", 18);
        for (uint256 day; day < 30; ++day) {
            vm.warp(vm.getBlockTimestamp() + 1 days);
            vm.startPrank(vals[TINY].signer);
            for (uint256 i; i < 10; ++i) {
                votes.propose(i % 2 == 0 ? T.SET_CAP : T.SET_MIN_USD, A0, 1 + day * 10 + i);
                hub.describeRpc("junk", string.concat("https://junk.example/", vm.toString(day * 10 + i)));
                tokens.describe(T.Token(LOCAL, address(junk), 18, "J", "J", ONE, ONE, 1));
            }
            vm.expectRevert(SvmBridgeVotes.TooMany.selector);
            hub.registerMessenger(); // the hub's own way to open a vote is counted too
            vm.stopPrank();
        }
        assertGt(votes.count(), 300);
        assertEq(tokens.listed().length, 3);
        assertEq(rpcs.list().length, 4);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(vm.getBlockTimestamp() + 1);
        upgradeRemote(address(vault), address(new BridgeVault()), who(0, 1, 2));
        upgradeLocal(address(votes), address(new SvmBridgeVotes()), who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
        sendOut(T.STEEM, bob, 10 * ONE);
    }

    /// FIXES.md: "pausing and unpausing are always possible". Not quite: an unpause for a pause that only BNB knows counts
    /// towards the ten proposals. Any other validator can still propose it.
    function test_H2_open_unpauseForBnbOnlyCountsAsAProposal() public {
        directPause(at(77), messenger, who(0, 1, 2));
        for (uint256 i; i < 10; ++i) {
            vm.prank(vals[1].signer);
            votes.propose(T.SET_CAP, A0, i);
        }
        vm.warp(block.timestamp + 1);
        uint256 last = minter.lastPause();
        vm.expectRevert(SvmBridgeVotes.TooMany.selector);
        vm.prank(vals[1].signer);
        votes.propose(T.UNPAUSE, A0, last);
        vm.prank(vals[2].signer);
        votes.propose(T.UNPAUSE, A0, last);
    }

    // -------------------------------------------------------------- H-3, M-1

    /// SteemVM is unpaused, but nobody carried the vote to BNB within 14 days. The same vote can't be repeated; pausing once
    /// more is the way out.
    function test_H3_unpauseCarriedTooLate() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        carry(p);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        apply_(u);
        vm.warp(block.timestamp + 13 days);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u);
        uint256 same = votes.pauseNonce();
        vm.expectRevert(SvmBridgeVotes.NotPaused.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.UNPAUSE, A0, same);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3)); // 9999: at once
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
    }

    /// Everything about the votes was replaced in the middle of a pause; the pause can still be lifted.
    function test_H3_votesUpgradedWhilePaused() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        upgradeLocal(address(votes), address(new SvmBridgeVotes()), who(0, 1, 2));
        upgradeLocal(address(hub), address(new SvmBridgeHub()), who(0, 1, 2));
        assertFalse(votes.isOpen(u));
        u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        apply_(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
    }

    /// A pause vote older than the pause that was lifted is dead at once, not only after its day. That can only happen with
    /// a pause SteemVM didn't know: it allows one open pause vote at a time.
    function test_M1_strayVoteOlderThanTheLiftedPause() public {
        uint256 stray = vote(T.PAUSE, A0, 0, who(TINY));
        vm.warp(block.timestamp + 10);
        directPause(at(900), messenger, who(0, 1, 2));
        vm.warp(block.timestamp + 10);
        carry(vote(T.UNPAUSE, A0, minter.lastPause(), who(0, 1, 2, 3)));
        assertFalse(votes.isOpen(stray));
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        assertGt(p, stray);
        carry(p);
        assertTrue(hub.paused() && minter.paused());
    }

    /// M-1 in another shape. Two unpause votes with different values both pass; the later one is lower and takes `lifted`
    /// back down. A pause vote from between them comes alive again: SteemVM pauses with it, BNB refuses it.
    function test_M1_open_liftedCanGoDown() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2))); // both sides know this one
        uint256 low = votes.pauseNonce();
        uint256 a = vote(T.UNPAUSE, A0, low, who(0)); // opened, not passed yet
        uint256 stray = vote(T.PAUSE, A0, 0, who(TINY));
        vm.warp(block.timestamp + 10);
        directPause(at(900), messenger, who(0, 1, 2)); // a pause only BNB knows
        vm.warp(block.timestamp + 10);
        uint256 high = minter.lastPause();
        uint256 b = vote(T.UNPAUSE, A0, high, who(0, 1, 2, 3));
        assertEq(votes.lifted(), high);
        assertFalse(votes.isOpen(stray)); // dead, as it should be
        apply_(b);
        carry(b);
        voteOpen(a, who(1, 2)); // the other one passes as well
        assertEq(votes.lifted(), low);
        assertTrue(votes.isOpen(stray)); // and the stray pause vote is back
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector); // it even keeps a new one from starting
        vm.prank(vals[0].signer);
        votes.propose(T.PAUSE, A0, 0);
        voteOpen(stray, who(0, 1, 2));
        assertTrue(hub.paused());
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(stray);
        assertFalse(minter.paused());
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2))); // voting once more works
        assertTrue(minter.paused());
    }

    // --------------------------------------------------------------- H-4, M-5

    /// The upgrade path instead of the set: a thief votes for its own code. Every bridge key can stop it for 48 hours, also
    /// when the thief emptied the messenger list and queued its code last.
    function test_H4_stolenKeysCantReplaceTheCodeAtOnce() public {
        address me = makeAddr("thief");
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(at(200), T.ADD_MESSENGER, me, 0, who(0, 1, 2));
        vm.prank(me);
        minter.addMessenger(at(200), me, set, s);
        (, s) = direct(at(201), T.REMOVE_MESSENGER, messenger, 0, who(0, 1, 2));
        vm.prank(me);
        minter.removeMessenger(at(201), messenger, set, s);
        address[2] memory target = [address(minter), address(vault)];
        for (uint256 i; i < 2; ++i) {
            address evil = i == 0 ? address(new EvilMinter()) : address(new EvilVault());
            vm.warp(block.timestamp + 1);
            uint256 nonce = at(300 + i);
            (, s) = direct(nonce, T.UPGRADE_REMOTE, target[i], uint160(evil), who(0, 1, 2));
            vm.prank(me);
            minter.queueUpgrade(nonce, target[i], evil, set, s);
            vm.warp(block.timestamp + 48 hours - 1);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(me);
            minter.applyUpgrade();
            carryBy(vote(T.PAUSE, A0, 0, who(0, 1, 2)), vals[3].signer);
            vm.warp(block.timestamp + 2);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(me);
            minter.applyUpgrade();
            vm.expectRevert(BridgeMinter.Expired.selector); // the same signatures are worth nothing now
            vm.prank(me);
            minter.queueUpgrade(nonce, target[i], evil, set, s);
        }
    }

    /// M-5: key rotation while paused is possible, but whoever holds the stolen keys can end it with one signed pause, every
    /// time: a pause deletes a waiting set, whoever made it. So stolen keys can't be replaced on BNB, and BNB stays shut.
    /// 67% of the keys are enough for that.
    function test_M5_open_thiefDeletesTheReplacementSet() public {
        address me = makeAddr("thief");
        (T.ValidatorSet memory cur, T.Sig[] memory s) = direct(at(200), T.ADD_MESSENGER, me, 0, who(0, 1, 2));
        vm.prank(me);
        minter.addMessenger(at(200), me, cur, s);
        Val[3] memory stolen = [vals[0], vals[1], vals[2]]; // the thief has copies of these three keys
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        for (uint256 i; i < 3; ++i) {
            newKey(i, string.concat("fresh", vm.toString(i))); // from here on vals[0..2] sign with new keys
        }
        vm.warp(block.timestamp + 24 hours);
        vm.prank(vals[0].op);
        hub.startSetUpdate();
        // The owners still have their old keys too, and sign the change with them.
        for (uint256 i; i < 3; ++i) {
            (vals[i].signer, stolen[i].signer) = (stolen[i].signer, vals[i].signer);
        }
        bytes32 h = signNext(who(0, 1, 2, 3));
        s = stored(cur, hub.setDigest(h));
        T.ValidatorSet memory next = setOf(h);
        uint256 rounds = 20;
        for (uint256 i; i < rounds; ++i) {
            vm.prank(messenger);
            minter.updateValidatorSet(next, cur, s); // signed by 9999, the most there can be
            vm.warp(block.timestamp + 5 hours);
            uint256 nonce = at(1000 + i);
            (, T.Sig[] memory p) = direct(nonce, T.PAUSE, A0, 0, who(0, 1, 2)); // with the stolen copies
            vm.prank(me);
            minter.pause(nonce, cur, p);
            vm.warp(block.timestamp + 1 hours);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(messenger);
            minter.applySet();
        }
        assertEq(minter.setHash(), T.setHash(cur)); // the stolen keys still count
        assertTrue(minter.paused());
    }

    /// The other half: the thief's own set has the same problem, so neither side gets through while both watch.
    function test_H4_thiefQueuesAgainWhilePaused() public {
        address me = makeAddr("thief");
        (T.ValidatorSet memory cur, T.Sig[] memory s) = direct(at(200), T.ADD_MESSENGER, me, 0, who(0, 1, 2));
        vm.prank(me);
        minter.addMessenger(at(200), me, cur, s);
        T.ValidatorSet memory mine = T.ValidatorSet(cur.nonce + 1, new address[](1), new uint16[](1));
        (mine.signers[0], mine.weights[0]) = (me, 10_000);
        s = bundle(cur, T.digest(minter.domainSeparator(), T.hashSetStruct(mine)), who(0, 1, 2));
        for (uint256 i; i < 5; ++i) {
            vm.prank(me);
            minter.updateValidatorSet(mine, cur, s);
            vm.warp(block.timestamp + 6 hours - 1);
            // Paused already, and one more pause is still possible.
            carryBy(vote(T.PAUSE, A0, 0, who(0, 1, 2)), vals[3].signer);
            vm.warp(block.timestamp + 1);
            vm.expectRevert(BridgeMinter.NotReady.selector);
            vm.prank(me);
            minter.applySet();
        }
        assertEq(minter.setHash(), T.setHash(cur));
    }

    // -------------------------------------------------------------------- M-2

    /// Somebody proposes exactly the same just before: nobody has to start over, that vote gets the signatures.
    function test_M2_sameProposalFirst() public {
        vm.prank(vals[TINY].signer);
        uint256 n = votes.propose(T.PAUSE, A0, 0);
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector);
        vm.prank(vals[0].signer);
        votes.propose(T.PAUSE, A0, 0);
        voteOpen(n, who(0, 1, 2));
        assertTrue(hub.paused());
    }

    // -------------------------------------------------------------------- M-6

    /// Oracles accept 50 points of difference to the state before or after the block. Someone who delegates just before
    /// startSetUpdate and takes it back just after it, in one block, makes a set that differs from both by more. No oracle
    /// signs it, and the next try is a day later. A messenger can do all three in one transaction (EIP-7702).
    function test_M6_open_sandwichedStake() public {
        for (uint256 day; day < 3; ++day) {
            vm.warp(block.timestamp + 24 hours);
            STAKING.set(vals[3].op, (2_000 + day) * ONE, 3); // a good reason for an update
            (, uint256[] memory beforeBlock) = sets.stakesNow();
            STAKING.set(vals[0].op, 2_600 * ONE, 3); // 1% of the stake
            vm.prank(messenger);
            hub.startSetUpdate();
            STAKING.set(vals[0].op, 2_500 * ONE, 3);
            (, uint256[] memory afterBlock) = sets.stakesNow();
            assertEq(keccak256(abi.encode(beforeBlock)), keccak256(abi.encode(afterBlock)));
            // What an oracle computes from either state.
            uint256 total;
            for (uint256 i; i < afterBlock.length; ++i) {
                total += afterBlock[i];
            }
            uint256 honest = 2_500 * ONE * 10_000 / total;
            uint256 made = sets.weightIn(sets.pendingHash(), vals[0].signer);
            assertGt(made - honest, 50 + 20); // over the tolerance, rounding aside
            vm.expectRevert(SvmBridgeHub.TooEarly.selector);
            vm.prank(messenger);
            hub.startSetUpdate();
        }
        assertEq(sets.getSet(sets.activeHash()).nonce, 1); // still the first set
    }

    // -------------------------------------------------------------------- M-7

    /// "None" is the largest number there is, so going back to it is a raise like any other.
    function test_M7_raiseToNoneIsCancelledToo() public {
        apply_(vote(T.SET_CAP, A0, 10_000 * ONE, who(0, 1, 2)));
        uint256 none = vote(T.SET_CAP, A0, T.MAX_AMOUNT, who(0, 1, 2));
        apply_(none);
        carry(none);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 72 hours);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        apply_(u);
        carry(u);
        assertEq(custody.capOf(0), 10_000 * ONE);
        vm.expectRevert(BridgeMinter.IsPaused.selector);
        vm.prank(messenger);
        minter.applySetting(N(none));
    }

    /// A pause ends raises and upgrades. The other votes that wait 48 hours go on, even while paused, and there's no vote
    /// that stops one: an RPC address, the bridge fee, the messenger's minimum balance.
    function test_M7_open_otherWaitingVotesSurviveAPause() public {
        bytes32 id = keccak256(abi.encode("evil", "https://evil.example"));
        vm.prank(vals[TINY].signer);
        hub.describeRpc("evil", "https://evil.example");
        uint256 rpc = vote(T.ADD_RPC, A0, uint256(id), who(0, 1, 2));
        uint256 fee = vote(T.SET_BRIDGE_FEE, A0, 100, who(0, 1, 2));
        uint256 min = vote(T.SET_MESSENGER_MIN_BALANCE, A0, T.MAX_AMOUNT, who(0, 1, 2));
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.expectRevert(SvmBridgeVotes.BadAction.selector); // can't be voted out before it's in
        vm.prank(vals[0].signer);
        votes.propose(T.REMOVE_RPC, A0, uint256(id));
        vm.warp(block.timestamp + 48 hours);
        apply_(rpc);
        apply_(fee);
        apply_(min);
        assertTrue(hub.paused());
        assertTrue(rpcs.get(id).active);
        assertEq(book.bridgeFeeBps(), 100);
        assertEq(hub.messengerMinBalance(), T.MAX_AMOUNT);
    }

    /// What a thief can leave behind. Votes for RPC addresses pass with the stolen keys before the pause. They outlive the
    /// pause and the new keys, and an honest messenger puts them into effect by itself, as the oracle does with every passed
    /// vote. Oracles then read BNB through providers the thief runs; two that agree are enough for them.
    function test_M7_open_lyingProvidersOutliveThePauseAndTheKeys() public {
        uint256[3] memory n;
        for (uint256 i; i < 3; ++i) {
            string memory name = string.concat("evil", vm.toString(i));
            string memory url = string.concat("https://", name, ".example");
            vm.prank(vals[0].signer);
            hub.describeRpc(name, url);
            n[i] = vote(T.ADD_RPC, A0, uint256(keccak256(abi.encode(name, url))), who(0, 1, 2));
        }
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        address[3] memory stolen;
        for (uint256 i; i < 3; ++i) {
            stolen[i] = vals[i].signer;
            newKey(i, string.concat("fresh", vm.toString(i)));
        }
        vm.warp(block.timestamp + 24 hours);
        vm.prank(messenger);
        hub.startSetUpdate();
        // The owners sign the change with their old keys, which they still have.
        bytes32 h = sets.pendingHash();
        bytes32 d = hub.setDigest(h);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory one = sign(stolen[i], d);
            vm.prank(stolen[i]);
            hub.signSet(h, one);
        }
        T.ValidatorSet memory cur = activeSet();
        installSet(setOf(h), cur, stored(cur, d));
        confirmSet(h, who(0, 1, 2));
        assertEq(sets.weightIn(sets.activeHash(), stolen[0]), 0); // the stolen keys are worth nothing now
        vm.warp(block.timestamp + 48 hours);
        assertTrue(hub.paused());
        for (uint256 i; i < 3; ++i) {
            vm.prank(messenger);
            hub.applyVote(n[i]);
        }
        assertEq(rpcs.list().length, 7);
        assertEq(rpcs.providersWithout(0), 6); // half of them are the thief's
    }

    // -------------------------------------------------------------------- M-8

    /// The first limit after "none" catches whatever is on its way, both ways, and a cap on BNB does so too.
    function test_M8_open_firstLimitHoldsWhatIsOnItsWay() public {
        MockToken big = new MockToken("Big", "BIG", 18);
        uint32 id = addToken(T.Token(LOCAL, address(big), 18, "Big", "BIG", T.MAX_AMOUNT, T.MAX_AMOUNT, 1));
        big.mint(alice, 10_000 * ONE);
        sendOut(id, bob, 4_000 * ONE);
        uint256 w = outToken(id, alice, bob, 5_000 * ONE, 0);
        signWithdrawal(w, who(0, 1, 2));
        uint256 snap = vm.snapshotState();
        carry(vote(T.SET_DAILY_LIMIT, T.assetTarget(id), 1_000 * ONE, who(0, 1, 2)));
        vm.warp(block.timestamp + 10 days);
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(w);
        vm.revertToState(snap);
        carry(vote(T.SET_CAP, T.assetTarget(id), 6_000 * ONE, who(0, 1, 2))); // more than exists, less than is on its way
        vm.expectRevert(BridgeMinter.CapExceeded.selector);
        this.deliverExternal(w);
    }

    // -------------------------------------------------------------------- M-9

    /// Numbers that nobody was given yet can be used up as well. Their future owners lose access to what they lock, also
    /// after the thief is long gone.
    function test_M9_open_futureNumbersCanBeUsedUp() public {
        T.ValidatorSet memory set = activeSet();
        for (uint256 id = 1; id <= 3; ++id) {
            T.Sig[] memory s = bundle(set, T.digest(minter.domainSeparator(), T.hashDeliver(id, 0, bob, 1)), who(0, 1, 2));
            vm.prank(messenger);
            minter.deliver(id, 0, bob, 1, set, s);
        }
        vm.warp(block.timestamp + 30 days);
        uint256 mine = outSteem(alice, alice, 1_000 * ONE, 0);
        signWithdrawal(mine, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.AlreadyDelivered.selector);
        this.deliverExternal(mine);
    }

    // ------------------------------------------------------------------- M-10

    /// The upgrade version of M-10: BridgeMinter takes any code that says it's a "minter". If that code can't upgrade itself,
    /// nothing on BNB can be repaired any more, the vault included. On SteemVM the gov address could; on BNB nobody can.
    function test_M10_open_faultyMinterCantBeReplaced() public {
        MockToken usdt = new MockToken("Tether USD", "USDT", 18);
        usdt.mint(alice, 1_000 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", 1_000 * ONE, 500 * ONE, ONE));
        vm.startPrank(alice);
        usdt.approve(address(vault), 1_000 * ONE);
        minter.depositTokens(id, 300 * ONE, bob);
        vm.stopPrank();
        upgradeRemote(address(minter), address(new EmptyMinter()), who(0, 1, 2));
        address good = address(new BridgeMinter());
        address[5] memory all_ = [GOV, address(hub), messenger, bscDeployer(), address(vault)];
        for (uint256 i; i < all_.length; ++i) {
            vm.startPrank(all_[i]);
            vm.expectRevert(BridgeProxy.NotUpgrader.selector);
            BridgeProxy(payable(address(minter))).upgradeCode(good);
            vm.expectRevert(BridgeProxy.NotUpgrader.selector);
            BridgeProxy(payable(address(vault))).upgradeCode(good);
            vm.stopPrank();
        }
        vm.expectRevert();
        minter.applyUpgrade();
        assertEq(usdt.balanceOf(address(vault)), 300 * ONE); // for ever
    }

    // ------------------------------------------------------------------- M-11

    /// A pause dated an hour ahead holds off newer pauses for that hour. It can't be chained further, and the set and the
    /// code a thief queues wait longer than that.
    function test_M11_pauseFromTheFuture() public {
        for (uint256 i; i < 40; ++i) {
            directPause(T.nonceAt(block.timestamp + 1 hours, i + 1), messenger, who(0, 1, 2));
        }
        uint256 nonce = T.nonceAt(block.timestamp + 1 hours + 1, 1);
        (T.ValidatorSet memory set, T.Sig[] memory s) = direct(nonce, T.PAUSE, A0, 0, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.Expired.selector);
        vm.prank(messenger);
        minter.pause(nonce, set, s);
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        this.carryExternal(p);
        vm.warp(block.timestamp + 1 hours + 1);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2, 3));
        apply_(u);
        carry(u);
        assertFalse(minter.paused());
    }

    // ------------------------------------------------------------------- M-14

    /// A set that waits on BNB survives an upgrade there, and both sides still end up with the same one.
    function test_M14_setWaitsThroughAnUpgrade() public {
        vm.warp(block.timestamp + 24 hours);
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new BridgeMinter())), who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 48 hours);
        STAKING.set(vals[4].op, 1_000 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        bytes32 h = signNext(who(0, 1, 2));
        T.ValidatorSet memory cur = activeSet();
        T.Sig[] memory s = stored(cur, hub.setDigest(h));
        vm.startPrank(messenger);
        minter.updateValidatorSet(setOf(h), cur, s);
        minter.applyUpgrade();
        vm.warp(block.timestamp + 6 hours);
        minter.applySet();
        vm.stopPrank();
        confirmSet(h, who(0, 1, 2));
        assertEq(minter.setHash(), h);
        assertEq(sets.activeHash(), h);
        uint256 id = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2, 3));
        deliver(id);
    }

    // --------------------------------------------------------------- L-2, L-6

    /// L-2: the pause and today's flow stay through an upgrade, because the storage does.
    function test_L2_upgradeKeepsPauseAndDailyWindow() public {
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(address(new BridgeMinter())), who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 48 hours);
        sendOut(T.STEEM, bob, 4_000 * ONE);
        vm.prank(messenger);
        minter.applyUpgrade();
        assertEq(minter.netMinted(0), int256(4_000 * ONE));
        uint256 id = outSteem(alice, bob, 2_000 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 1);
        upgradeRemote(address(minter), address(new BridgeMinter()), who(0, 1, 2));
        assertTrue(minter.paused());
    }

    // -------------------------------------------------------------------- L-9

    /// A stolen bridge key can't move its validator's share either, nor the treasury's, and can only pay them out.
    function test_L9_bridgeKeyAndTheSplit() public {
        vm.prank(vals[1].signer);
        book.setPayee(bob);
        assertEq(book.payeeOf(vals[1].op), vals[1].op);
        vm.expectRevert(SvmBridgeFees.OnlyTreasury.selector);
        vm.prank(vals[1].signer);
        book.setTreasury(bob);
    }

    // ------------------------------------------------------------------- L-12

    /// A signed set that was overtaken can't be activated later.
    function test_L12_overtakenSetStaysOut() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 1_000 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        bytes32 first = signNext(who(0, 1, 2));
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 2_000 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        bytes32 second = signNext(who(0, 1, 2));
        confirmSet(second, who(0, 1, 2));
        assertEq(sets.activeHash(), second);
        for (uint256 i; i < 4; ++i) {
            vm.prank(vals[i].signer);
            if (i == 3) vm.expectRevert(SvmBridgeSets.Unknown.selector);
            hub.confirmSetUpdate(first, messenger);
        }
        assertEq(sets.activeHash(), second);
    }

    // --------------------------------------------------------------- I-7, I-9

    /// I-7: a minimum above the daily limit closes a token for transfers out. The fixed minimum is checked against that when
    /// it's voted on; the dollar minimum and a later, lower limit aren't.
    function test_I7_open_minimumAboveTheLimit() public {
        apply_(vote(T.SET_DAILY_LIMIT, A0, ONE / 2, who(0, 1, 2)));
        assertGt(tokens.minimumOf(0), custody.dailyLimitOf(0));
        vm.expectRevert(SvmBridgeTokens.BadAmount.selector);
        vm.prank(alice);
        hub.bridgeOut{value: ONE}(0, bob, ONE, 0);
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeTokens.TooSmall.selector, ONE));
        vm.prank(alice);
        hub.bridgeOut{value: ONE / 2}(0, bob, ONE / 2, 0);
    }

    /// I-9: hub, custody and chain ID are checked at the start, the four delays aren't. With delays of zero the set a thief
    /// signs counts in the same block, and so does its code.
    function test_I9_open_delaysAreNotChecked() public {
        vm.chainId(REMOTE);
        uint256[4] memory none;
        (BridgeMinter m,) =
            newMinter(address(this), activeSet(), address(hub), address(custody), LOCAL, new T.Token[](0), none);
        assertEq(m.setDelay() + m.upgradeDelay() + m.raiseDelay() + m.unpauseDelay(), 0);
        address me = makeAddr("thief");
        T.ValidatorSet memory cur = activeSet();
        T.Sig[] memory s = bundle(cur, T.digest(m.domainSeparator(), T.hashAction(at(1), T.ADD_MESSENGER, me, 0)), who(0, 1, 2));
        T.ValidatorSet memory mine = T.ValidatorSet(cur.nonce + 1, new address[](1), new uint16[](1));
        (mine.signers[0], mine.weights[0]) = (me, 10_000);
        T.Sig[] memory s2 = bundle(cur, T.digest(m.domainSeparator(), T.hashSetStruct(mine)), who(0, 1, 2));
        vm.startPrank(me);
        m.addMessenger(at(1), me, cur, s);
        m.updateValidatorSet(mine, cur, s2);
        m.applySet();
        vm.stopPrank();
        assertEq(m.setHash(), T.setHash(mine));
        vm.chainId(LOCAL);
    }
}

/// L-7 again: what a set update costs with many validators. The stand-in for the staking precompile is cheaper than the
/// real one, so these are lower bounds.
abstract contract SetGas is BaseTest {
    function n() internal pure virtual returns (uint256);

    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](n());
        for (uint256 i; i < s.length; ++i) {
            s[i] = i < 3 ? 2600 * ONE : (2200 + i) * ONE / (s.length - 3);
        }
    }

    /// forge-config: default.isolate = true
    function test_L7_setUpdateGas() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[0].op, 3_000 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        uint256 gas = vm.lastCallGas().gasTotalUsed + 21_000;
        emit log_named_uint(string.concat("startSetUpdate with ", vm.toString(n()), " validators"), gas);
    }
}

contract SetGas13 is SetGas {
    function n() internal pure override returns (uint256) {
        return 13;
    }
}

contract SetGas70 is SetGas {
    function n() internal pure override returns (uint256) {
        return 70;
    }
}

contract SetGas100 is SetGas {
    function n() internal pure override returns (uint256) {
        return 100;
    }
}

contract Burner {
    receive() external payable {
        while (true) {}
    }
}

contract CallsBack {
    SvmBridgeHub immutable hub;
    SvmBridgeCustody immutable custody;
    address immutable minter;
    uint256 public worked;

    constructor(SvmBridgeHub h, SvmBridgeCustody c, address m) {
        (hub, custody, minter) = (h, c, m);
    }

    receive() external payable {
        (bool a,) = address(custody).call(abi.encodeCall(custody.claim, (address(this))));
        (bool b,) = address(hub).call(abi.encodeCall(hub.payOut, (minter, 1)));
        (bool c,) = address(hub).call(abi.encodeCall(hub.payOut, (minter, 2)));
        if (a || b || c) worked = 1;
    }
}

contract EvilMinter is BridgeMinter {}

contract EvilVault is BridgeVault {}

/// Says it's a minter and can do nothing.
contract EmptyMinter is Upgradable {
    function bridgePart() external pure override returns (bytes32) {
        return "minter";
    }
}

/// Needs 90,000 gas and checks that first.
contract Careful {
    receive() external payable {
        require(gasleft() > 90_000);
    }
}
