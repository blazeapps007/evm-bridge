// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// The launch list: STEEM, SBD and SHERPA from SteemVM, USDC and WBNB from BNB Chain, all from the first block on.
abstract contract FirstFromBnbBase is BaseTest {
    MockToken usdc;
    MockToken wbnb;
    address carol = makeAddr("carol");
    uint32 constant USDC = 3;
    uint32 constant WBNB = 4;

    function setUp() public virtual override {
        usdc = new MockToken("USD Coin", "USDC", 18);
        wbnb = new MockToken("Wrapped BNB", "WBNB", 18);
        super.setUp();
        usdc.mint(alice, 1_000_000 * ONE);
        wbnb.mint(alice, 1_000 * ONE);
    }

    function firstTokens() internal view override returns (T.Token[] memory t) {
        T.Token[] memory three = super.firstTokens();
        t = new T.Token[](5);
        (t[0], t[1], t[2]) = (three[0], three[1], three[2]);
        t[USDC] = T.Token(REMOTE, address(usdc), 18, "USD Coin", "USDC", T.MAX_AMOUNT, T.MAX_AMOUNT, 5 * ONE);
        t[WBNB] = T.Token(REMOTE, address(wbnb), 18, "Wrapped BNB", "WBNB", T.MAX_AMOUNT, T.MAX_AMOUNT, 12e15);
    }

    function remoteNames() internal view override returns (SvmBridgeTokens.RemoteNames memory) {
        return SvmBridgeTokens.RemoteNames("BNB Chain", "bnb", address(wbnb), "wBNB");
    }

    function here(uint32 id) internal view returns (WrappedToken) {
        return WrappedToken(tokens.token(id).svmToken);
    }

    function deposit(MockToken token, uint32 id, uint256 amount, address to) internal returns (uint256 number) {
        vm.startPrank(alice);
        token.approve(address(vault), amount);
        number = minter.depositTokens(id, amount, to);
        vm.stopPrank();
    }
}

