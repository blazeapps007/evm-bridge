// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {BridgeTypes} from "./lib/BridgeTypes.sol";
import {Upgradable} from "./Upgradable.sol";
import {WrappedToken} from "./WrappedToken.sol";

/// @title Holds the tokens whose home is BNB Chain while their wrapped versions exist on SteemVM.
/// BridgeMinter is its only controller. It also creates the wrapped tokens,
/// but hands each one over at once and can't mint.
contract BridgeVault is Upgradable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    // Storage: add new variables at the end only.
    address public controller;
    mapping(address token => uint256) public locked;

    error OnlyController();
    error BadController();
    error BadAmount();

    modifier onlyController() {
        if (msg.sender != controller) revert OnlyController();
        _;
    }

    function init(address controller_) external initializer {
        if (controller_ == address(0)) revert BadController();
        controller = controller_;
    }

    function bridgePart() external pure override returns (bytes32) {
        return "vault";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 2;
    }

    /// @notice Takes `amount` from `from`, which must have approved this contract. Refuses tokens that take a
    /// fee on transfers: exactly `amount` must arrive.
    function lock(address token, address from, uint256 amount) external onlyController nonReentrant {
        locked[token] += amount;
        uint256 before = IERC20(token).balanceOf(address(this));
        IERC20(token).safeTransferFrom(from, address(this), amount);
        if (IERC20(token).balanceOf(address(this)) - before != amount) revert BadAmount();
    }

    function release(address token, address to, uint256 amount) external onlyController nonReentrant {
        locked[token] -= amount; // reverts if more than is locked
        IERC20(token).safeTransfer(to, amount);
    }

    /// @notice Creates a wrapped token with the asset ID as CREATE2 salt; only the controller can mint it. SteemVM
    /// works out the same address, so WrappedToken may not change in one of the two alone.
    function createWrapped(uint32 asset, string calldata name, string calldata symbol, uint8 decimals)
        external
        onlyController
        returns (address)
    {
        (string memory full, string memory short) = BridgeTypes.awayNames(name, symbol);
        WrappedToken t = new WrappedToken{salt: bytes32(uint256(asset))}(full, short, decimals);
        t.setMinter(msg.sender);
        return address(t);
    }
}
