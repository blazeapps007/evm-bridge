// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {Names} from "./Names.sol";

/// Checks that the harness itself works: every procedure from the start, and every kind of vote.
contract SmokeTest is Test {
    BridgeFuzz f;
    uint256 constant EVERYONE = 0xFFFF00; // `by`: everybody signs, the first messenger carries

    function setUp() public {
        f = new BridgeFuzz();
    }

    function ok() internal view {
        for (uint8 i; i < 24; ++i) {
            if (f.broken() >> i & 1 == 1) console.log("BROKEN", Names.props()[i], f.code(i));
        }
        assertEq(f.broken(), 0);
    }

    function test_everyLivenessRunWorksFromTheStart() public {
        f.wholeTransfer(0, 1, 1, 255);
        f.out(0, 1, 1);
        f.back(0, 5, 8);
        for (uint8 i; i < 8; ++i) {
            for (uint256 k; k < 4; ++k) {
                f.live(i, i + k, k > 1, k % 2 == 1);
                ok();
            }
        }
        for (uint256 i; i < 8; ++i) {
            assertEq(f.done(60 + i), 2, vm.toString(i));
            assertEq(f.done(68 + i), 2, vm.toString(i));
            console.log("longest wait, all / few (hours)", i, f.longest(i) / 3600, f.longest(8 + i) / 3600);
        }
    }

    /// Each asset crosses in both directions, also the one whose home is BNB and has 6 decimals.
    function test_everyAssetCrossesBothWays() public {
        for (uint8 a; a < 4; ++a) {
            if (a == 3) f.wholeReturn(a, 0, 8, 0, 255); // USDT starts on BNB
            uint256 before = f.done(3); // Deliver
            f.wholeTransfer(a, 0, 1, 255);
            assertEq(f.done(3), before + 1, "out");
            before = f.done(6); // Pay
            f.wholeReturn(a, a == 3 ? 1e9 + 1 : 0, 8, 0, 255); // less than its daily limit leaves
            assertEq(f.done(6), before + 1, "back");
        }
        ok();
    }

    function test_everyKindOfVoteTakesEffect() public {
        f.describeToken(3);
        for (uint8 k; k < 16; ++k) {
            uint256 value = k == 1 ? 2 : k == 2 || k == 3 ? 4e23 + 2 : k == 5 ? 1 : k == 12 ? 1 : k == 11 ? 1 : k == 7 ? 2 : 4;
            uint8 stop = k == 1 ? 3 : 7;
            f.setPrice(1, 3e17, 0, 63); // a feed can only be chosen while it has a price
            uint256 applied = f.done(12) + f.done(13);
            uint8 kind = k == 11 ? 12 : k == 12 ? 11 : k; // remove an RPC address before adding it
            f.wholeVote(kind, k == 13 ? 1 : 0, value, EVERYONE, stop);
            console.log("kind / steps in effect", kind, f.done(12) + f.done(13) - applied);
            assertGt(f.done(12) + f.done(13), applied, vm.toString(k));
            f.time(1 days, 0);
            ok();
        }
        assertGt(f.done(47), 0, "no local upgrade");
        assertGt(f.done(50), 0, "no remote upgrade");
        assertGt(f.done(42), 1, "no token listed");
    }

    function test_badRecipientsThenClaim() public {
        f.wholeTransfer(0, 5, 1, 255); // amount % 5 == 0: as much as possible
        for (uint8 to; to < 4; ++to) {
            f.wholeReturn(0, 1, to, 0, 255);
        }
        assertEq(f.done(6), 4, "paid");
        assertGe(f.done(7), 2, "parked");
        for (uint8 who; who < 4; ++who) {
            f.claim(who, 1);
        }
        assertGe(f.done(8), 2, "claimed");
        ok();
    }
}
