// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// ERC-20 that calls back into the bridge while it's being moved.
contract ReenteringToken is ERC20 {
    address target;
    bytes data;
    bool public tried;
    bytes public answer;

    constructor() ERC20("Re", "RE") {}

    function mint(address to, uint256 v) external {
        _mint(to, v);
    }

    function arm(address t, bytes memory d) external {
        (target, data) = (t, d);
        (tried, answer) = (false, "");
    }

    function _update(address from, address to, uint256 v) internal override {
        super._update(from, to, v);
        if (target == address(0) || tried) return;
        tried = true;
        (bool ok, bytes memory out) = target.call(data);
        require(!ok, "got back in");
        answer = out;
    }
}

/// Behaviour the 89 existing tests don't check. Each test kills at least one mutant that survived them.
contract MissingMinterTest is BaseTest {
    address constant A0 = address(0);
    bytes4 constant REENTRANT = bytes4(keccak256("ReentrancyGuardReentrantCall()"));

    /// Signs any action straight for the minter, without the hub, as the hub would refuse some of these.
    function act(uint256 nonce, uint8 kind, address target, uint256 value)
        internal
        view
        returns (T.ValidatorSet memory set, T.Sig[] memory s)
    {
        set = activeSet();
        s = bundle(set, T.digest(minter.domainSeparator(), T.hashAction(nonce, kind, target, value)), who(0, 1, 2));
    }

    function pairSet(address a, address b, uint16 x, uint16 y) internal pure returns (T.ValidatorSet memory n) {
        (n.nonce, n.signers, n.weights) = (2, new address[](2), new uint16[](2));
        (n.signers[0], n.signers[1], n.weights[0], n.weights[1]) = (a, b, x, y);
    }

    function setSigs(T.ValidatorSet memory next) internal view returns (T.ValidatorSet memory cur, T.Sig[] memory s) {
        cur = activeSet();
        s = bundle(cur, T.digest(minter.domainSeparator(), T.hashSetStruct(next)), who(0, 1, 2));
    }

    function refused(T.ValidatorSet memory next) internal {
        (T.ValidatorSet memory cur, T.Sig[] memory s) = setSigs(next);
        vm.expectRevert(BridgeMinter.BadSet.selector);
        vm.prank(relayer);
        minter.updateValidatorSet(next, cur, s);
        T.Token[] memory none = new T.Token[](0);
        vm.expectRevert(BridgeMinter.BadSet.selector);
        new BridgeMinter(next, A0, A0, LOCAL, A0, none, [uint256(1), 1, 1]);
    }

    // ---- the set

    function test_malformedSetsRefusedEvenIfSigned() public {
        address a = address(0xA);
        address b = address(0xB);
        refused(pairSet(b, a, 5_000, 5_000)); // order
        refused(pairSet(a, a, 5_000, 5_000)); // twice the same
        refused(pairSet(A0, a, 5_000, 5_000)); // zero address
        refused(pairSet(a, b, 0, 10_000)); // no weight
        refused(pairSet(a, b, 5_000, 4_999));
        refused(pairSet(a, b, 5_000, 5_001));
        T.ValidatorSet memory n = pairSet(a, b, 5_000, 5_000);
        n.weights = new uint16[](1);
        n.weights[0] = 10_000;
        refused(n);
        n.weights = new uint16[](3);
        (n.weights[0], n.weights[1]) = (5_000, 5_000);
        refused(n);
        (n.signers, n.weights) = (new address[](0), new uint16[](0));
        refused(n);
    }

    function test_setNumbersFollowEachOther() public {
        T.ValidatorSet memory n = pairSet(address(0xA), address(0xB), 5_000, 5_000);
        for (uint64 i; i < 4; ++i) {
            if (i == 2) continue;
            n.nonce = i;
            (T.ValidatorSet memory c, T.Sig[] memory g) = setSigs(n);
            vm.expectRevert(BridgeMinter.StaleNonce.selector);
            vm.prank(relayer);
            minter.updateValidatorSet(n, c, g);
        }
        n.nonce = 2;
        (T.ValidatorSet memory cur, T.Sig[] memory s) = setSigs(n);
        vm.roll(777_777);
        vm.prank(relayer);
        minter.updateValidatorSet(n, cur, s);
        assertEq(minter.setNonce(), 2);
        assertEq(minter.setBlock(), 777_777);
        assertEq(minter.setCarrier(), relayer);
        assertEq(minter.setHash(), T.setHash(n));
        BridgeMinter.Snapshot memory v = minter.snapshot(1, 0, 10, new uint256[](0));
        assertEq(v.setBlock, 777_777);
        assertEq(v.setCarrier, relayer);
        assertEq(v.setNonce, 2);
    }

    function test_startBlockAndSnapshotFlags() public {
        assertEq(minter.setBlock(), 700_000);
        BridgeMinter.Snapshot memory v = minter.snapshot(1, 0, 10, new uint256[](0));
        assertFalse(v.paused);
        assertEq(v.migratedTo, A0);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        assertTrue(minter.snapshot(1, 0, 10, new uint256[](0)).paused);
        BridgeMinter next = replace(minter);
        carry(vote(T.MIGRATE, address(next), 0, who(0, 1, 2)));
        uint256 n = hub.actionCount();
        vm.warp(block.timestamp + 7 days);
        vm.prank(relayer);
        minter.applySetting(n);
        assertEq(minter.snapshot(1, 0, 10, new uint256[](0)).migratedTo, address(next));
        assertEq(next.snapshot(1, 0, 10, new uint256[](0)).previous, address(minter));
        assertEq(next.setNonce(), 1);
    }

    function replace(BridgeMinter old) internal returns (BridgeMinter) {
        T.ValidatorSet memory none;
        return new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(old), new T.Token[](0), [uint256(48 hours), 48 hours, 7 days]
        );
    }

    /// A replacement gets its list and set from the old contract only.
    function test_replacementTakesNoListOrSet() public {
        T.ValidatorSet memory none;
        T.ValidatorSet memory set = activeSet();
        T.Token[] memory empty = new T.Token[](0);
        T.Token[] memory first = firstTokens();
        uint256[3] memory d = [uint256(1), 1, 1];
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(set, A0, A0, LOCAL, address(minter), empty, d);
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        new BridgeMinter(none, A0, A0, LOCAL, address(minter), first, d);
    }

    // ---- limits

    /// The cap holds at the mint too, whatever SteemVM locked.
    function test_mintStopsAtTheCap() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        carry(vote(T.SET_CAP, A0, 150 * ONE, who(0, 1, 2)));
        uint256 id = outSteem(alice, bob, 51 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.expectRevert(BridgeMinter.CapExceeded.selector);
        vm.prank(relayer);
        minter.deliver(id, T.STEEM, bob, 51 * ONE, set, s);
        id = outSteem(alice, bob, 50 * ONE, 0); // exactly the cap
        signWithdrawal(id, who(0, 1, 2));
        deliver(id);
        assertEq(wSTEEM.totalSupply(), 150 * ONE);
    }

    function test_sameValueIsNoRaise() public {
        uint256 lim = minter.assetInfo(T.STEEM).dailyLimit;
        uint256 c = minter.assetInfo(T.STEEM).cap;
        uint256 a = vote(T.SET_CAP, A0, c, who(0, 1, 2));
        carry(a);
        uint256 b = vote(T.SET_DAILY_LIMIT, A0, lim, who(0, 1, 2));
        carry(b);
        (,,, uint64 ready,) = minter.queued(a);
        assertEq(ready, 0);
        (,,, ready,) = minter.queued(b);
        assertEq(ready, 0);
    }

    /// A minimum above the cap isn't a raise either: it applies at once.
    function test_minimumNeverWaits() public {
        uint256 v = minter.assetInfo(T.STEEM).cap + 1;
        carry(vote(T.SET_MIN_AMOUNT, A0, v, who(0, 1, 2)));
        assertEq(minter.assetInfo(T.STEEM).minAmount, v);
    }

    function test_zeroNeverCounts() public {
        carry(vote(T.SET_MIN_AMOUNT, A0, 0, who(0, 1, 2)));
        vm.expectRevert(BridgeMinter.BadAmount.selector);
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 0, alice);
    }

    function test_unknownAsset() public {
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        minter.tokenOf(9);
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.SET_CAP, address(9), 1);
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        vm.prank(relayer);
        minter.queueSetting(50, T.SET_CAP, address(9), 1, set, s);
        // 2^32 isn't asset 0
        address big = address(uint160(1) << 32);
        (set, s) = act(50, T.SET_CAP, big, 1);
        vm.expectRevert(BridgeMinter.BadAsset.selector);
        vm.prank(relayer);
        minter.queueSetting(50, T.SET_CAP, big, 1, set, s);
    }

    /// Settings of another kind can't come in through queueSetting, even fully signed.
    function test_onlySettingsInQueueSetting() public {
        uint8[8] memory kinds = [T.PAUSE, T.UNPAUSE, T.ADD_RELAYER, T.REMOVE_RELAYER, T.MIGRATE, T.ADD_TOKEN, uint8(0), T.ADD_RPC];
        for (uint256 i; i < kinds.length; ++i) {
            (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, kinds[i], A0, 1);
            vm.expectRevert(BridgeMinter.BadKind.selector);
            vm.prank(relayer);
            minter.queueSetting(50, kinds[i], A0, 1, set, s);
        }
        assertTrue(minter.assetInfo(T.STEEM).open);
    }

    // ---- action numbers

    function test_nonceWindowIsExactly256() public {
        uint256 h = minter.highestNonce();
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(h + 257, T.PAUSE, A0, 0);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        vm.prank(relayer);
        minter.pause(h + 257, set, s);
        (set, s) = act(h + 256, T.PAUSE, A0, 0);
        vm.prank(relayer);
        minter.pause(h + 256, set, s);
        assertEq(minter.highestNonce(), h + 256);
    }

    function test_appliedOnlyOnce() public {
        uint256 n = vote(T.SET_CAP, A0, 50_000 * ONE, who(0, 1, 2));
        carry(n);
        vm.warp(block.timestamp + 48 hours);
        vm.startPrank(relayer);
        minter.applySetting(n);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        minter.applySetting(n);
        vm.stopPrank();
    }

    function test_unpauseOnlyWhenPaused() public {
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.UNPAUSE, A0, 0);
        vm.expectRevert(BridgeMinter.NotPaused.selector);
        vm.prank(relayer);
        minter.unpause(50, set, s);
    }

    function test_migrateNeedsAnotherContract() public {
        address[2] memory bad = [bob, address(minter)];
        for (uint256 i; i < 2; ++i) {
            (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.MIGRATE, bad[i], 0);
            vm.expectRevert(BridgeMinter.BadTarget.selector);
            vm.prank(relayer);
            minter.migrate(50, bad[i], set, s);
        }
    }

    // ---- relayer list

    /// A listed relayer can't throw out another one without signatures.
    function test_removeRelayerNeedsSignatures() public {
        joinRelayer(1);
        T.ValidatorSet memory set = activeSet();
        vm.expectRevert(abi.encodeWithSelector(BridgeMinter.NotEnoughWeight.selector, 0, 7_500));
        vm.prank(relayer);
        minter.removeRelayer(50, vals[1].op, set, new T.Sig[](0));
        assertTrue(minter.isRelayer(vals[1].op));
    }

    function test_removingFromTheMiddleKeepsTheOthers() public {
        joinRelayer(1);
        joinRelayer(2);
        joinRelayer(3);
        // Remove the second, then the one that moved into its place, then the rest.
        uint256[4] memory order = [uint256(1), 3, 2, 0];
        for (uint256 i; i < 4; ++i) {
            uint256 nonce = 50 + i;
            address r = vals[order[i]].op;
            (T.ValidatorSet memory set, T.Sig[] memory s) = act(nonce, T.REMOVE_RELAYER, r, 0);
            vm.prank(relayer);
            minter.removeRelayer(nonce, r, set, s);
            assertFalse(minter.isRelayer(r));
            address[] memory left = minter.relayers();
            assertEq(left.length, 3 - i);
            for (uint256 k = i + 1; k < 4; ++k) {
                bool found;
                for (uint256 j; j < left.length; ++j) {
                    if (left[j] == vals[order[k]].op) found = true;
                }
                assertTrue(found && minter.isRelayer(vals[order[k]].op), "somebody else was lost");
            }
        }
    }

    function test_zeroRelayerRefused() public {
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.ADD_RELAYER, A0, 0);
        vm.expectRevert(BridgeMinter.BadTarget.selector);
        vm.prank(relayer);
        minter.addRelayer(50, A0, set, s);
    }

    // ---- token list

    function addRaw(uint32 asset, T.Token memory t, bytes4 err) internal {
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.ADD_TOKEN, T.assetTarget(asset), uint256(T.tokenHash(t)));
        vm.chainId(REMOTE);
        vm.expectRevert(err);
        vm.prank(relayer);
        minter.addToken(50, asset, t, set, s);
        vm.chainId(LOCAL);
    }

    /// The minter refuses these by itself, even signed and even if the hub let them through.
    function test_addTokenChecksOnBNB() public {
        MockToken x = new MockToken("X", "X", 18);
        addRaw(0, T.Token(REMOTE, address(x), 18, "X", "X", 1, 1, 1), BridgeMinter.BadAsset.selector); // number in use
        addRaw(7, T.Token(1, address(x), 18, "X", "X", 1, 1, 1), BridgeMinter.BadAsset.selector); // a third chain
        addRaw(7, T.Token(LOCAL, address(sbd), 18, "Y", "Y", 1, 1, 1), BridgeMinter.BadAsset.selector); // SBD again
        addRaw(7, T.Token(REMOTE, address(wSTEEM), 18, "Y", "Y", 1, 1, 1), BridgeMinter.BadAsset.selector);
        addRaw(7, T.Token(REMOTE, bob, 18, "Y", "Y", 1, 1, 1), BridgeMinter.BadAsset.selector); // no contract
    }

    // ---- paging

    function test_paging() public {
        sendOut(T.STEEM, bob, 10 * ONE);
        sendOut(T.STEEM, bob, 11 * ONE);
        sendOut(T.STEEM, bob, 12 * ONE);
        vm.startPrank(bob);
        for (uint256 i = 1; i <= 3; ++i) {
            minter.returnTokens(T.STEEM, i * ONE, alice);
        }
        vm.stopPrank();
        BridgeMinter.Return[] memory r = minter.returnsFrom(2, 10);
        assertEq(r.length, 2);
        assertEq(r[0].amount, 2 * ONE);
        assertEq(r[1].amount, 3 * ONE);
        r = minter.returnsFrom(0, 2); // 0 means from the start
        assertEq(r.length, 2);
        assertEq(r[0].amount, ONE);
        assertEq(minter.returnsFrom(4, 10).length, 0);
        assertEq(minter.returnsFrom(99, 10).length, 0);
        BridgeMinter.Delivery[] memory d = minter.deliveriesFrom(1, 1);
        assertEq(d.length, 1);
        assertEq(d[0].amount, 11 * ONE);
        assertEq(minter.deliveriesFrom(3, 1).length, 0);
        assertEq(minter.deliveriesFrom(9, 1).length, 0);
        assertEq(minter.deliveriesFrom(0, 99).length, 3);
    }

    // ---- reentrancy

    /// A listed token that calls back can't get into the minter or the vault a second time.
    function test_tokenCantReenter() public {
        ReenteringToken x = new ReenteringToken();
        x.mint(alice, 1_000 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(x), 18, "Re", "RE", 1_000 * ONE, 500 * ONE, 1));
        vm.prank(alice);
        x.approve(address(vault), type(uint256).max);
        bytes[2] memory again = [
            abi.encodeCall(minter.depositTokens, (id, ONE, bob)), abi.encodeCall(minter.returnTokens, (T.STEEM, ONE, bob))
        ];
        for (uint256 i; i < 2; ++i) {
            x.arm(address(minter), again[i]);
            vm.prank(alice);
            minter.depositTokens(id, 10 * ONE, alice);
            assertEq(bytes4(x.answer()), REENTRANT);
        }
        confirmReturn(1, who(0, 1, 2));
        pay(1);
        uint256 w = outToken(id, alice, bob, 5 * ONE, 0);
        signWithdrawal(w, who(0, 1, 2));
        x.arm(address(minter), again[0]);
        deliver(w);
        assertEq(bytes4(x.answer()), REENTRANT);
        assertEq(x.balanceOf(address(vault)), vault.locked(address(x)));
    }

    function test_vaultControllerMustBeAContract() public {
        vm.expectRevert(BridgeVault.BadController.selector);
        vm.prank(address(minter));
        vault.setController(bob);
    }

    // ---- signatures

    /// A signature by a validator outside the array bounds, and one index too far, are refused before any lookup.
    function test_indexPastTheEnd() public {
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = new T.Sig[](1);
        s[0] = sign(vals[0].signer, bytes32(uint256(1)));
        s[0].index = uint16(set.signers.length);
        vm.expectRevert(BridgeMinter.BadSignatureOrder.selector);
        vm.prank(relayer);
        minter.pause(50, set, s);
    }

    /// Signatures after the threshold aren't read, so junk behind a full bundle doesn't matter.
    function test_extraSignaturesAreIgnored() public {
        (T.ValidatorSet memory set, T.Sig[] memory s) = act(50, T.SET_CAP, A0, 5 * ONE);
        T.Sig[] memory more = new T.Sig[](s.length + 1);
        for (uint256 i; i < s.length; ++i) {
            more[i] = s[i];
        }
        vm.prank(relayer);
        minter.queueSetting(50, T.SET_CAP, A0, 5 * ONE, set, more);
        assertEq(minter.assetInfo(T.STEEM).cap, 5 * ONE);
    }
}
