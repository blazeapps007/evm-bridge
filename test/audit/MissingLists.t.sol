// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Answers with whatever operator address text it's told to.
contract OddStaking {
    string text;

    function set(string memory t) external {
        text = t;
    }

    function validators(string memory, IStaking.PageRequest calldata)
        external
        view
        returns (IStaking.Validator[] memory out, IStaking.PageResponse memory page)
    {
        out = new IStaking.Validator[](1);
        (out[0].operatorAddress, out[0].tokens, out[0].status) = (text, 1, 3);
        page.total = 1;
    }
}

contract RecoverHarness {
    function recover(bytes32 d, uint8 v, bytes32 r, bytes32 s) external pure returns (address) {
        return T.recover(d, v, r, s);
    }
}

/// Validator sets, token list and RPC list: what the 89 existing tests don't check. Each test kills at least one mutant.
contract MissingListsTest is BaseTest {
    address constant A0 = address(0);

    function as_(uint256 i) internal {
        vm.prank(vals[i].signer);
    }

    // ---- validator sets

    function test_setDataIsComplete() public {
        SvmBridgeSets.SetData memory d = sets.getSet(sets.activeHash());
        assertEq(d.nonce, setNo(1));
        assertEq(d.height, block.number);
        assertEq(d.createdAt, 1_800_000_000);
        assertEq(sets.activatedAt(), 1_800_000_000);
        assertEq(sets.lastChange(), 1_800_000_000);
        assertEq(sets.pendingHash(), 0);
        assertEq(sets.nonceOf(sets.activeHash()), setNo(1));
        for (uint256 i; i < d.signers.length; ++i) {
            assertEq(sets.operatorOf(d.signers[i]), d.operators[i]);
            assertEq(sets.keyOf(d.operators[i]), d.signers[i]);
            assertEq(sets.weightIn(sets.activeHash(), d.signers[i]), d.weights[i]);
            assertTrue(sets.canSign(d.signers[i]));
        }
        assertFalse(sets.canSign(bob));
        address[] memory two = new address[](2);
        (two[0], two[1]) = (vals[0].signer, vals[4].signer);
        assertEq(sets.count(sets.activeHash(), two), 2_501);
        assertTrue(sets.bonded(vals[0].op));
        STAKING.jail(vals[0].op);
        assertFalse(sets.bonded(vals[0].op));
        STAKING.set(vals[1].op, 1, 2);
        assertFalse(sets.bonded(vals[1].op));
        // The time of the last change is the start of a proposal too.
        vm.warp(block.timestamp + 48 hours);
        as_(0);
        hub.startSetUpdate();
        assertEq(sets.lastChange(), block.timestamp);
        d = sets.getSet(sets.pendingHash());
        assertEq(d.nonce, setNo(2));
    }

    function test_pendingOnlyMembersCanSignToo() public {
        vm.warp(block.timestamp + 24 hours);
        addValidator("joins", 5_000 * ONE);
        registerKey(5);
        assertFalse(sets.canSign(vals[5].signer));
        as_(0);
        hub.startSetUpdate();
        assertTrue(sets.canSign(vals[5].signer));
        (, uint16 w) = sets.activeWeight(vals[5].signer);
        assertEq(w, 0); // but don't vote yet
    }

    /// A weight that moved by 50 points is no reason for an update; 51 is.
    function test_toleranceIsExactly50() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[0].op, 2_550 * ONE, 3);
        STAKING.set(vals[1].op, 2_450 * ONE, 3);
        assertFalse(sets.updateNeeded());
        STAKING.set(vals[0].op, 2_551 * ONE, 3);
        STAKING.set(vals[1].op, 2_449 * ONE, 3);
        assertTrue(sets.updateNeeded());
        STAKING.set(vals[0].op, 2_449 * ONE, 3); // the other direction
        STAKING.set(vals[1].op, 2_551 * ONE, 3);
        assertTrue(sets.updateNeeded());
    }

    /// Same number of members, one of them new.
    function test_swappedMemberIsAChange() public {
        vm.warp(block.timestamp + 24 hours);
        STAKING.set(vals[4].op, 0, 1);
        addValidator("swap", 1 * ONE);
        assertTrue(sets.updateNeeded());
    }

    function test_noUpdateBeforeTheStart() public {
        deployAll();
        assertFalse(sets.updateNeeded());
        vm.expectRevert(SvmBridgeHub.NotStarted.selector);
        as_(0);
        hub.startSetUpdate();
    }

    function test_whoCountsInTheStake() public {
        addValidator("empty", 0); // bonded without tokens
        (address[] memory ops, uint256[] memory stakes) = sets.stakesNow();
        assertEq(ops.length, 5); // each active member once
        assertEq(stakes.length, 5);
        STAKING.set(vals[3].op, 2_499 * ONE, 1); // left, not jailed
        (ops,) = sets.stakesNow();
        assertEq(ops.length, 4);
        STAKING.jail(vals[1].op); // jailed a moment ago
        (ops, stakes) = sets.stakesNow();
        assertEq(ops.length, 4);
        assertEq(ops[3], vals[1].op);
        assertEq(stakes[3], 2_500 * ONE);
        vm.roll(block.number + 14_399);
        (ops,) = sets.stakesNow();
        assertEq(ops.length, 4);
        vm.roll(block.number + 1); // exactly the grace period
        (ops,) = sets.stakesNow();
        assertEq(ops.length, 3);
        STAKING.jail(vals[2].op);
        vm.store(address(STAKING), keccak256(abi.encode(vals[2].op, uint256(1))), 0); // slashed to nothing
        assertEq(STAKING.tokens(vals[2].op), 0);
        (ops,) = sets.stakesNow();
        assertEq(ops.length, 2);
    }

    function test_oddOperatorTextRefused() public {
        OddStaking odd = new OddStaking();
        vm.etch(address(STAKING), address(odd).code);
        vm.store(address(STAKING), 0, 0);
        OddStaking o = OddStaking(address(STAKING));
        deployAll(); // no active set, so only the list above is read
        string[4] memory bad = [
            "0x1111111111111111111111111111111111111111aa",
            "0x111111111111111111111111111111111111111",
            "0x111111111111111111111111111111111111111g",
            "0x111111111111111111111111111111111111111/"
        ];
        for (uint256 i; i < 4; ++i) {
            o.set(bad[i]);
            vm.expectRevert(SvmBridgeSets.BadKey.selector);
            sets.stakesNow();
        }
        o.set("0x1111111111111111111111111111111111111:11");
        vm.expectRevert(SvmBridgeSets.BadKey.selector);
        sets.stakesNow();
        o.set("0x@111111111111111111111111111111111111111");
        vm.expectRevert(SvmBridgeSets.BadKey.selector);
        sets.stakesNow();
        o.set("0x`111111111111111111111111111111111111111");
        vm.expectRevert(SvmBridgeSets.BadKey.selector);
        sets.stakesNow();
        o.set("0xG111111111111111111111111111111111111111");
        vm.expectRevert(SvmBridgeSets.BadKey.selector);
        sets.stakesNow();
        o.set("0x0123456789abcdefABCDEF9900aAfF1122334455");
        (address[] memory ops,) = sets.stakesNow();
        assertEq(ops[0], address(0x000123456789abcdefABCDEF9900aAfF1122334455));
    }

    /// An operator may use its own address as bridge key, and register the same key again.
    function test_ownAddressAsKey() public {
        (address op, uint256 k) = (vals[1].op, vals[1].opKey);
        for (uint256 i; i < 2; ++i) {
            bytes32 h = keccak256(abi.encode(T.REGISTER_TYPEHASH, op, op, sets.keyNonce(op)));
            (uint8 v, bytes32 r, bytes32 s) = vm.sign(k, T.digest(sets.domainSeparator(), h));
            vm.prank(op);
            sets.registerBridgeKey(op, v, r, s);
        }
        assertEq(sets.keyOf(op), op);
        assertEq(sets.operatorOfKey(op), op);
        // After moving on from its own address it is still listed once, under the new key.
        registerKey(1);
        vm.warp(block.timestamp + 48 hours);
        assertFalse(sets.updateNeeded());
    }

    /// The placeholder for a validator whose address is someone's key keeps its weight in the total.
    function test_placeholderKeepsTheWeightCounted() public {
        vm.warp(block.timestamp + 24 hours);
        address clash = vals[1].signer;
        STAKING.set(clash, 10_000 * ONE, 3);
        as_(0);
        hub.startSetUpdate();
        bytes32 h = sets.pendingHash();
        address ghost = address(uint160(uint256(keccak256(abi.encode(clash)))));
        assertApproxEqAbs(sets.weightIn(h, ghost), 5_000, 1);
        assertEq(sets.weightIn(h, clash), 1_250); // val1's own weight
        SvmBridgeSets.SetData memory d = sets.getSet(h);
        for (uint256 i; i < d.signers.length; ++i) {
            if (d.signers[i] == ghost) assertEq(d.operators[i], clash);
        }
    }

    // ---- token list

    function describeFails(T.Token memory t) internal {
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        as_(0);
        tokens.describe(t);
    }

    function remote() internal returns (T.Token memory) {
        return T.Token(REMOTE, address(new MockToken("R", "R", 18)), 18, "R", "R", 100, 10, 1);
    }

    function text(uint256 n) internal pure returns (string memory) {
        bytes memory b = new bytes(n);
        for (uint256 i; i < n; ++i) {
            b[i] = "a";
        }
        return string(b);
    }

    function test_descriptionLimits() public {
        T.Token memory t = remote();
        t.name = "";
        describeFails(t);
        t.name = text(65);
        describeFails(t);
        t = remote();
        t.symbol = text(17);
        describeFails(t);
        t = remote();
        t.decimals = 19;
        describeFails(t);
        t = remote();
        t.cap = uint256(type(uint128).max) + 1;
        describeFails(t);
        t = remote();
        t.minAmount = 11;
        describeFails(t);
        t = remote();
        (t.chainId, t.token) = (LOCAL, A0); // STEEM again
        describeFails(t);
        // The largest of everything is fine.
        t = remote();
        (t.name, t.symbol, t.cap) = (text(64), text(16), type(uint128).max);
        (t.dailyLimit, t.minAmount) = (t.cap, t.cap);
        as_(0);
        uint32 id = tokens.describe(t);
        assertEq(id, 3);
        assertEq(tokens.count(), 4);
        assertFalse(tokens.isListed(id));
        assertFalse(tokens.isListed(4));
    }

    function test_canList() public {
        T.Token memory t = remote();
        as_(0);
        uint32 a = tokens.describe(t);
        as_(0);
        uint32 b = tokens.describe(t);
        bytes32 h = T.tokenHash(t);
        assertTrue(tokens.canList(a, h) && tokens.canList(b, h));
        assertFalse(tokens.canList(a, bytes32(uint256(h) ^ 1)));
        assertFalse(tokens.canList(b + 1, h));
        assertFalse(tokens.canList(0, T.tokenHash(firstTokens()[0])));
        vm.prank(address(hub));
        tokens.list(a);
        assertFalse(tokens.canList(a, h) || tokens.canList(b, h));
        vm.startPrank(address(hub));
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        tokens.list(a);
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        tokens.list(b);
        vm.stopPrank();
        assertEq(WrappedToken(tokens.token(a).svmToken).minter(), address(custody));
        assertEq(tokens.token(a).minAmount, 1);
        assertEq(tokens.token(a).remoteToken, t.token);
        assertTrue(tokens.isOpen(a));
        t.name = "Again";
        describeFails(t); // whatever it's called now
    }

    /// Every field of the first list is compared with custody.
    function test_firstListFieldByField() public {
        for (uint256 i; i < 4; ++i) {
            T.Token[] memory t = firstTokens();
            if (i == 0) t[1].chainId = REMOTE;
            if (i == 1) t[1].token = address(sherpa);
            if (i == 2) t[1].cap += 1;
            if (i == 3) t[1].dailyLimit -= 1;
            vm.expectRevert(SvmBridgeTokens.BadToken.selector);
            this.newTokens(address(hub), custody, address(vault), t);
        }
    }

    function test_amountEdges() public {
        vm.startPrank(alice);
        hub.bridgeOut{value: ONE}(T.STEEM, bob, ONE, 0); // the minimum
        hub.bridgeOut{value: 5_000 * ONE}(T.STEEM, bob, 5_000 * ONE, 0); // the daily limit
        vm.stopPrank();
        vm.prank(address(hub));
        tokens.setMinAmount(T.STEEM, 0);
        vm.expectRevert(SvmBridgeTokens.BadAmount.selector);
        vm.prank(alice);
        hub.bridgeOut(T.STEEM, bob, 0, 0);
    }

    // ---- RPC list

    function rpcFails(string memory p, string memory u) internal {
        vm.expectRevert(SvmBridgeRpcs.BadRpc.selector);
        as_(0);
        hub.describeRpc(p, u);
    }

    function test_rpcEntryLimits() public {
        rpcFails("", "https://ok.example");
        rpcFails(text(33), "https://ok.example");
        rpcFails("p", "https://abc"); // 11
        rpcFails("p", string.concat("https://", text(121)));
        rpcFails("p", "http://a.example.org");
        rpcFails("p", "HTTPS://a.example.org");
        as_(0);
        hub.describeRpc(text(32), "https://abcd");
        as_(0);
        bytes32 id = hub.describeRpc("p", string.concat("https://", text(120)));
        uint256 n = rpcs.list().length;
        as_(0);
        assertEq(hub.describeRpc("p", string.concat("https://", text(120))), id);
        assertEq(rpcs.list().length, n, "stored once");
        assertEq(rpcs.get(id).provider, "p");
        assertFalse(rpcs.canSet(bytes32(uint256(1)), true));
        assertFalse(rpcs.canSet(id, false)); // off already
        assertTrue(rpcs.canSet(id, true));
    }

    function test_threeProvidersAlways() public {
        SvmBridgeRpcs.Rpc[] memory r = rpcList(); // one, one, two, three
        r[3].provider = "two";
        vm.expectRevert(SvmBridgeRpcs.BadRpc.selector);
        this.newRpcs(address(this), r);
        r[3].provider = "three";
        SvmBridgeRpcs x = newRpcs(address(this), r); // this contract is its hub
        bytes32 one = keccak256(abi.encode("one", "https://one.example"));
        bytes32 oneB = keccak256(abi.encode("one", "https://one-b.example"));
        assertEq(x.providersWithout(one), 3);
        x.setActive(one, false);
        assertEq(x.providersWithout(oneB), 2);
        vm.expectRevert(SvmBridgeRpcs.BadRpc.selector);
        x.setActive(oneB, false);
        vm.expectRevert(SvmBridgeRpcs.BadRpc.selector);
        x.setActive(one, false);
        x.setActive(one, true);
        assertTrue(x.list()[0].active);
    }

    // ---- signatures

    /// s = n/2 is the last good value, and no signature is ever by the zero address.
    function test_recoverEdges() public {
        RecoverHarness h = new RecoverHarness();
        uint256 half = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
        // r = x of the generator, so any s gives some address
        bytes32 r = bytes32(uint256(0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798));
        assertTrue(h.recover(bytes32(uint256(1)), 27, r, bytes32(half)) != A0);
        vm.expectRevert(T.BadSignature.selector);
        h.recover(bytes32(uint256(1)), 27, r, bytes32(half + 1));
        vm.expectRevert(T.BadSignature.selector);
        h.recover(bytes32(uint256(1)), 29, r, bytes32(half));
        vm.expectRevert(T.BadSignature.selector);
        h.recover(bytes32(uint256(1)), 0, r, bytes32(half));
    }

    // ---- wrapped token

    function test_wrappedTokenMinter() public {
        WrappedToken w = new WrappedToken("A", "A", 7);
        assertEq(w.minter(), address(this));
        assertEq(w.decimals(), 7);
        vm.expectRevert(WrappedToken.BadMinter.selector);
        w.setMinter(A0);
        w.mint(alice, 5);
        w.burn(alice, 2);
        assertEq(w.totalSupply(), 3);
        w.setMinter(bob);
        vm.expectRevert(WrappedToken.OnlyMinter.selector);
        w.mint(alice, 1);
    }
}
