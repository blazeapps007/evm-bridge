// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {Names} from "./Names.sol";

/// The same actions and rules with Foundry's own fuzzer:
///   FOUNDRY_INVARIANT_RUNS=200 FOUNDRY_INVARIANT_DEPTH=300 forge test --match-contract LongTest --fuzz-seed 1 -vv
contract LongTest is Test {
    BridgeFuzz internal f;

    function setUp() public {
        f = new BridgeFuzz();
        targetContract(address(f));
        bytes4[] memory no = new bytes4[](2);
        (no[0], no[1]) = (f.liveRun.selector, f.check.selector);
        excludeSelector(FuzzSelector(address(f), no));
    }

    function invariant_allPropertiesHold() public view {
        if (f.broken() == 0) return;
        for (uint8 p; p < 24; ++p) {
            if (f.broken() >> p & 1 == 1) console.log("broken / code", Names.props()[p], f.code(p));
        }
        fail_();
    }

    function fail_() private pure {
        revert("a property is broken");
    }
}
