// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {BridgeTypes} from "../../../src/lib/BridgeTypes.sol";
import {RollingNet} from "../../../src/lib/RollingNet.sol";
import {Upgradable} from "../../../src/Upgradable.sol";
import {WrappedToken} from "../../../src/WrappedToken.sol";

/// @title Holds everything locked on SteemVM: STEEM, SBD, SHERPA, later tokens and the fees.
/// Tokens whose home is BNB Chain are wrapped here: it mints them on arrival and burns them on the way out.
/// It obeys one controller, the hub. Only the gov module address, which has no private key, can change
/// the controller, so that takes a chain upgrade. The caps and daily limits, if validators set any, are enforced
/// here.
contract CustodyWrongEnum is Upgradable, ReentrancyGuard {
    using SafeERC20 for IERC20;
    using RollingNet for RollingNet.Window;

    enum AssetKind {
        None,
        Frozen,
        Steem,
        Home, // an ERC-20 from SteemVM: locked and released
        Wrapped // from BNB Chain: burned and minted
    }

    struct Limits {
        uint256 cap; // most that can be locked (or minted) in total
        uint256 dailyLimit; // most that can be released (or minted), net of what comes in, per rolling 24 h
        uint256 nextCap; // a raise that is still waiting
        uint256 nextDailyLimit;
        uint64 capAt; // when the raise takes effect; 0 = none waiting
        uint64 dailyLimitAt;
    }

    uint256 internal constant PAYOUT_GAS = 100_000;

    // Storage: add new variables at the end only.
    address public gov;
    uint256 public raiseDelay;
    address public controller;
    uint256 public lastId; // withdrawal counter; never resets, whatever happens to the hub
    uint32[] internal _assets;
    mapping(address recipient => uint256) public unclaimed; // STEEM a recipient didn't accept
    mapping(uint32 asset => AssetKind) public kindOf;
    mapping(uint32 asset => address) public tokenOf; // zero = STEEM
    mapping(uint32 asset => uint256) public locked; // zero for wrapped tokens
    mapping(uint32 asset => uint256) public fees; // held for whoever earned them; for STEEM also the messenger fees
    mapping(uint32 asset => Limits) internal _limits;
    mapping(uint32 asset => RollingNet.Window) internal _net; // released minus locked

    event AssetAdded(uint32 indexed asset, address indexed token, AssetKind kind, uint256 cap, uint256 dailyLimit);
    event Locked(uint256 indexed id, uint32 indexed asset, address indexed from, uint256 amount);
    event Released(uint32 indexed asset, address indexed to, uint256 amount);
    event Unclaimed(address indexed to, uint256 amount);
    event Claimed(address indexed recipient, address indexed to, uint256 amount);
    event FeePaid(uint32 indexed asset, address indexed to, uint256 amount);
    event CapSet(uint32 indexed asset, uint256 value, uint256 effectiveAt);
    event DailyLimitSet(uint32 indexed asset, uint256 value, uint256 effectiveAt);
    event RaisesCancelled();
    event ControllerChanged(address indexed from, address indexed to);

    error OnlyController();
    error OnlyGov();
    error BadAsset();
    error BadAmount();
    error CapExceeded();
    error DailyLimitExceeded();
    error TransferFailed();
    error NotEnoughGas();

    modifier onlyController() {
        if (msg.sender != controller) revert OnlyController();
        _;
    }

    function init(
        address controller_,
        address gov_,
        uint256 raiseDelay_,
        address[] calldata tokens, // assets 0, 1, …; the first is STEEM
        uint256[] calldata caps,
        uint256[] calldata dailyLimits,
        bool[] calldata wrapped // from BNB: the token list, set up next, creates them at exactly these addresses
    ) external initializer {
        controller = controller_;
        gov = gov_;
        raiseDelay = BridgeTypes.checkWait(raiseDelay_, BridgeTypes.MIN_VOTE_WAIT);
        for (uint32 a; a < tokens.length; ++a) {
            if ((a == BridgeTypes.STEEM) != (tokens[a] == address(0))) revert BadAsset();
            AssetKind kind = wrapped[a] ? AssetKind.Wrapped : AssetKind.Home;
            _add(a, tokens[a], a == BridgeTypes.STEEM ? AssetKind.Steem : kind, caps[a], dailyLimits[a]);
        }
        emit ControllerChanged(address(0), controller_);
    }

    function bridgePart() external pure override returns (bytes32) {
        return "custody";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    /// @notice Accepts a token that validators listed. An asset is added once and never changes its token.
    function addAsset(uint32 asset, address token, bool home, uint256 cap, uint256 dailyLimit)
        external
        onlyController
    {
        if (token == address(0)) revert BadAsset();
        _add(asset, token, home ? AssetKind.Home : AssetKind.Wrapped, cap, dailyLimit);
    }

    /// @notice Locks `amount` from `from` (burns it, if it's a wrapped token), takes `bridgeFee` of the same
    /// token on top, and gives the withdrawal its id. For STEEM, msg.value is both plus the messenger fee. For
    /// tokens it's the messenger fee alone, and `from` must have approved this contract unless the token is a
    /// wrapped one.
    function lock(uint32 asset, address from, uint256 amount, uint256 bridgeFee, uint256 messengerFee)
        external
        payable
        onlyController
        nonReentrant
        returns (uint256 id)
    {
        AssetKind kind = _known(asset);
        uint256 total = amount + bridgeFee;
        if (amount == 0 || msg.value != (kind == AssetKind.Steem ? total + messengerFee : messengerFee)) {
            revert BadAmount();
        }
        if (kind != AssetKind.Wrapped) {
            if (locked[asset] + amount > capOf(asset)) revert CapExceeded();
            locked[asset] += amount;
        }
        fees[BridgeTypes.STEEM] += messengerFee;
        fees[asset] += bridgeFee;
        _net[asset].add(-int256(amount));
        id = ++lastId;
        if (kind == AssetKind.Home) {
            IERC20 token = IERC20(tokenOf[asset]);
            uint256 before = token.balanceOf(address(this));
            token.safeTransferFrom(from, address(this), total);
            if (token.balanceOf(address(this)) - before != total) revert BadAmount();
        } else if (kind == AssetKind.Wrapped) {
            WrappedToken(tokenOf[asset]).burn(from, total);
            if (bridgeFee != 0) WrappedToken(tokenOf[asset]).mint(address(this), bridgeFee);
        }
        emit Locked(id, asset, from, amount);
    }

    /// @notice Sends locked funds to `to`, or mints a wrapped token, within the daily limit. A recipient of
    /// STEEM gets PAYOUT_GAS and no more, so it can't burn the gas of whoever pays out. If it needs more or
    /// refuses, its STEEM waits here until it calls `claim`.
    function release(uint32 asset, address to, uint256 amount) external onlyController nonReentrant {
        AssetKind kind = _known(asset);
        if (kind != AssetKind.Wrapped) locked[asset] -= amount; // reverts if more than is locked
        _net[asset].add(int256(amount));
        if (_net[asset].sum() > int256(dailyLimitOf(asset))) revert DailyLimitExceeded();
        if (kind == AssetKind.Steem) {
            // Without this, a caller could make a good transfer fail by sending too little gas.
            if (gasleft() < PAYOUT_GAS + PAYOUT_GAS / 32 + 60_000) revert NotEnoughGas();
            if (!_send(to, amount, PAYOUT_GAS)) {
                unclaimed[to] += amount;
                emit Unclaimed(to, amount);
            }
        } else if (kind == AssetKind.Home) {
            IERC20(tokenOf[asset]).safeTransfer(to, amount);
        } else {
            WrappedToken token = WrappedToken(tokenOf[asset]);
            if (token.totalSupply() + amount > capOf(asset)) revert CapExceeded();
            token.mint(to, amount);
        }
        emit Released(asset, to, amount);
    }

    /// @notice Sends the caller the STEEM a payout couldn't deliver, to any address it names.
    function claim(address to) external nonReentrant {
        uint256 amount = unclaimed[msg.sender];
        if (amount == 0) revert BadAmount();
        unclaimed[msg.sender] = 0;
        if (!_send(to, amount, gasleft())) revert TransferFailed();
        emit Claimed(msg.sender, to, amount);
    }

    /// @notice Adds STEEM to the fee balance (a raised messenger fee).
    function addFees() external payable onlyController {
        fees[BridgeTypes.STEEM] += msg.value;
    }

    function payFee(uint32 asset, address to, uint256 amount) external onlyController nonReentrant {
        AssetKind kind = _known(asset);
        fees[asset] -= amount;
        if (kind != AssetKind.Steem) IERC20(tokenOf[asset]).safeTransfer(to, amount);
        else if (!_send(to, amount, PAYOUT_GAS)) revert TransferFailed();
        emit FeePaid(asset, to, amount);
    }

    /// @notice Lowering is immediate and drops a waiting raise. Raising waits `raiseDelay`.
    function setCap(uint32 asset, uint256 value) external onlyController {
        _known(asset);
        Limits storage l = _limits[asset];
        l.cap = capOf(asset);
        (l.nextCap, l.capAt) = (0, 0);
        uint256 at = block.timestamp;
        if (value > l.cap) {
            at += raiseDelay;
            (l.nextCap, l.capAt) = (value, uint64(at));
        } else {
            l.cap = value;
        }
        emit CapSet(asset, value, at);
    }

    /// @notice Same rules as setCap.
    function setDailyLimit(uint32 asset, uint256 value) external onlyController {
        _known(asset);
        Limits storage l = _limits[asset];
        l.dailyLimit = dailyLimitOf(asset);
        (l.nextDailyLimit, l.dailyLimitAt) = (0, 0);
        uint256 at = block.timestamp;
        if (value > l.dailyLimit) {
            at += raiseDelay;
            (l.nextDailyLimit, l.dailyLimitAt) = (value, uint64(at));
        } else {
            l.dailyLimit = value;
        }
        emit DailyLimitSet(asset, value, at);
    }

    /// @notice A pause stops every raise that is still waiting.
    function cancelRaises() external onlyController {
        for (uint256 i; i < _assets.length; ++i) {
            uint32 a = _assets[i];
            Limits storage l = _limits[a];
            (l.cap, l.dailyLimit) = (capOf(a), dailyLimitOf(a));
            (l.nextCap, l.nextDailyLimit, l.capAt, l.dailyLimitAt) = (0, 0, 0, 0);
        }
        emit RaisesCancelled();
    }

    /// @notice Only a chain upgrade can act as the gov module address.
    function setController(address next) external {
        if (msg.sender != gov) revert OnlyGov();
        emit ControllerChanged(controller, next);
        controller = next;
    }

    function assets() external view returns (uint32[] memory) {
        return _assets;
    }

    function capOf(uint32 asset) public view returns (uint256) {
        Limits storage l = _limits[asset];
        return l.capAt != 0 && block.timestamp >= l.capAt ? l.nextCap : l.cap;
    }

    function dailyLimitOf(uint32 asset) public view returns (uint256) {
        Limits storage l = _limits[asset];
        return l.dailyLimitAt != 0 && block.timestamp >= l.dailyLimitAt ? l.nextDailyLimit : l.dailyLimit;
    }

    function limits(uint32 asset) external view returns (Limits memory) {
        return _limits[asset];
    }

    /// @notice Released minus locked over the last 24 hours. Negative when more came in.
    function netReleased(uint32 asset) external view returns (int256) {
        return _net[asset].sum();
    }

    function _known(uint32 asset) private view returns (AssetKind kind) {
        kind = kindOf[asset];
        if (kind == AssetKind.None) revert BadAsset();
    }

    function _add(uint32 asset, address token, AssetKind kind, uint256 cap, uint256 dailyLimit) private {
        if (kindOf[asset] != AssetKind.None || cap > BridgeTypes.MAX_AMOUNT || dailyLimit > cap) revert BadAsset();
        kindOf[asset] = kind;
        tokenOf[asset] = token;
        _limits[asset].cap = cap;
        _limits[asset].dailyLimit = dailyLimit;
        _assets.push(asset);
        emit AssetAdded(asset, token, kind, cap, dailyLimit);
    }

    /// @dev Ignores what the recipient returns: copying a long answer would cost the caller gas.
    function _send(address to, uint256 amount, uint256 gasLimit) private returns (bool ok) {
        assembly ("memory-safe") {
            ok := call(gasLimit, to, amount, 0, 0, 0, 0)
        }
    }
}