contract FirstFromBnbTest is FirstFromBnbBase {
    function test_fiveTokensFromTheStart() public view {
        SvmBridgeTokens.Listed[] memory l = tokens.listed();
        assertEq(l.length, 5);
        for (uint32 i; i < 5; ++i) {
            assertEq(l[i].asset, i);
            assertTrue(l[i].row.open);
            assertEq(l[i].row.svmToken, custody.tokenOf(i));
            assertEq(l[i].row.remoteToken, minter.tokenOf(i));
            assertEq(custody.capOf(i), minter.assetInfo(i).cap);
            assertEq(minter.assetInfo(i).home, i >= USDC);
        }
        assertEq(l[USDC].row.remoteToken, address(usdc));
        assertEq(l[WBNB].row.remoteToken, address(wbnb));
        assertEq(uint8(custody.kindOf(USDC)), uint8(SvmBridgeCustody.AssetKind.Wrapped));
        assertEq(uint8(custody.kindOf(2)), uint8(SvmBridgeCustody.AssetKind.Home));
        assertEq(votes.count(), 1, "only the test's messenger was voted on");
    }

    /// The chain is part of the name, because other chains have a USDC too. Its own coin has no such twin and is wBNB.
    /// The names stay for good.
    function test_namesSayTheChain() public view {
        assertEq(here(USDC).symbol(), "bnb.USDC");
        assertEq(here(USDC).name(), "USD Coin (BNB Chain)");
        assertEq(here(WBNB).symbol(), "wBNB");
        assertEq(here(WBNB).name(), "Wrapped BNB (BNB Chain)");
        for (uint32 i = USDC; i <= WBNB; ++i) {
            assertEq(here(i).decimals(), 18);
            assertEq(here(i).minter(), address(custody));
            (, string memory label,,,,,) = here(i).eip712Domain();
            assertEq(label, here(i).name());
        }
        assertEq(tokens.token(USDC).info.symbol, "USDC"); // the vote and BNB know its own name
        assertEq(wSHERPA.symbol(), "wSHERPA");
    }

    function test_roundTripOfBoth() public {
        uint256 a = deposit(usdc, USDC, 1_000 * ONE, bob);
        uint256 b = deposit(wbnb, WBNB, 2 * ONE, bob);
        assertEq(here(USDC).totalSupply(), 0);
        confirmReturn(a, who(0, 1, 2));
        confirmReturn(b, who(0, 1, 2));
        pay(a);
        pay(b);
        assertEq(here(USDC).balanceOf(bob), 1_000 * ONE); // free on the way in
        assertEq(here(WBNB).balanceOf(bob), 2 * ONE);
        backed();

        vm.startPrank(bob);
        uint256 x = hub.bridgeOut(USDC, carol, 400 * ONE, 0);
        uint256 y = hub.bridgeOut(WBNB, carol, ONE, 0);
        vm.stopPrank();
        signWithdrawal(x, who(0, 1, 2));
        signWithdrawal(y, who(0, 1, 2));
        deliver(x);
        deliver(y);
        assertEq(usdc.balanceOf(carol), hub.withdrawal(x).amount);
        assertEq(wbnb.balanceOf(carol), hub.withdrawal(y).amount);
        assertEq(vault.locked(address(usdc)), 1_000 * ONE - hub.withdrawal(x).amount);
        assertEq(vault.locked(address(wbnb)), 2 * ONE - hub.withdrawal(y).amount);
        backed();
    }

    /// No price feed on SteemVM for either, so the fixed minimum counts.
    function test_fixedMinimum() public {
        assertEq(tokens.minimumOf(USDC), 5 * ONE);
        assertEq(tokens.minimumOf(WBNB), 12e15);
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeTokens.TooSmall.selector, 5 * ONE));
        vm.prank(alice);
        hub.bridgeOut(USDC, bob, 5 * ONE - 1, 0);
        vm.expectRevert(BridgeMinter.BadAmount.selector);
        minter.depositTokens(WBNB, 12e15 - 1, bob);
    }

    /// Nobody can send tokens to the token contracts or the vault by mistake.
    function test_notToTheTokensThemselves() public {
        uint256 n = deposit(usdc, USDC, 100 * ONE, bob);
        confirmReturn(n, who(0, 1, 2));
        pay(n);
        address[4] memory bad = [address(usdc), address(wbnb), address(vault), address(minter)];
        for (uint256 i; i < 4; ++i) {
            vm.expectRevert(SvmBridgeTokens.BadRecipient.selector);
            vm.prank(bob);
            hub.bridgeOut(USDC, bad[i], 50 * ONE, 0);
        }
    }

    /// They can't be listed a second time by vote, and a new token gets the next number.
    function test_votesGoOnFromHere() public {
        vm.startPrank(vals[0].signer);
        T.Token memory again = firstTokens()[USDC];
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        tokens.describe(again);
        vm.stopPrank();
        MockToken usdt = new MockToken("Tether USD", "USDT", 18);
        assertEq(addToken(T.Token(REMOTE, address(usdt), 18, "Tether USD", "USDT", ONE, ONE, 1)), 5);
        assertEq(here(5).symbol(), "bnb.USDT");
    }

    // -- the token list refuses a custody that doesn't fit

    /// What the list gets created at: the address custody was told, or not.
    function build(uint256 off, bool asWrapped, T.Token[] memory list) public returns (SvmBridgeTokens) {
        address[] memory a = new address[](5);
        (uint256[] memory caps, uint256[] memory lims, bool[] memory w) =
            (new uint256[](5), new uint256[](5), new bool[](5));
        address code_ = deployCode("SvmBridgeCustody.sol:SvmBridgeCustody");
        address listAt = vm.computeCreateAddress(address(this), vm.getNonce(address(this)) + 2);
        for (uint256 i; i < 5; ++i) {
            (a[i], caps[i], lims[i]) = (list[i].token, list[i].cap, list[i].dailyLimit);
            if (i >= USDC) (a[i], w[i]) = (vm.computeCreateAddress(listAt, i - USDC + 1 + off), asWrapped);
        }
        SvmBridgeCustody c = SvmBridgeCustody(
            proxy(
                code_, bob, GOV, abi.encodeCall(SvmBridgeCustody.init, (bob, GOV, 48 hours, a, caps, lims, w))
            )
        );
        return newTokens(bob, c, address(vault), list);
    }

    function test_custodyMustFit() public {
        T.Token[] memory list = firstTokens();
        this.build(0, true, list);
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        this.build(1, true, list); // another address
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        this.build(0, false, list); // would lock what it should burn
        list[WBNB].token = address(usdc);
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        this.build(0, true, list); // twice the same
        list[WBNB].token = address(0);
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        this.build(0, true, list);
        list = firstTokens();
        list[WBNB].chainId = 1;
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        this.build(0, true, list);
    }

    /// Only the coin's own address gets the name, whatever another token calls itself.
    function test_onlyTheCoinItselfIsWBNB() public {
        T.Token[] memory list = firstTokens();
        list[USDC].symbol = "WBNB";
        SvmBridgeTokens t = this.build(0, true, list);
        assertEq(WrappedToken(t.token(USDC).svmToken).symbol(), "bnb.WBNB");
        assertEq(WrappedToken(t.token(WBNB).svmToken).symbol(), "wBNB");
    }

    function test_theCoinNeedsAddressAndSymbol() public {
        refused(SvmBridgeTokens.RemoteNames("BNB Chain", "bnb", address(wbnb), ""));
        refused(SvmBridgeTokens.RemoteNames("BNB Chain", "bnb", address(0), "wBNB"));
    }

    function test_theOtherChainNeedsAShortName() public {
        refused(SvmBridgeTokens.RemoteNames("BNB Chain", "", address(0), ""));
    }

    function refused(SvmBridgeTokens.RemoteNames memory names) private {
        address code_ = deployCode("SvmBridgeTokens.sol:SvmBridgeTokens");
        vm.expectRevert(SvmBridgeTokens.BadToken.selector);
        new BridgeProxy(
            code_,
            bob,
            GOV,
            abi.encodeCall(
                SvmBridgeTokens.init,
                (bob, custody, REMOTE, bob, new T.Token[](0), priceRules(0), 0, names)
            )
        );
    }
}

