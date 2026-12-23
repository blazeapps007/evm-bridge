// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {BridgeFuzzKnown} from "../src/BridgeFuzzKnown.sol";

/// Checks that the harness itself works, and lists how often each step succeeds in random runs.
contract SmokeTest is Test {
    function test_everyLivenessRunWorksFromTheStart() public {
        BridgeFuzz f = new BridgeFuzz();
        f.out(0, 100, 0);
        f.wholeTransfer(0, 1e20, 0, 255);
        f.back(0, 5e18, 1);
        for (uint8 i; i < 7; ++i) {
            f.live(i, 1, false);
            f.live(i, 1, true);
        }
        console.log("broken", f.broken());
        for (uint8 i; i < 21; ++i) {
            if (f.broken() >> i & 1 == 1) console.log("property / code", i, f.code(i));
        }
        assertEq(f.broken(), 0);
        for (uint256 i = 42; i < 49; ++i) {
            assertEq(f.done(i), 2, vm.toString(i));
        }
    }

    /// Each asset crosses in both directions, also the one whose home is BNB.
    function test_everyAssetCrossesBothWays() public {
        BridgeFuzz f = new BridgeFuzz();
        for (uint8 a; a < 4; ++a) {
            if (a == 3) f.wholeReturn(a, 0, 0, 255); // USDT starts on BNB
            uint256 before = f.done(3); // Deliver
            f.wholeTransfer(a, 0, 0, 255);
            assertEq(f.done(3), before + 1, "out");
            before = f.done(6); // Pay
            f.wholeReturn(a, 0, 0, 255);
            assertEq(f.done(6), before + 1, "back");
        }
        assertEq(f.broken(), 0);
    }
}
