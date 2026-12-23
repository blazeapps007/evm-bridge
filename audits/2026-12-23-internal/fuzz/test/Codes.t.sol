// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";

/// Which cause gives which code in `echidna_live_unpause` (property 12).
contract CodesTest is Test {
    BridgeFuzz f = new BridgeFuzz();
    uint256 constant EVERYONE = 0xFFFF00;
    uint256 constant THREE = 0x070700;

    /// The second pause comes later than the unpause vote: the hub refuses every unpause (FUZZ-01).
    function test_laterSecondPause() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.wholeVote(1, 0, 0, THREE, 1);
        f.time(1 hours, 3);
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.live(1, 0, false);
        assertEq(f.code(12), 40);
        f.live(0, 0, true); // pausing again doesn't help
        f.live(1, 0, false);
        assertFalse(f.echidna_live_unpause());
    }

    /// The same within one second: the hub takes the old unpause, BNB refuses it.
    function test_secondPauseInTheSameSecond() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.wholeVote(1, 0, 0, THREE, 1);
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.live(1, 0, false);
        assertEq(f.code(12), 41);
    }

    /// That variant can be repaired: the hub unpauses, and then one more pause and unpause works on both sides.
    function test_sameSecondCanBeRepaired() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.wholeVote(1, 0, 0, THREE, 1);
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.time(3 days, 0);
        for (uint256 i; i < 3; ++i) f.applyVote(i, 0);
        assertFalse(f.hub().paused());
        f.live(1, 0, false);
        assertTrue(f.echidna_live_unpause());
    }

    function test_spam() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        for (uint256 i; i < 3; ++i) {
            f.spamVotes(4, 89);
        }
        f.live(1, 0, false);
        assertEq(f.code(12), 41);
    }
}
