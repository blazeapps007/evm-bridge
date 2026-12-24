// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";

/// @title Code that runs behind a BridgeProxy.
///
/// It takes no constructor arguments: settings are in storage, set once by `init`. So the same source always gives the
/// same code hash, and validators can check what they vote for. Storage may only grow at the end: check-storage.sh
/// compares it with the last release.
abstract contract Upgradable is Initializable {
    constructor() {
        _disableInitializers(); // the code's own address is never set up, so it can't be used
    }

    /// @notice Which contract this is. A proxy refuses code for another one.
    function bridgePart() external pure virtual returns (bytes32);

    /// @notice Runs once, right after an upgrade to this code. A version that has to change storage overrides this
    /// with `reinitializer(<version>)`; anyone can call it again, and it must then do nothing or revert.
    function onUpgrade() external virtual {}
}
