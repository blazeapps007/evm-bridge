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

/// The release number comes with the constructor, since a proxy takes only the next one. The interface says `pure`, and
/// reading an immutable isn't, so the function's type is changed.
abstract contract Release {
    uint256 private immutable _number;

    constructor(uint256 number) {
        _number = number;
    }

    function _release() internal view returns (uint256) {
        return _number;
    }

    function _pure(function() internal view returns (uint256) f)
        internal
        pure
        returns (function() internal pure returns (uint256) g)
    {
        assembly {
            g := f
        }
    }
}

contract HubV2 is SvmBridgeHub, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract CustodyV2 is SvmBridgeCustody, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract VotesV2 is SvmBridgeVotes, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract SetsV2 is SvmBridgeSets, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract RpcsV2 is SvmBridgeRpcs, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract TokensV2 is SvmBridgeTokens, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract FeesV2 is SvmBridgeFees, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract MinterV2 is BridgeMinter, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}

contract VaultV2 is BridgeVault, Release {
    uint256 public extra;

    constructor(uint256 r) Release(r) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _pure(_release)();
    }

    function onUpgrade() external override {
        if (_getInitializedVersion() < 2) _fill();
    }

    function _fill() private reinitializer(2) {
        extra = 42;
    }
}
