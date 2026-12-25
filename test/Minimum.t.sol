// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// The least a transfer to BNB must be worth: $5, at the prices validators publish on SteemVM.
contract MinimumTest is BaseTest {
    address constant A0 = address(0);

    function setUp() public override {
        minUsd = 5 * ONE;
        super.setUp();
        vm.etch(address(PRICES), type(MockPrices).runtimeCode);
        price("STEEM/USD_External", 0.04e18);
        price("SBD/USD_External", 0.4e18);
    }

    function price(string memory pair, uint256 rate) internal {
        PRICES.set(pair, rate, block.timestamp);
    }

    function apply_(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    function test_fiveDollarsOfEach() public view {
        assertEq(tokens.minimumOf(T.STEEM), 125 * ONE); // 5 / 0.04
        assertEq(tokens.minimumOf(T.SBD), 12.5e18); // 5 / 0.4
        assertEq(tokens.minimumOf(T.SHERPA), 31_250 * ONE); // 5 / (0.004 * 0.04)
        SvmBridgeTokens.Listed[] memory l = tokens.listed();
        for (uint256 i; i < l.length; ++i) {
            assertEq(l[i].minimum, tokens.minimumOf(l[i].asset));
        }
    }

    function test_lessIsRefused() public {
        vm.expectRevert(abi.encodeWithSelector(SvmBridgeTokens.TooSmall.selector, 125 * ONE));
        vm.prank(alice);
        hub.bridgeOut{value: 125 * ONE - 1}(T.STEEM, bob, 125 * ONE - 1, 0);
        sendOut(T.STEEM, bob, 125 * ONE);
        sendOut(T.SBD, bob, 12.5e18);
        sendOut(T.SHERPA, bob, 31_250 * ONE);
        // Coming back is free and has only the small fixed minimum.
        vm.prank(bob);
        minter.returnTokens(T.STEEM, ONE, alice);
    }

    function test_itFollowsThePrice() public {
        price("STEEM/USD_External", 0.03e18);
        assertEq(tokens.minimumOf(T.STEEM), 166_666666666666666667); // rounded up
        price("STEEM/USD_External", 10 * ONE);
        assertEq(tokens.minimumOf(T.STEEM), ONE); // never below the fixed one
    }

    /// Without a price from the last day the bridge goes on with the fixed minimum.
    function test_noPriceNoDollars() public {
        vm.warp(block.timestamp + 1 days);
        assertEq(tokens.minimumOf(T.STEEM), 125 * ONE);
        vm.warp(block.timestamp + 1);
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        PRICES.set("STEEM/USD_External", 0, block.timestamp);
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        PRICES.set("STEEM/USD_External", 0.04e18, block.timestamp + 1); // from the future
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        PRICES.set("STEEM/USD_External", type(uint256).max, block.timestamp);
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        sendOut(T.STEEM, bob, ONE);
        vm.etch(address(PRICES), hex"");
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        sendOut(T.STEEM, bob, ONE);
    }

    /// Whoever makes the question itself fail, for example by using up the calls to built-in contracts first, can't
    /// send at all: the price is there, only not asked for.
    function test_L16_unansweredPriceStopsTheTransfer() public {
        vm.etch(address(PRICES), hex"fe"); // fails and burns its gas
        assertEq(tokens.minimumOf(T.STEEM), ONE);
        vm.expectRevert(SvmBridgeTokens.NoPrice.selector);
        vm.prank(alice);
        hub.bridgeOut{value: 200 * ONE}(T.STEEM, bob, 200 * ONE, 0);
    }

    /// Later, when SHERPA has a price of its own: one vote for the price, one for the rate.
    function test_sherpaGetsItsOwnPrice() public {
        vm.expectRevert(SvmBridgeVotes.BadAction.selector); // nobody publishes it yet
        vm.prank(vals[0].signer);
        votes.propose(T.SET_PRICE_FEED, address(2), uint256(bytes32("SHERPA/USD_Pool")));
        price("SHERPA/USD_Pool", 0.0002e18);
        apply_(vote(T.SET_PRICE_FEED, address(2), uint256(bytes32("SHERPA/USD_Pool")), who(0, 1, 2)));
        apply_(vote(T.SET_PRICE_RATE, address(2), ONE, who(0, 1, 2)));
        assertEq(tokens.minimumOf(T.SHERPA), 25_000 * ONE);
        (bytes32 feed, uint256 rate) = tokens.priceRule(T.SHERPA);
        assertEq(feed, bytes32("SHERPA/USD_Pool"));
        assertEq(rate, ONE);
        // And back to the fixed minimum.
        apply_(vote(T.SET_PRICE_FEED, address(2), 0, who(0, 1, 2)));
        assertEq(tokens.minimumOf(T.SHERPA), 100 * ONE);
    }

    function test_validatorsSetTheDollars() public {
        apply_(vote(T.SET_MIN_USD, A0, 10 * ONE, who(0, 1, 2)));
        assertEq(tokens.minimumOf(T.STEEM), 250 * ONE);
        apply_(vote(T.SET_MIN_USD, A0, 0, who(0, 1, 2)));
        assertEq(tokens.minimumOf(T.STEEM), ONE);
    }

    /// A token with other decimals, listed later. It has no price until validators name one.
    function test_newTokenWithSixDecimals() public {
        MockToken usdc = new MockToken("USD Coin", "USDC", 6);
        uint32 id = addToken(T.Token(LOCAL, address(usdc), 6, "USD Coin", "USDC", 1e12, 1e12, 1e5));
        assertEq(tokens.minimumOf(id), 1e5);
        price("USDC/USD_External", ONE);
        apply_(vote(T.SET_PRICE_FEED, address(uint160(id)), uint256(bytes32("USDC/USD_External")), who(0, 1, 2)));
        assertEq(tokens.minimumOf(id), 5e6);
    }

    function test_onlyTheHubSetsPrices() public {
        vm.startPrank(vals[0].signer);
        vm.expectRevert(SvmBridgeTokens.OnlyHub.selector);
        tokens.setMinUsd(0);
        vm.expectRevert(SvmBridgeTokens.OnlyHub.selector);
        tokens.setPriceFeed(0, 0);
        vm.expectRevert(SvmBridgeTokens.OnlyHub.selector);
        tokens.setPriceRate(0, 1);
        vm.stopPrank();
    }

    /// The minimum is always worth at least $5, and never more than a hair above it.
    function testFuzz_worthAtLeastFiveDollars(uint256 p) public {
        p = bound(p, 1e9, 4e18); // $0.000000001 to $4; above that the fixed minimum decides
        price("STEEM/USD_External", p);
        uint256 least = tokens.minimumOf(T.STEEM);
        assertGe(least * p, 5e36);
        assertLt((least - 1) * p, 5e36);
    }

    /// No limit: what "none" means in the deployment.
    function test_unlimitedToken() public {
        MockToken big = new MockToken("Big", "BIG", 18);
        uint256 max = T.MAX_AMOUNT;
        uint32 id = addToken(T.Token(LOCAL, address(big), 18, "Big", "BIG", max, max, 1));
        big.mint(alice, max);
        sendOut(id, bob, max / 2);
        sendOut(id, bob, max / 2);
        vm.startPrank(bob);
        uint256 n = minter.returnTokens(id, max / 2, alice);
        vm.stopPrank();
        confirmReturn(n, who(0, 1, 2));
        pay(n);
        assertEq(custody.locked(id), max / 2);
        backed();
    }
}
