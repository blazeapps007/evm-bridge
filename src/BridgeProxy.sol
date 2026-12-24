// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Proxy} from "@openzeppelin/contracts/proxy/Proxy.sol";
import {ERC1967Utils} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Utils.sol";
import {Upgradable} from "./Upgradable.sol";

/// @title The fixed address in front of one bridge contract. It keeps the storage and the funds, and runs code from
/// another contract, which validators can replace by vote.
///
/// Nobody holds an upgrade key. On BNB Chain only BridgeMinter can change the code, its own included, and it does so
/// when 75% of the weight signed for it and the wait is over. On SteemVM the hub does the same, and the gov module
/// address can too: it has no private key, so only a chain upgrade can act as it. That's the way out if a faulty hub
/// can't upgrade itself anymore.
///
/// The functions here come before those of the code behind it, so none of that may use the same names.
contract BridgeProxy is Proxy {
    address internal immutable _upgrader;
    address internal immutable _gov;
    bytes32 internal immutable _part;

    error NotUpgrader();
    error BadCode();

    /// @param upgrader The hub or BridgeMinter; zero if this proxy is that contract itself.
    /// @param gov Zero on BNB Chain.
    /// @param init The call that sets the contract up. It runs here, so nobody can come first.
    constructor(address code, address upgrader, address gov, bytes memory init) {
        _upgrader = upgrader == address(0) ? address(this) : upgrader;
        _gov = gov;
        _part = Upgradable(code).bridgePart();
        ERC1967Utils.upgradeToAndCall(code, init);
    }

    /// @notice Runs `next` from now on, and lets it bring the storage up to date first.
    function upgradeCode(address next) external {
        if (!mayUpgrade(msg.sender)) revert NotUpgrader();
        if (!acceptsCode(next)) revert BadCode();
        ERC1967Utils.upgradeToAndCall(next, abi.encodeCall(Upgradable.onUpgrade, ()));
    }

    function mayUpgrade(address who) public view returns (bool) {
        return who != address(0) && (who == _upgrader || who == _gov);
    }

    /// @notice Whether `next` is code for this contract, and not for another part of the bridge.
    function acceptsCode(address next) public view returns (bool) {
        if (next.code.length == 0) return false;
        (bool ok, bytes memory out) = next.staticcall(abi.encodeCall(Upgradable.bridgePart, ()));
        return ok && out.length == 32 && bytes32(out) == _part;
    }

    function currentCode() external view returns (address) {
        return _implementation();
    }

    receive() external payable {
        _fallback();
    }

    function _implementation() internal view override returns (address) {
        return ERC1967Utils.getImplementation();
    }
}
