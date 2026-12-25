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
/// can't upgrade itself anymore. BNB Chain has no such way out, so BridgeMinter tries its successor before it switches.
///
/// Whoever deploys a proxy decides what its constructor runs, and could leave rights behind that nobody sees later. So
/// check the transaction that created it: `bridge verify-deployment` does.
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
        // The last way out may also go back to an older release.
        if (msg.sender == _gov ? _read(next, Upgradable.bridgePart.selector) != _part : !acceptsCode(next)) {
            revert BadCode();
        }
        ERC1967Utils.upgradeToAndCall(next, abi.encodeCall(Upgradable.onUpgrade, ()));
    }

    function mayUpgrade(address who) public view returns (bool) {
        return who != address(0) && (who == _upgrader || who == _gov);
    }

    /// @notice Who can change the code: `upgrader` by vote, `gov` through a chain upgrade (zero on BNB Chain).
    function proxyRights() external view returns (address upgrader, address gov, bytes32 part) {
        return (_upgrader, _gov, _part);
    }

    /// @notice Whether `next` is code for this contract, and not for another part of the bridge, and the release after
    /// the one in use. The code in use counts too: a vote for it cancels an upgrade. An ordinary account that delegates to
    /// such code (EIP-7702, 23 bytes) doesn't: its owner can change that at any time.
    function acceptsCode(address next) public view returns (bool) {
        address now_ = _implementation();
        return next == now_
            || (next.code.length > 23 && _read(next, Upgradable.bridgePart.selector) == _part
                && uint256(_read(next, Upgradable.bridgeRelease.selector))
                    == uint256(_read(now_, Upgradable.bridgeRelease.selector)) + 1);
    }

    /// @dev Zero if it isn't answered with one word.
    function _read(address code, bytes4 what) private view returns (bytes32) {
        (bool ok, bytes memory out) = code.staticcall(abi.encodeWithSelector(what));
        return ok && out.length == 32 ? bytes32(out) : bytes32(0);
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
