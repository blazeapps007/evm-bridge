// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BridgeTypes} from "./lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "./SvmBridgeCustody.sol";
import {SvmBridgeSets} from "./SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "./SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "./SvmBridgeTokens.sol";
import {BridgeProxy} from "./BridgeProxy.sol";
import {Upgradable} from "./Upgradable.sol";

interface IHubState {
    function paused() external view returns (bool);
    function pausedAt() external view returns (uint64);
    function retired() external view returns (bool);
    function feeBook() external view returns (address);
    function minter() external view returns (address);
}

/// @title The votes of the bridge: what was proposed, and which votes still count. The hub counts the signatures and puts passed votes into effect. Holds no funds.
///
/// A vote is proposed first and signed afterwards, so nobody has to guess its number. What validators sign
/// contains the vote's NONCE: its creation time and its number. BNB compares the time with its own clock, so
/// the number of votes made here doesn't matter there, and old signatures stop working.
contract SvmBridgeVotes is Upgradable {
    struct Action {
        uint8 kind;
        address target;
        uint64 createdAt;
        uint64 passedAt; // when it first reached its threshold
        bool applied; // took effect on the hub
        bool carried; // confirmed on BNB
        uint256 value;
    }

    uint256 internal constant VOTE_LIFETIME = 7 days; // to reach the threshold
    uint256 internal constant PAUSE_VOTE_LIFETIME = 1 days;
    uint256 internal constant USE_LIFETIME = 21 days; // to take effect, counted from the proposal
    uint256 internal constant CARRY_LIFETIME = 14 days; // to reach BNB, which counts the same
    uint256 internal constant REPLACE_AFTER = 1 days; // for one that passed and that nobody could carry
    uint256 internal constant MAX_MIN_USD = 1_000e18;
    uint256 internal constant PER_DAY = 10; // proposals per validator; pausing and unpausing always work

    // Storage: add new variables at the end only.
    address public hub;
    SvmBridgeCustody public custody;
    SvmBridgeSets public sets;
    SvmBridgeRpcs public rpcs;
    SvmBridgeTokens public tokens;
    uint256 public raiseDelay;
    uint256 public upgradeDelay;

    uint256 public pauseNonce; // the latest pause that passed
    uint256 public lifted; // every pause up to this nonce is over

    Action[] internal _actions; // number n is element n - 1
    mapping(bytes32 key => uint256 number) internal _openAction;
    mapping(bytes32 group => uint256 number) internal _latest; // newest that took effect on either chain
    mapping(address validator => uint256) internal _busyUntil;
    uint256 public carriedLift; // the latest pause that BNB knows is over

    event ActionCreated(uint256 indexed number, uint8 indexed kind, address target, uint256 value, address by);

    error OnlyHub();
    error NotValidator();
    error IsRetired();
    error IsPaused();
    error NotPaused();
    error BadAction();
    error NoChange();
    error Unknown();
    error AlreadyDone();
    error Expired();
    error NotPassed();
    error TooEarly();
    error TooMany();

    modifier onlyHub() {
        if (msg.sender != hub) revert OnlyHub();
        _;
    }

    function init(
        address hub_,
        SvmBridgeCustody custody_,
        SvmBridgeSets sets_,
        SvmBridgeRpcs rpcs_,
        SvmBridgeTokens tokens_,
        uint256 raiseDelay_,
        uint256 upgradeDelay_
    ) external initializer {
        (hub, custody, sets, rpcs, tokens) = (hub_, custody_, sets_, rpcs_, tokens_);
        raiseDelay = BridgeTypes.checkWait(raiseDelay_, BridgeTypes.MIN_VOTE_WAIT);
        upgradeDelay = BridgeTypes.checkWait(upgradeDelay_, BridgeTypes.MIN_VOTE_WAIT);
    }

    function bridgePart() external pure override returns (bytes32) {
        return "votes";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 2;
    }

    // ------------------------------------------------------------- validators

    /// @notice Opens a vote. It counts for nothing until validators sign it on the hub, the proposer too.
    /// Messenger changes are proposed through the hub instead. An operator address may propose for its bridge key,
    /// which could have been robbed of the STEEM it needs for gas.
    /// For an unpause, `value` is the nonce of the latest pause it lifts: `pauseNonce`, or a higher one that
    /// only BNB knows.
    function propose(uint8 kind, address target, uint256 value) external returns (uint256 number) {
        address by = _member(msg.sender);
        if (IHubState(hub).retired()) revert IsRetired();
        _check(kind, target, value);
        // One open vote per change, so votes don't split. BNB may refuse one for good, if its own pause came after the
        // proposal; then the same change needs a new vote.
        uint256 same = _openAction[keccak256(abi.encode(kind, target, value))];
        if (same != 0 && isOpen(same)) {
            uint256 passedAt = _actions[same - 1].passedAt;
            if (!_onlyRemote(kind) || passedAt == 0 || block.timestamp < passedAt + REPLACE_AFTER) revert AlreadyDone();
        }
        bool always = kind == BridgeTypes.PAUSE
            || (kind == BridgeTypes.UNPAUSE && value == pauseNonce && IHubState(hub).paused());
        if (!always) _spend(by);
        return _create(kind, target, value, by);
    }

    // -------------------------------------------------------------------- hub

    /// @notice Opens the vote about a messenger that joins or leaves.
    function proposeMessenger(uint8 kind, address messenger, address by) external onlyHub returns (uint256) {
        _spend(by);
        return _create(kind, messenger, 0, by);
    }

    /// @notice Marks a vote as passed. False if it had passed before.
    function pass(uint256 number) external onlyHub returns (bool) {
        Action storage a = _action(number);
        if (a.passedAt != 0) return false;
        a.passedAt = uint64(block.timestamp);
        if (a.kind == BridgeTypes.PAUSE) {
            a.applied = true;
            pauseNonce = _nonce(number, a);
        } else if (a.kind == BridgeTypes.UNPAUSE) {
            if (a.value > lifted) lifted = a.value;
        }
        return true;
    }

    /// @notice Marks a passed vote as in effect on SteemVM, if it still may be. The hub then does it.
    function take(uint256 number) external onlyHub returns (uint8 kind, address target, uint256 value) {
        Action storage a = _action(number);
        if (a.applied) revert AlreadyDone();
        if (a.passedAt == 0) revert NotPassed();
        (kind, target, value) = (a.kind, a.target, a.value);
        bool raise = _isRaise(kind, target, value);
        if (raise && IHubState(hub).paused()) revert IsPaused();
        if (!_counts(number, a)) revert Expired();
        // BNB pays these out, so it goes first. Otherwise something could be locked here that BNB refuses.
        if (raise && !a.carried && custody.kindOf(uint32(uint160(target))) != SvmBridgeCustody.AssetKind.Wrapped) {
            revert TooEarly();
        }
        if (_waits(kind)) {
            if (block.timestamp < a.passedAt + raiseDelay) revert TooEarly();
        } else if (
            // A vote for the code already in use changes nothing, but stops an older upgrade that still waits.
            kind == BridgeTypes.UPGRADE_LOCAL
                && BridgeTypes.codeIn(value) != BridgeProxy(payable(target)).currentCode()
        ) {
            if (block.timestamp < a.passedAt + upgradeDelay) revert TooEarly();
        }
        a.applied = true;
        _latest[_group(kind, target, value)] = number;
    }

    /// @notice Marks a vote as carried to BNB.
    function carry(uint256 number) external onlyHub returns (uint8 kind, address target) {
        Action storage a = _action(number);
        a.carried = true;
        (kind, target) = (a.kind, a.target);
        if (kind == BridgeTypes.UNPAUSE && a.value > carriedLift) carriedLift = a.value;
        bytes32 group = _group(kind, target, a.value);
        if (number > _latest[group]) _latest[group] = number;
    }

    // ------------------------------------------------------------------ reads

    function count() external view returns (uint256) {
        return _actions.length;
    }

    function action(uint256 number) external view returns (Action memory) {
        return _action(number);
    }

    /// @notice What stands for this vote in the signatures: its creation time and its number.
    function nonceOf(uint256 number) external view returns (uint256) {
        return _nonce(number, _action(number));
    }

    /// @notice The EIP-712 struct hash validators sign.
    function structHash(uint256 number) public view returns (bytes32) {
        Action storage a = _action(number);
        return BridgeTypes.hashAction(_nonce(number, a), a.kind, a.target, a.value);
    }

    /// @notice What to sign, if the vote still accepts signatures. After it passed, more may be needed for BNB.
    function toSign(uint256 number) external view returns (bytes32 hash, uint8 kind) {
        Action storage a = _action(number);
        if (!_counts(number, a) || (a.passedAt == 0 && _late(a))) revert Expired();
        return (structHash(number), a.kind);
    }

    /// @notice Still collecting signatures, or passed and not in effect anywhere yet.
    function isOpen(uint256 number) public view returns (bool) {
        Action storage a = _action(number);
        if (a.applied || a.carried || !_counts(number, a)) return false;
        return a.passedAt != 0 || !_late(a);
    }

    // --------------------------------------------------------------- internal

    function _action(uint256 number) private view returns (Action storage) {
        if (number == 0 || number > _actions.length) revert Unknown();
        return _actions[number - 1];
    }

    function _nonce(uint256 number, Action storage a) private view returns (uint256) {
        return BridgeTypes.nonceAt(a.createdAt, number);
    }

    function _late(Action storage a) private view returns (bool) {
        return block.timestamp
            > a.createdAt + (a.kind == BridgeTypes.PAUSE ? PAUSE_VOTE_LIFETIME : VOTE_LIFETIME);
    }

    /// @dev False once something newer took its place, or it's simply too old. BNB decides the same way.
    function _counts(uint256 number, Action storage a) private view returns (bool) {
        if (block.timestamp > a.createdAt + (_onlyRemote(a.kind) ? CARRY_LIFETIME : USE_LIFETIME)) return false;
        if (a.kind == BridgeTypes.PAUSE) return _nonce(number, a) > lifted;
        if (a.kind == BridgeTypes.UNPAUSE) return a.value >= pauseNonce;
        // A pause ends everything that waits and was proposed before it: whoever passed it may have used stolen keys.
        // An upgrade proposed later works while paused.
        bool ends = a.kind == BridgeTypes.UPGRADE_LOCAL || a.kind == BridgeTypes.UPGRADE_REMOTE || _waits(a.kind)
            || _isRaise(a.kind, a.target, a.value);
        if (ends && a.createdAt <= IHubState(hub).pausedAt()) return false;
        return number >= _latest[_group(a.kind, a.target, a.value)];
    }

    /// @dev Votes about the same thing. Only the newest one in effect counts.
    function _group(uint8 kind, address target, uint256 value) private pure returns (bytes32) {
        if (kind == BridgeTypes.REMOVE_MESSENGER) kind = BridgeTypes.ADD_MESSENGER;
        else if (kind == BridgeTypes.REMOVE_RPC) kind = BridgeTypes.ADD_RPC;
        return keccak256(abi.encode(kind, target, kind == BridgeTypes.ADD_RPC ? value : 0));
    }

    /// @dev Settings that wait `raiseDelay` whichever way they go.
    function _waits(uint8 kind) private pure returns (bool) {
        return kind == BridgeTypes.ADD_RPC || kind == BridgeTypes.SET_MESSENGER_MIN_BALANCE
            || kind == BridgeTypes.SET_BRIDGE_FEE;
    }

    /// @dev Votes that do nothing here until BNB has them.
    function _onlyRemote(uint8 kind) private pure returns (bool) {
        return kind == BridgeTypes.ADD_MESSENGER || kind == BridgeTypes.REMOVE_MESSENGER
            || kind == BridgeTypes.UPGRADE_REMOTE || kind == BridgeTypes.ADD_TOKEN;
    }

    function _isRaise(uint8 kind, address target, uint256 value) private view returns (bool) {
        uint32 asset = uint32(uint160(target));
        return (kind == BridgeTypes.SET_CAP && value > custody.capOf(asset))
            || (kind == BridgeTypes.SET_DAILY_LIMIT && value > custody.dailyLimitOf(asset));
    }

    /// @dev The signer in the active set that this address is, or operates.
    function _member(address who) private view returns (address) {
        (address signer, uint16 weight) = sets.memberOf(who);
        if (weight != 0) return signer;
        SvmBridgeSets.SetData memory s = sets.getSet(sets.activeHash());
        for (uint256 i; i < s.operators.length; ++i) {
            if (s.operators[i] == who) return s.signers[i];
        }
        revert NotValidator();
    }

    /// @dev Ten at once, then one every 2.4 hours. More would only slow every oracle down.
    function _spend(address by) private {
        uint256 at = _busyUntil[by] > block.timestamp ? _busyUntil[by] : block.timestamp;
        at += 1 days / PER_DAY;
        if (at > block.timestamp + 1 days) revert TooMany();
        _busyUntil[by] = at;
    }

    function _create(uint8 kind, address target, uint256 value, address by) private returns (uint256 number) {
        _actions.push(Action(kind, target, uint64(block.timestamp), 0, false, false, value));
        number = _actions.length;
        _openAction[keccak256(abi.encode(kind, target, value))] = number;
        emit ActionCreated(number, kind, target, value, by);
    }

    function _check(uint8 kind, address target, uint256 value) private view {
        if (kind == BridgeTypes.PAUSE) {
            if (target != address(0) || value != 0) revert BadAction();
        } else if (kind == BridgeTypes.UNPAUSE) {
            if (target != address(0) || value < pauseNonce || BridgeTypes.timeOf(value) > block.timestamp) {
                revert BadAction();
            }
            // While SteemVM runs, only a pause it doesn't know can be lifted, or one that BNB may still be in: nobody
            // carried the last unpause.
            if (!IHubState(hub).paused() && (value < lifted || value <= carriedLift)) revert NotPaused();
        } else if (kind >= BridgeTypes.SET_CAP && kind <= BridgeTypes.SET_MIN_AMOUNT) {
            if (!tokens.isListed(uint160(target)) || value > BridgeTypes.MAX_AMOUNT) revert BadAction();
            if (kind == BridgeTypes.SET_MIN_AMOUNT && value > custody.dailyLimitOf(uint32(uint160(target)))) {
                revert BadAction();
            }
            // Nothing could come back through a limit below the minimum.
            if (kind == BridgeTypes.SET_DAILY_LIMIT && value < tokens.minAmountOf(uint32(uint160(target)))) {
                revert BadAction();
            }
            if (_isRaise(kind, target, value) && IHubState(hub).paused()) revert IsPaused();
        } else if (kind == BridgeTypes.ADD_TOKEN) {
            if (!tokens.canList(uint160(target), bytes32(value))) revert BadAction();
        } else if (kind == BridgeTypes.SET_TOKEN_OPEN) {
            if (!tokens.isListed(uint160(target)) || value > 1) revert BadAction();
            if (tokens.isOpen(uint32(uint160(target))) == (value == 1)) {
                // Again only if the last one took effect here and is too old for BNB, where nobody carried it.
                uint256 last = _latest[_group(kind, target, value)];
                if (last == 0) revert NoChange();
                Action storage a = _actions[last - 1];
                if (a.carried || block.timestamp <= a.createdAt + CARRY_LIFETIME) revert NoChange();
            }
        } else if (kind == BridgeTypes.UPGRADE_REMOTE) {
            // The code is on BNB, so only the oracles and BNB itself can check it.
            if (target != IHubState(hub).minter() && target != tokens.remoteVault()) revert BadAction();
            if (BridgeTypes.codeIn(value) == address(0)) revert BadAction();
        } else if (kind == BridgeTypes.UPGRADE_LOCAL) {
            if (
                target != hub && target != address(this) && target != address(custody) && target != address(sets)
                    && target != address(rpcs) && target != address(tokens) && target != IHubState(hub).feeBook()
            ) revert BadAction();
            if (!BridgeProxy(payable(target)).acceptsCode(BridgeTypes.codeIn(value))) revert BadAction();
        } else if (kind == BridgeTypes.SET_MIN_USD) {
            if (target != address(0) || value > MAX_MIN_USD) revert BadAction();
        } else if (kind == BridgeTypes.SET_PRICE_FEED) {
            // Only a price that exists, or none.
            if (!tokens.isListed(uint160(target)) || (value != 0 && tokens.priceNow(bytes32(value)) == 0)) {
                revert BadAction();
            }
        } else if (kind == BridgeTypes.SET_PRICE_RATE) {
            if (!tokens.isListed(uint160(target)) || value == 0 || value > BridgeTypes.MAX_AMOUNT) revert BadAction();
        } else if (kind == BridgeTypes.SET_MESSENGER_MIN_BALANCE) {
            if (target != address(0) || value > BridgeTypes.MAX_AMOUNT) revert BadAction();
        } else if (kind == BridgeTypes.SET_BRIDGE_FEE) {
            if (target != address(0) || value > BridgeTypes.MAX_BRIDGE_FEE) revert BadAction();
        } else if (kind == BridgeTypes.ADD_RPC || kind == BridgeTypes.REMOVE_RPC) {
            if (target != address(0) || !rpcs.canSet(bytes32(value), kind == BridgeTypes.ADD_RPC)) revert BadAction();
        } else {
            revert BadAction(); // messenger changes come from the hub
        }
    }
}
