// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BridgeFuzz} from "./BridgeFuzz.sol";

/// The same harness, kept away from the problems already found, so that it finds others.
contract BridgeFuzzKnown is BridgeFuzz {
    function _skipKnown() internal pure override returns (bool) {
        return true;
    }
}
