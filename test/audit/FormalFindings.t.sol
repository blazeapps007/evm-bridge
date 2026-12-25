// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BaseTest, MockPrices} from "../Base.t.sol";
import {BridgeTypes as T} from "../../src/lib/BridgeTypes.sol";
import {BridgeMinter} from "../../src/BridgeMinter.sol";
import {SvmBridgeTokens} from "../../src/SvmBridgeTokens.sol";

/// Proofs of the findings of the static and symbolic review (audits/2026-12-24-internal).
contract FormalFindings is BaseTest {
    /// FS-1: a pause deletes the thieves' waiting set, but the same signatures queue it again in the same block. It then also
    /// kept the validators' own replacement set out, until the next pause. Signed by 90%, that one now takes its place.
    function test_FS1_ownersSetReplacesTheThiefs() public {
        T.ValidatorSet memory cur = activeSet();
        bytes32 dom = minter.domainSeparator();
        T.ValidatorSet memory bad = T.ValidatorSet(setNo(2), new address[](1), new uint16[](1));
        (bad.signers[0], bad.weights[0]) = (makeAddr("thief"), 10_000);
        T.Sig[] memory stolen = bundle(cur, T.digest(dom, T.hashSetStruct(bad)), who(0, 1, 2));
        T.ValidatorSet memory good = T.ValidatorSet(setNo(2), new address[](1), new uint16[](1));
        (good.signers[0], good.weights[0]) = (makeAddr("new key"), 10_000);
        T.Sig[] memory own = bundle(cur, T.digest(dom, T.hashSetStruct(good)), who(0, 1, 2));
        T.Sig[] memory more = bundle(cur, T.digest(dom, T.hashSetStruct(good)), who(0, 1, 2, 3));

        vm.prank(messenger);
        minter.updateValidatorSet(bad, cur, stolen);
        for (uint256 i; i < 3; ++i) {
            uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
            carry(p);
            (bytes32 h,,,,) = minter.nextSet();
            assertEq(h, 0); // the pause worked
            vm.startPrank(messenger); // any messenger, same block
            minter.updateValidatorSet(bad, cur, stolen);
            vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
            minter.updateValidatorSet(good, cur, own);
            vm.stopPrank();
            vm.warp(block.timestamp + 1 hours);
        }
        vm.startPrank(messenger);
        minter.updateValidatorSet(good, cur, more);
        vm.expectRevert(BridgeMinter.AlreadyQueued.selector);
        minter.updateValidatorSet(bad, cur, stolen);
        vm.warp(block.timestamp + 6 hours);
        assertTrue(minter.paused());
        minter.applySet();
        vm.stopPrank();
        assertEq(minter.setHash(), T.setHash(good));
    }
}

/// The price feed as it is, but each answer costs what BURN says.
contract SlowPrices {
    mapping(string => uint256) rate; // as in MockPrices
    mapping(string => uint256) time;
    uint256 constant BURN = 150_000;

    function set(string calldata pair, uint256 r, uint256 t) external {
        (rate[pair], time[pair]) = (r, t);
    }

    function getPrice(string calldata pair) external view returns (uint256, uint256, uint256) {
        uint256 g = gasleft();
        while (g - gasleft() < BURN) {}
        return (rate[pair], 1, time[pair]);
    }
}

/// Refuted: a sender can't make the price call run out of gas, so that only the small fixed minimum is left.
contract LowGasTest is BaseTest {
    function setUp() public override {
        minUsd = 5 * ONE;
        super.setUp();
    }

    function tryEveryGas(bytes memory feed) internal {
        vm.etch(address(PRICES), feed);
        PRICES.set("STEEM/USD_External", 0.04e18, block.timestamp);
        assertEq(tokens.minimumOf(T.STEEM), 125 * ONE);
        bool enough;
        for (uint256 g = 50_000; g < 900_000; g += 500) {
            vm.prank(alice);
            (bool ok, bytes memory out) = address(hub).call{value: 2 * ONE, gas: g}(
                abi.encodeWithSignature("bridgeOut(uint32,address,uint256,uint256)", T.STEEM, bob, 2 * ONE, 0)
            );
            assertFalse(ok);
            if (bytes4(out) == SvmBridgeTokens.TooSmall.selector) enough = true;
        }
        assertTrue(enough); // with enough gas it is refused for the right reason
    }

    function test_ok_lowGasCantSkipTheMinimum() public {
        tryEveryGas(type(MockPrices).runtimeCode);
        tryEveryGas(type(SlowPrices).runtimeCode);
    }
}
