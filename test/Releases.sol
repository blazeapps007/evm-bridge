// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {SvmBridgeHub} from "../src/SvmBridgeHub.sol";
import {SvmBridgeCustody} from "../src/SvmBridgeCustody.sol";
import {SvmBridgeVotes} from "../src/SvmBridgeVotes.sol";
import {SvmBridgeSets} from "../src/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "../src/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "../src/SvmBridgeTokens.sol";
import {SvmBridgeFees} from "../src/SvmBridgeFees.sol";
import {BridgeMinter} from "../src/BridgeMinter.sol";
import {BridgeVault} from "../src/BridgeVault.sol";

/// @dev The contracts as they are, but as whichever release a test needs: only the next one is accepted as an upgrade.
abstract contract Release {
    uint256 private immutable _release;

    constructor(uint256 release) {
        _release = release;
    }

    function _get() private view returns (uint256) {
        return _release;
    }

    /// @dev bridgeRelease() is pure, and an immutable can't be read there directly.
    function _number() internal pure returns (uint256) {
        function() view returns (uint256) from = _get;
        function() pure returns (uint256) to;
        assembly {
            to := from
        }
        return to();
    }
}

contract HubRelease is Release, SvmBridgeHub {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract CustodyRelease is Release, SvmBridgeCustody {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract VotesRelease is Release, SvmBridgeVotes {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract SetsRelease is Release, SvmBridgeSets {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract RpcsRelease is Release, SvmBridgeRpcs {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract TokensRelease is Release, SvmBridgeTokens {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract FeesRelease is Release, SvmBridgeFees {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract MinterRelease is Release, BridgeMinter {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}

contract VaultRelease is Release, BridgeVault {
    constructor(uint256 release) Release(release) {}

    function bridgeRelease() external pure override returns (uint256) {
        return _number();
    }
}