/// A delivery of USDC or WBNB releases it from the vault. The oracles' estimate has to cover that too.
contract FirstFromBnbGas is FirstFromBnbBase {
    /// forge-config: default.isolate = true
    function test_releaseGas() public {
        uint256 n = deposit(usdc, USDC, 1_000 * ONE, bob);
        confirmReturn(n, who(0, 1, 2));
        pay(n);
        string[2] memory to = ["one", "two"];
        for (uint256 i; i < 2; ++i) {
            vm.prank(bob);
            uint256 id = hub.bridgeOut(USDC, makeAddr(to[i]), 10 * ONE, 0);
            signWithdrawal(id, who(0, 1, 2));
            vm.cool(address(minter));
            vm.cool(address(vault));
            vm.cool(address(usdc));
            deliver(id);
            uint256 gas = vm.lastCallGas().gasTotalUsed + 21_000;
            SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
            T.ValidatorSet memory set = activeSet();
            bytes memory data =
                abi.encodeCall(minter.deliver, (id, w.asset, w.to, w.amount, set, stored(set, hub.withdrawalDigest(id))));
            for (uint256 k; k < data.length; ++k) {
                gas += data[k] == 0 ? 4 : 16;
            }
            uint256 estimate = 300_000 + 1_000 * vals.length + 6_200 * 3; // oracle/go/evmbridge/fees.go
            emit log_named_uint("release", gas);
            emit log_named_uint("  estimate", estimate);
            if (i > 0) assertLt(gas, estimate * 110 / 100);
        }
    }
}
