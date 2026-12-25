// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeCustody} from "bridge/SvmBridgeCustody.sol";
import {SvmBridgeVotes} from "bridge/SvmBridgeVotes.sol";
import {SvmBridgeSets} from "bridge/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "bridge/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "bridge/SvmBridgeTokens.sol";
import {SvmBridgeFees} from "bridge/SvmBridgeFees.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {BridgeVault} from "bridge/BridgeVault.sol";

// A later version of each contract: the same code, one more variable at the end, and a step that fills it once. The
// step does nothing the second time, so going back to the first version and forward again works too.

contract HubV2 is SvmBridgeHub {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract CustodyV2 is SvmBridgeCustody {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract VotesV2 is SvmBridgeVotes {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract SetsV2 is SvmBridgeSets {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract RpcsV2 is SvmBridgeRpcs {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract TokensV2 is SvmBridgeTokens {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract FeesV2 is SvmBridgeFees {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract MinterV2 is BridgeMinter {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract VaultV2 is BridgeVault {
    uint256 public extra;

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}
