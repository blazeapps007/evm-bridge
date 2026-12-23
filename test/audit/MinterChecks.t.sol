// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Checks of BridgeMinter, BridgeVault and WrappedToken that found no problem, or only an informational one.
contract MinterChecksTest is BaseTest {
    function sigs(bytes32 structHash, uint256[] memory w) internal view returns (T.Sig[] memory) {
        return bundle(activeSet(), T.digest(minter.domainSeparator(), structHash), w);
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    /// The way out of M-01: 7500 sign a nonce inside BNB's window by hand, outside the hub and its software.
    function test_M01a_recoveryNeedsSignaturesMadeByHand() public {
        for (uint256 i; i < 257; ++i) {
            voteOne(hub.actionCount() + 1, T.SET_CAP, T.assetTarget(0), i, 4);
        }
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2, 3));
        uint256 n = minter.highestNonce() + 256;
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = sigs(T.hashAction(n, T.REMOVE_RELAYER, address(1), 0), who(0, 1, 2));
        vm.prank(relayer);
        minter.removeRelayer(n, address(1), set, s); // harmless; the hub has another action under n
        carry(p);
        assertTrue(minter.paused());
    }

    function refused(T.Sig[] memory s, bytes4 err) internal {
        T.ValidatorSet memory set = activeSet();
        vm.expectRevert(err);
        vm.prank(relayer);
        minter.deliver(1, 0, bob, ONE, set, s);
    }

    function test_ok_signatureChecks() public {
        bytes32 h = T.hashDeliver(1, 0, bob, ONE);
        T.Sig[] memory s = sigs(h, who(0, 1, 2));
        (s[0], s[1]) = (s[1], s[0]);
        refused(s, BridgeMinter.BadSignatureOrder.selector);
        s = sigs(h, who(0, 1, 2));
        s[1] = s[0];
        refused(s, BridgeMinter.BadSignatureOrder.selector);
        s = sigs(h, who(0, 1, 2));
        s[0].index = 5; // one past the end
        refused(s, BridgeMinter.BadSignatureOrder.selector);
        s = sigs(h, who(0, 1, 2));
        s[0].v = 0; // ecrecover gives zero
        refused(s, T.BadSignature.selector);
        s = sigs(h, who(0, 1, 2));
        s[0].v = s[0].v == 27 ? 28 : 27;
        s[0].s = bytes32(0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - uint256(s[0].s));
        refused(s, T.BadSignature.selector);
        T.ValidatorSet memory set = activeSet();
        set.weights[0] = 10_000;
        s = sigs(h, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.WrongSet.selector);
        vm.prank(relayer);
        minter.deliver(1, 0, bob, ONE, set, s);
    }

    function test_ok_oddTokens() public {
        OddToken odd = new OddToken();
        odd.mint(alice, 100 * ONE);
        uint32 id = addToken(T.Token(REMOTE, address(odd), 18, "Odd", "ODD", 1_000 * ONE, 100 * ONE, ONE));
        vm.prank(alice);
        odd.approve(address(vault), type(uint256).max);
        vm.prank(alice);
        minter.depositTokens(id, 10 * ONE, bob); // no return value
        // The token calls back while it's being moved.
        odd.setHook(address(minter), abi.encodeCall(minter.depositTokens, (id, ONE, bob)));
        vm.prank(alice);
        minter.depositTokens(id, 10 * ONE, bob);
        assertEq(odd.hookError(), ReentrancyGuardReentrantCall.selector);
        odd.setHook(address(minter), abi.encodeCall(minter.returnTokens, (0, ONE, bob)));
        vm.prank(alice);
        minter.depositTokens(id, 10 * ONE, bob);
        assertEq(odd.hookError(), ReentrancyGuardReentrantCall.selector);
        odd.setHook(address(0), "");
        assertEq(vault.locked(address(odd)), 30 * ONE);
        assertEq(minter.returnCount(), 3);
        // Informational: a frozen recipient blocks only its own transfer, but for good.
        odd.freeze(bob);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = sigs(T.hashDeliver(1, id, bob, 5 * ONE), who(0, 1, 2));
        vm.expectRevert("frozen");
        vm.prank(relayer);
        minter.deliver(1, id, bob, 5 * ONE, set, s);
        s = sigs(T.hashDeliver(2, id, alice, 5 * ONE), who(0, 1, 2));
        vm.prank(relayer);
        minter.deliver(2, id, alice, 5 * ONE, set, s);
        assertEq(vault.locked(address(odd)), 25 * ONE);
    }

    error ReentrancyGuardReentrantCall();

    function test_ok_permit() public {
        (address owner, uint256 key) = makeAddrAndKey("owner");
        bytes32 th = keccak256("Permit(address owner,address spender,uint256 value,uint256 nonce,uint256 deadline)");
        uint256 end = 1_900_000_000;
        bytes32 d = keccak256(
            abi.encodePacked(hex"1901", wSTEEM.DOMAIN_SEPARATOR(), keccak256(abi.encode(th, owner, bob, 5, 0, end)))
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(key, d);
        vm.expectRevert(); // the same signature on another wrapped token
        wSBD.permit(owner, bob, 5, end, v, r, s);
        uint256 snap = vm.snapshotState();
        vm.warp(end + 1);
        vm.expectRevert(); // too late
        wSTEEM.permit(owner, bob, 5, end, v, r, s);
        vm.revertToState(snap);
        wSTEEM.permit(owner, bob, 5, end, v, r, s);
        assertEq(wSTEEM.allowance(owner, bob), 5);
        assertEq(wSTEEM.nonces(owner), 1);
        vm.expectRevert(); // once only
        wSTEEM.permit(owner, bob, 5, end, v, r, s);
    }

    /// Informational: when a large return drops out of the 24 hours before the deliveries it made room for,
    /// new deliveries wait up to another day.
    function test_I01_windowBlocksAfterALargeReturn() public {
        sendOut(0, bob, 5_000 * ONE);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(bob);
        minter.returnTokens(0, 5_000 * ONE, alice);
        vm.warp(block.timestamp + 23 hours);
        sendOut(0, bob, 5_000 * ONE);
        sendOut(0, bob, 5_000 * ONE);
        vm.warp(block.timestamp + 2 hours);
        assertEq(minter.netMinted(0), int256(10_000 * ONE)); // twice the limit
        uint256 id = outSteem(alice, bob, ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(BridgeMinter.DailyLimitExceeded.selector);
        this.deliverExternal(id);
        vm.warp(block.timestamp + 23 hours);
        deliver(id);
    }
}

/// No return values like USDT, a hook like ERC-777, a freeze list like USDC.
contract OddToken {
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(address => bool) public frozen;
    address hookTo;
    bytes hookData;
    bytes4 public hookError;

    function decimals() external pure returns (uint8) {
        return 18;
    }

    function mint(address to, uint256 v) external {
        balanceOf[to] += v;
    }

    function freeze(address a) external {
        frozen[a] = true;
    }

    function setHook(address to, bytes calldata data) external {
        (hookTo, hookData, hookError) = (to, data, 0);
    }

    function approve(address to, uint256 v) external {
        allowance[msg.sender][to] = v;
    }

    function transfer(address to, uint256 v) external {
        _move(msg.sender, to, v);
    }

    function transferFrom(address from, address to, uint256 v) external {
        allowance[from][msg.sender] -= v;
        _move(from, to, v);
    }

    function _move(address from, address to, uint256 v) internal {
        require(!frozen[from] && !frozen[to], "frozen");
        if (hookTo != address(0)) {
            (bool ok, bytes memory err) = hookTo.call(hookData);
            if (!ok) hookError = bytes4(err);
        }
        balanceOf[from] -= v;
        balanceOf[to] += v;
    }
}
