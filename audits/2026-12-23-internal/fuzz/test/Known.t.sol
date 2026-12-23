// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";

/// Short sequences of the fuzzer's own actions that reach each known problem, and the property that must fail.
/// They show that the properties see these problems, whether or not a particular fuzzing run gets there.
contract KnownTest is Test {
    BridgeFuzz f = new BridgeFuzz();
    uint256 constant EVERYONE = 0xFFFF00; // `by`: everybody signs, the first relayer carries
    uint256 constant THREE = 0x070700; // validators 0, 1 and 2: 7500

    function test_repause() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3); // kind 1, pause
        f.wholeVote(1, 0, 0, THREE, 1); // kind 2, unpause: passes, must wait
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.live(1, 0, false);
        assertFalse(f.echidna_live_unpause());
    }

    function test_spam() public {
        for (uint256 i; i < 3; ++i) {
            f.spamVotes(4, 89);
        }
        f.live(0, 0, false);
        assertFalse(f.echidna_live_pause());
    }

    function test_stalePause() public {
        f.wholeVote(0, 0, 0, EVERYONE, 3);
        f.propose(0, 0, 0, 16); // validator 4 alone opens another pause vote
        f.wholeVote(1, 0, 0, EVERYONE, 3);
        f.live(0, 0, false);
        assertFalse(f.echidna_live_pause());
    }

    function test_setsSplit() public {
        f.deployReplacement();
        f.wholeVote(7, 0, 0, EVERYONE, 3); // kind 8, migrate: carried, waits 7 days
        f.time(6 days, 0); // 7 days
        f.wholeSetUpdate(0, 3_500, 0, 1); // signed, not carried
        f.applySetting(1, 0, 1); // the migration ends
        f.carrySet(0, 1); // the hub still names the old contract
        f.confirmSet(255);
        assertFalse(f.echidna_validator_sets_in_step());
    }

    function test_dailyLimitAndPauseAfterMigration() public {
        f.deployReplacement();
        f.wholeVote(7, 0, 0, EVERYONE, 3);
        f.time(6 days, 0);
        f.wholeTransfer(0, 0, 0, 255); // the whole daily limit
        f.wholeVote(0, 0, 0, EVERYONE, 3); // pause
        f.applySetting(4, 0, 1);
        assertFalse(f.echidna_pause_survives_migration());
        f.confirmAction(4, 255);
        f.wholeVote(1, 0, 0, EVERYONE, 1); // unpause SteemVM
        f.wholeTransfer(0, 0, 0, 255);
        assertFalse(f.echidna_daily_limit_holds_across_migration());
    }
}
