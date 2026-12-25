// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BridgeTypes} from "../../../src/lib/BridgeTypes.sol";
import {RollingNet} from "../../../src/lib/RollingNet.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {WrappedToken} from "../../../src/WrappedToken.sol";
import {BridgeProxy} from "../../../src/BridgeProxy.sol";
import {BridgeVault} from "../../../src/BridgeVault.sol";
import {Upgradable} from "../../../src/Upgradable.sol";

/// @title The BNB side of the bridge. Mints wrapped tokens (wSTEEM, wSBD, wSHERPA, …) against validator
/// signatures and burns them on the way back. Tokens whose home is BNB Chain are locked in its vault and
/// released instead. It holds no funds itself and has no owner. Only the validators can
/// upgrade it and the vault: 75% sign, everyone can see it wait for `upgradeDelay`, and a pause cancels it.
///
/// The public can only call `returnTokens` and `depositTokens`. Every other write needs a caller on the messenger
/// list AND the validators' signatures (`applySetting`, `applySet` and `applyUpgrade` finish something they already
/// signed). Two exceptions: a new messenger may carry its own approval, and any key in the validator set may carry a pause.
contract MinterNext is Upgradable, ReentrancyGuard {
    using RollingNet for RollingNet.Window;

    struct Asset {
        address token; // the contract on this chain; zero = not listed
        bool home; // this chain is its home: locked and released, not minted
        bool open; // closed: no more deposits of a token from here. Everything else goes on
        address svmToken; // for tokens from SteemVM, the address there
        uint256 cap; // most that can exist here, or be locked
        uint256 dailyLimit; // most paid out, net of what comes in, per rolling 24 h; also the most per transfer
        uint256 minAmount;
    }

    struct AssetState {
        uint32 asset;
        address token;
        uint256 amount; // supply of a wrapped token, or what's locked of a token from here
    }

    struct Delivery {
        uint256 id;
        uint32 asset;
        address to;
        address messenger;
        uint64 blockNumber;
        uint256 amount;
    }

    struct Return {
        uint32 asset;
        address sender;
        address to;
        uint64 blockNumber;
        uint256 amount;
    }

    struct Carried {
        address messenger;
        uint64 blockNumber;
        bytes32 actionHash;
    }

    struct Queued {
        uint8 kind;
        address target;
        uint64 queuedAt;
        uint64 readyAt; // 0 = nothing waiting
        uint256 value;
    }

    struct NextSet {
        bytes32 hash;
        uint64 nonce;
        uint64 readyAt; // 0 = nothing waiting
        address carrier;
        uint8 level; // 1 signed by two thirds, 2 by 75%, 3 by 90%
    }

    struct NextUpgrade {
        uint256 nonce;
        address target; // this contract or the vault
        uint64 readyAt; // 0 = nothing waiting
        address code;
    }

    struct ActionView {
        uint256 nonce;
        address messenger; // zero = not carried yet
        uint64 blockNumber;
        bytes32 actionHash;
    }

    /// @dev Everything an oracle needs, from one block and in one request.
    struct Snapshot {
        uint64 setNonce;
        uint64 setBlock;
        address setCarrier;
        bytes32 setHash;
        NextSet nextSet;
        bool paused;
        uint64 pausedAt;
        uint256 lastPause;
        NextUpgrade nextUpgrade;
        AssetState[] assets;
        Return[] returned;
        Delivery[] deliveries;
        ActionView[] actions;
    }

    /// @dev How far SteemVM's clock may be ahead of this chain's.
    uint256 internal constant CLOCK_SKEW = 1 hours;
    /// @dev How long a signed action or validator set works, counted from its proposal on SteemVM.
    uint256 internal constant ACTION_LIFETIME = 14 days;
    /// @dev A pause nobody carried must not surprise anyone after the bridge was unpaused, which takes 48 hours.
    uint256 internal constant PAUSE_LIFETIME = 2 days;

    // Storage: add new variables at the end only.
    BridgeVault public vault;
    address public svmHub;
    address public svmCustody;
    uint64 public svmChainId;
    uint256 public raiseDelay;
    uint256 public unpauseDelay;
    uint256 public upgradeDelay;
    uint256 public setDelay;
    bytes32 public domainSeparator;

    // The validator set, stored as a hash; callers pass the full set.
    uint64 public setNonce;
    uint64 public setBlock;
    address public setCarrier;
    bytes32 public setHash;
    NextSet public nextSet; // signed, and waiting so that validators can stop a set they never made

    bool public paused;
    uint64 public pausedAt;
    uint256 public lifted; // every pause up to this nonce is over
    NextUpgrade public nextUpgrade;
    address[] internal _messengers;
    mapping(address => uint256 indexPlusOne) internal _messengerIndex;

    uint32[] internal _assetIds;
    mapping(uint32 asset => Asset) public assets;
    mapping(address token => bool) internal _known; // every listed token's address on this chain
    mapping(address token => bool) internal _knownSvm; // and on SteemVM, for tokens from there
    mapping(uint32 asset => RollingNet.Window) internal _net; // minted minus returned
    mapping(uint256 id => uint256 indexPlusOne) internal _deliveryIndex;
    Delivery[] internal _deliveries;
    Return[] internal _returns; // return number n is element n - 1
    mapping(uint256 nonce => Carried) public carried;
    mapping(uint256 nonce => Queued) public queued;
    mapping(bytes32 group => uint256) public lastNonce;
    uint256 public maxAge;
    mapping(uint256 id => uint64) public requestedAt;
    bytes32 internal constant DELIVER_NEXT = keccak256("Deliver(uint256 id,uint32 asset,address to,uint256 amount,uint64 createdAt)");

    function onUpgrade() external override reinitializer(2) {
        maxAge = 365 days;
    }

    function deliverNext(uint256 id, uint32 asset, address to, uint256 amount, uint64 createdAt, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs)
        external
        onlyMessenger
        nonReentrant
    {
        if (block.timestamp > createdAt + maxAge) revert Expired();
        requestedAt[id] = createdAt;
        _deliver(id, asset, to, amount, keccak256(abi.encode(DELIVER_NEXT, id, asset, to, amount, createdAt)), set, sigs);
    }


    event Delivered(uint256 indexed id, uint32 indexed asset, address indexed to, uint256 amount, address messenger);
    event Returned(uint256 indexed number, uint32 indexed asset, address indexed sender, address to, uint256 amount);
    event ValidatorSetQueued(uint64 indexed nonce, bytes32 setHash, uint256 readyAt, address messenger);
    event ValidatorSetUpdated(uint64 indexed nonce, bytes32 setHash, address messenger);
    event ActionCarried(uint256 indexed nonce, uint8 indexed kind, address target, uint256 value, address messenger);
    event SettingApplied(uint256 indexed nonce, uint8 indexed kind, address target, uint256 value);
    event UpgradeQueued(uint256 indexed nonce, address indexed target, address code, uint256 readyAt, address messenger);
    event UpgradeApplied(uint256 indexed nonce, address indexed target, address code);
    event TokenAdded(uint32 indexed asset, address indexed token, bool home, string symbol);
    event MessengerAdded(address indexed messenger);
    event MessengerRemoved(address indexed messenger);
    event Paused(uint256 indexed nonce);
    event Unpaused(uint256 indexed nonce);

    error OnlyMessenger();
    error AlreadyDelivered();
    error IsPaused();
    error NotPaused();
    error WrongSet();
    error BadSet();
    error BadSignatureOrder();
    error NotEnoughWeight(uint256 have, uint256 need);
    error StaleNonce();
    error Expired();
    error AlreadyQueued();
    error BadKind();
    error BadAsset();
    error Closed();
    error BadAmount();
    error BadRecipient();
    error BadTarget();
    error CapExceeded();
    error DailyLimitExceeded();
    error NotReady();

    modifier onlyMessenger() {
        if (!isMessenger(msg.sender)) revert OnlyMessenger();
        _;
    }

    /// @param vault_ Deployed just before, with this contract as its controller.
    /// @param first The tokens listed from the start, with the IDs 0, 1, ….
    function init(
        BridgeTypes.ValidatorSet calldata set,
        BridgeVault vault_,
        address svmHub_,
        address svmCustody_,
        uint64 svmChainId_,
        BridgeTypes.Token[] calldata first,
        uint256[4] calldata delays // raise, unpause, upgrade, set update
    ) external initializer {
        if (
            svmHub_ == address(0) || svmCustody_ == address(0) || svmChainId_ == 0 || svmChainId_ == block.chainid
                || vault_.controller() != address(this)
        ) revert BadTarget();
        (vault, svmHub, svmCustody, svmChainId) = (vault_, svmHub_, svmCustody_, svmChainId_);
        raiseDelay = BridgeTypes.checkWait(delays[0], BridgeTypes.MIN_VOTE_WAIT);
        unpauseDelay = BridgeTypes.checkWait(delays[1], BridgeTypes.MIN_VOTE_WAIT);
        upgradeDelay = BridgeTypes.checkWait(delays[2], BridgeTypes.MIN_VOTE_WAIT);
        setDelay = BridgeTypes.checkWait(delays[3], BridgeTypes.MIN_SET_WAIT);
        domainSeparator = BridgeTypes.minterDomain(block.chainid, address(this));
        _checkSet(set);
        setNonce = set.nonce;
        setBlock = uint64(block.number);
        setHash = BridgeTypes.setHash(set);
        for (uint32 i; i < first.length; ++i) {
            _addToken(i, first[i]);
        }
        emit ValidatorSetUpdated(set.nonce, setHash, address(0));
    }

    function bridgePart() external pure override returns (bytes32) {
        return "minter";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    // ------------------------------------------------------------------ users

    /// @notice Burns the caller's own wrapped tokens. The validators then release the same amount to
    /// `svmRecipient` on SteemVM; there is nothing to claim.
    function returnTokens(uint32 asset, uint256 amount, address svmRecipient)
        external
        nonReentrant
        returns (uint256 number)
    {
        Asset storage a = _asset(asset);
        if (a.home) revert BadAsset();
        number = _toSvm(asset, a, amount, svmRecipient);
        WrappedToken(a.token).burn(msg.sender, amount);
    }

    /// @notice Locks a token whose home is this chain, such as USDT once it's listed. The caller first approves
    /// the vault. The validators then mint the wrapped token to `svmRecipient` on SteemVM.
    function depositTokens(uint32 asset, uint256 amount, address svmRecipient)
        external
        nonReentrant
        returns (uint256 number)
    {
        Asset storage a = _asset(asset);
        if (!a.home) revert BadAsset();
        if (!a.open) revert Closed();
        if (vault.locked(a.token) + amount > a.cap) revert CapExceeded();
        number = _toSvm(asset, a, amount, svmRecipient);
        vault.lock(a.token, msg.sender, amount);
    }

    // --------------------------------------------------------------- messengers

    /// @notice Mints a signed withdrawal, or releases it if the token's home is this chain. The delivered check
    /// comes first, so a second messenger wastes little gas.
    function deliver(
        uint256 id,
        uint32 asset,
        address to,
        uint256 amount,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external onlyMessenger nonReentrant {
        _deliver(id, asset, to, amount, BridgeTypes.hashDeliver(id, asset, to, amount), set, sigs);
    }

    function _deliver(uint256 id, uint32 asset, address to, uint256 amount, bytes32 h, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs) private {
        if (delivered(id)) revert AlreadyDelivered();
        if (paused) revert IsPaused();
        if (amount == 0) revert BadAmount();
        _verify(
            h, set, sigs, BridgeTypes.THRESHOLD, BridgeTypes.THRESHOLD
        );
        Asset storage a = _asset(asset);
        if (!a.home && WrappedToken(a.token).totalSupply() + amount > a.cap) revert CapExceeded();
        _net[asset].add(int256(amount));
        if (_net[asset].sum() > int256(a.dailyLimit)) revert DailyLimitExceeded();
        _deliveries.push(Delivery(id, asset, to, msg.sender, uint64(block.number), amount));
        _deliveryIndex[id] = _deliveries.length;
        if (a.home) vault.release(a.token, to, amount);
        else WrappedToken(a.token).mint(to, amount);
        emit Delivered(id, asset, to, amount, msg.sender);
    }

    /// @notice Queues the next validator set, signed by the current one. It takes effect with `applySet` after a wait,
    /// so stolen keys can't shut the validators out at once. Works while paused, so that stolen keys can be replaced.
    /// 75% of the weight: after `setDelay`, and a pause cancels it.
    /// 90%: the same, but it survives a pause. A thief with less can't keep deleting the owners' new set.
    /// Two thirds: after 28 days, and a pause cancels it. So a quarter that is gone for good can't lock the bridge.
    /// Only a set with more weight behind it takes the place of the one that waits, or with 90% also a newer one.
    function updateValidatorSet(
        BridgeTypes.ValidatorSet calldata next,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external onlyMessenger {
        if (uint32(next.nonce) != uint32(setNonce) + 1) revert StaleNonce();
        _checkAge(next.nonce, ACTION_LIFETIME);
        _checkSet(next);
        uint256 weight = _verify(
            BridgeTypes.hashSetStruct(next), set, sigs, BridgeTypes.SLOW_SET_THRESHOLD, BridgeTypes.FAST_UNPAUSE_THRESHOLD
        );
        NextSet memory old = nextSet;
        uint8 level = weight >= BridgeTypes.FAST_UNPAUSE_THRESHOLD ? 3 : weight >= BridgeTypes.THRESHOLD ? 2 : 1;
        if (level <= old.level && (level < 3 || next.nonce <= old.nonce)) revert AlreadyQueued();
        uint256 wait = setDelay;
        if (level == 1 && wait < BridgeTypes.slowSetWait()) wait = BridgeTypes.slowSetWait();
        bytes32 h = BridgeTypes.setHash(next);
        uint64 readyAt = uint64(block.timestamp + wait);
        if (h == old.hash && old.readyAt < readyAt) readyAt = old.readyAt; // more signatures don't restart its wait
        nextSet = NextSet(h, next.nonce, readyAt, msg.sender, level);
        emit ValidatorSetQueued(next.nonce, h, readyAt, msg.sender);
    }

    /// @notice Puts the queued validator set into effect once its wait is over.
    function applySet() external onlyMessenger {
        NextSet memory n = nextSet;
        if (n.readyAt == 0 || block.timestamp < n.readyAt) revert NotReady();
        delete nextSet;
        (setNonce, setBlock, setCarrier, setHash) = (n.nonce, uint64(block.number), n.carrier, n.hash);
        emit ValidatorSetUpdated(n.nonce, n.hash, n.carrier);
    }

    /// @notice Lists a token under a new ID, with its limits. Creates the wrapped token if its home is SteemVM.
    function addToken(
        uint256 nonce,
        uint32 asset,
        BridgeTypes.Token calldata token,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external onlyMessenger nonReentrant {
        if (paused) revert IsPaused();
        _action(
            nonce,
            BridgeTypes.ADD_TOKEN,
            BridgeTypes.assetTarget(asset),
            uint256(BridgeTypes.tokenHash(token)),
            set,
            sigs,
            BridgeTypes.THRESHOLD
        );
        _addToken(asset, token);
    }

    /// @notice Changes a cap, daily limit or minimum, or closes and reopens a token. Raising a cap or limit
    /// waits `raiseDelay`; everything else applies at once. A pause ends every raise proposed before it, and
    /// none starts while it lasts.
    function queueSetting(
        uint256 nonce,
        uint8 kind,
        address target,
        uint256 value,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external onlyMessenger {
        if (kind != BridgeTypes.SET_TOKEN_OPEN && (kind < BridgeTypes.SET_CAP || kind > BridgeTypes.SET_MIN_AMOUNT)) {
            revert BadKind();
        }
        if (uint160(target) > type(uint32).max) revert BadAsset();
        Asset storage a = _asset(uint32(uint160(target)));
        if (kind != BridgeTypes.SET_TOKEN_OPEN && value > BridgeTypes.MAX_AMOUNT) revert BadAmount();
        _action(nonce, kind, target, value, set, sigs, BridgeTypes.THRESHOLD);
        bool raise = (kind == BridgeTypes.SET_CAP && value > a.cap)
            || (kind == BridgeTypes.SET_DAILY_LIMIT && value > a.dailyLimit);
        if (raise) {
            if (paused) revert IsPaused();
            if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();
            queued[nonce] =
                Queued(kind, target, uint64(block.timestamp), uint64(block.timestamp + raiseDelay), value);
        } else {
            _applySetting(nonce, kind, target, value);
        }
    }

    /// @notice Queues new code for this contract or the vault. It runs from `applyUpgrade` on, after
    /// `upgradeDelay`. A newer signed upgrade of the same contract takes its place, and one to the code already in use
    /// only cancels. One of the other contract waits until this one is through. A pause ends every upgrade proposed
    /// before it, but one proposed later works while paused: that's how a faulty contract gets fixed.
    function queueUpgrade(
        uint256 nonce,
        address target,
        address code,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external onlyMessenger {
        if (target != address(this) && target != address(vault)) revert BadTarget();
        if (nextUpgrade.readyAt != 0 && nextUpgrade.target != target) revert AlreadyQueued();
        if (!BridgeProxy(payable(target)).acceptsCode(code)) revert BadTarget();
        if (BridgeTypes.timeOf(nonce) <= pausedAt) revert Expired();
        _action(nonce, BridgeTypes.UPGRADE_REMOTE, target, uint160(code), set, sigs, BridgeTypes.THRESHOLD);
        delete nextUpgrade;
        if (code == BridgeProxy(payable(target)).currentCode()) return;
        uint64 readyAt = uint64(block.timestamp + upgradeDelay);
        nextUpgrade = NextUpgrade(nonce, target, readyAt, code);
        emit UpgradeQueued(nonce, target, code, readyAt, msg.sender);
    }

    /// @notice Puts the queued upgrade into effect once its wait is over. New code for this contract first has to show
    /// that it still knows the validators and checks signatures: after a mistake there, no upgrade could repair it.
    function applyUpgrade() external onlyMessenger {
        NextUpgrade memory n = nextUpgrade;
        if (n.readyAt == 0 || block.timestamp < n.readyAt) revert NotReady();
        delete nextUpgrade;
        (bytes32 domain, bytes32 state) = (domainSeparator, _identity(this)); // the upgrade could change both
        BridgeProxy(payable(n.target)).upgradeCode(n.code);
        if (n.target == address(this)) _trySuccessor(domain, state);
        emit UpgradeApplied(n.nonce, n.target, n.code);
    }

    /// @notice Applies a queued raise once its wait is over. A pause cancels waiting raises; a newer signed value for the same setting replaces an older one.
    function applySetting(uint256 nonce) external onlyMessenger {
        Queued memory q = queued[nonce];
        if (q.readyAt == 0 || block.timestamp < q.readyAt) revert NotReady();
        if (lastNonce[_group(q.kind, q.target)] != nonce) revert StaleNonce();
        delete queued[nonce];
        if (paused || pausedAt >= q.queuedAt) revert IsPaused();
        _applySetting(nonce, q.kind, q.target, q.value);
    }

    /// @notice Lists a messenger. The messenger may carry its own approval, so an empty list can be refilled.
    function addMessenger(
        uint256 nonce,
        address messenger,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external {
        if (!isMessenger(msg.sender) && msg.sender != messenger) revert OnlyMessenger();
        _action(nonce, BridgeTypes.ADD_MESSENGER, messenger, 0, set, sigs, BridgeTypes.THRESHOLD);
        _addMessenger(messenger);
    }

    /// @notice Takes a messenger off the list. It may carry its own removal, listed or not: if thieves emptied the
    /// list, SteemVM still counts it as a messenger, and it has to leave there before it can join again.
    function removeMessenger(
        uint256 nonce,
        address messenger,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external {
        if (!isMessenger(msg.sender) && msg.sender != messenger) revert OnlyMessenger();
        _action(nonce, BridgeTypes.REMOVE_MESSENGER, messenger, 0, set, sigs, BridgeTypes.THRESHOLD);
        uint256 at = _messengerIndex[messenger];
        if (at != 0) {
            address last = _messengers[_messengers.length - 1];
            _messengers[at - 1] = last;
            _messengerIndex[last] = at;
            _messengers.pop();
            delete _messengerIndex[messenger];
            emit MessengerRemoved(messenger);
        }
    }

    /// @notice 67% of the weight stops the bridge at once. It cancels a waiting upgrade, and a waiting validator set
    /// unless 90% signed that. Pausing again restarts the unpause wait. Any key in the validator set may carry this too: whoever steals 75% of the
    /// keys could otherwise empty the messenger list first.
    function pause(uint256 nonce, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs) external {
        bool allowed = isMessenger(msg.sender);
        for (uint256 i; !allowed && i < set.signers.length; ++i) {
            allowed = set.signers[i] == msg.sender; // `_action` checks that this is the current set
        }
        if (!allowed) revert OnlyMessenger();
        if (nonce <= lifted) revert StaleNonce();
        _action(nonce, BridgeTypes.PAUSE, address(0), 0, set, sigs, BridgeTypes.PAUSE_THRESHOLD);
        if (nextSet.level < 3) delete nextSet;
        delete nextUpgrade;
        paused = true;
        pausedAt = uint64(block.timestamp);
        emit Paused(nonce);
    }

    /// @notice 75% after `unpauseDelay`, or 90% at once. `pauseNonce` is the latest pause the validators lift.
    /// If another one came after it, this is refused. With 90% it also works while this side runs: a pause that
    /// SteemVM lifted before anyone carried it here then no longer counts.
    function unpause(uint256 nonce, uint256 pauseNonce, BridgeTypes.ValidatorSet calldata set, BridgeTypes.Sig[] calldata sigs)
        external
        onlyMessenger
    {
        if (!paused && pauseNonce <= lifted) revert NotPaused();
        if (pauseNonce < lastPause() || BridgeTypes.timeOf(pauseNonce) > block.timestamp) revert StaleNonce();
        _action(
            nonce,
            BridgeTypes.UNPAUSE,
            address(0),
            pauseNonce,
            set,
            sigs,
            paused && block.timestamp >= pausedAt + unpauseDelay
                ? BridgeTypes.THRESHOLD
                : BridgeTypes.FAST_UNPAUSE_THRESHOLD
        );
        paused = false;
        lifted = pauseNonce;
        emit Unpaused(nonce);
    }

    // ------------------------------------------------------------------ reads

    /// @notice Nonce of the latest pause carried here.
    function lastPause() public view returns (uint256) {
        return lastNonce[_group(BridgeTypes.PAUSE, address(0))];
    }

    function tokenOf(uint32 asset) external view returns (address) {
        return _asset(asset).token;
    }

    function assetIds() external view returns (uint32[] memory) {
        return _assetIds;
    }

    function assetInfo(uint32 asset) external view returns (Asset memory) {
        return assets[asset];
    }

    function isMessenger(address a) public view returns (bool) {
        return _messengerIndex[a] != 0;
    }

    function messengers() external view returns (address[] memory) {
        return _messengers;
    }

    function messengerCount() external view returns (uint256) {
        return _messengers.length;
    }

    function delivered(uint256 id) public view returns (bool) {
        return _deliveryIndex[id] != 0;
    }

    function deliveryCount() external view returns (uint256) {
        return _deliveries.length;
    }

    function returnCount() external view returns (uint256) {
        return _returns.length;
    }

    /// @notice Deliveries in the order they happened, from position `start` (0-based).
    function deliveriesFrom(uint256 start, uint256 max) public view returns (Delivery[] memory out) {
        out = new Delivery[](_span(start, max, _deliveries.length));
        for (uint256 i; i < out.length; ++i) {
            out[i] = _deliveries[start + i];
        }
    }

    /// @notice Return numbers `first`, `first` + 1, … (numbers start at 1).
    function returnsFrom(uint256 first, uint256 max) public view returns (Return[] memory out) {
        if (first == 0) first = 1;
        out = new Return[](_span(first - 1, max, _returns.length));
        for (uint256 i; i < out.length; ++i) {
            out[i] = _returns[first - 1 + i];
        }
    }

    /// @notice The state oracles follow: returns from number `firstReturn`, deliveries from position
    /// `firstDelivery`, at most `max` of each, and what was carried for the action `nonces`.
    function snapshot(uint256 firstReturn, uint256 firstDelivery, uint256 max, uint256[] calldata nonces)
        external
        view
        returns (Snapshot memory s)
    {
        s.setNonce = setNonce;
        s.setBlock = setBlock;
        s.setCarrier = setCarrier;
        s.setHash = setHash;
        s.nextSet = nextSet;
        s.paused = paused;
        s.pausedAt = pausedAt;
        s.lastPause = lastPause();
        s.nextUpgrade = nextUpgrade;
        s.assets = new AssetState[](_assetIds.length);
        for (uint256 i; i < s.assets.length; ++i) {
            uint32 id = _assetIds[i];
            address token = assets[id].token;
            s.assets[i] =
                AssetState(id, token, assets[id].home ? vault.locked(token) : WrappedToken(token).totalSupply());
        }
        s.returned = returnsFrom(firstReturn, max);
        s.deliveries = deliveriesFrom(firstDelivery, max);
        s.actions = new ActionView[](nonces.length);
        for (uint256 i; i < nonces.length; ++i) {
            Carried storage c = carried[nonces[i]];
            s.actions[i] = ActionView(nonces[i], c.messenger, c.blockNumber, c.actionHash);
        }
    }

    /// @notice The weight behind a message in a set of validators. The release before this one tries it before it hands
    /// over, so it has to stay, and to check signatures the same way as everything else.
    function weightOf(
        bytes32 structHash,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs
    ) external view virtual returns (uint256) {
        return _weigh(structHash, set, sigs, BridgeTypes.TOTAL_WEIGHT);
    }

    function netMinted(uint32 asset) external view returns (int256) {
        return _net[asset].sum();
    }

    // --------------------------------------------------------------- internal

    function _span(uint256 start, uint256 max, uint256 length) private pure returns (uint256) {
        if (start >= length) return 0;
        return length - start < max ? length - start : max;
    }

    function _asset(uint32 asset) private view returns (Asset storage a) {
        a = assets[asset];
        if (a.token == address(0)) revert BadAsset();
    }

    /// @dev Records a transfer to SteemVM. The caller then burns or locks the tokens.
    function _toSvm(uint32 asset, Asset storage a, uint256 amount, address svmRecipient)
        private
        returns (uint256 number)
    {
        if (paused) revert IsPaused();
        if (amount == 0 || amount < a.minAmount || amount > a.dailyLimit) revert BadAmount();
        if (
            svmRecipient == address(0) || svmRecipient == svmHub || svmRecipient == svmCustody
                || svmRecipient == address(this) || svmRecipient == a.token || svmRecipient == a.svmToken
        ) revert BadRecipient();
        _returns.push(Return(asset, msg.sender, svmRecipient, uint64(block.number), amount));
        number = _returns.length;
        _net[asset].add(-int256(amount));
        emit Returned(number, asset, msg.sender, svmRecipient, amount);
    }

    function _addToken(uint32 asset, BridgeTypes.Token memory t) private {
        if (assets[asset].token != address(0)) revert BadAsset();
        bool home = t.chainId == block.chainid;
        address token = t.token;
        if (home) {
            if (token.code.length == 0 || IERC20Metadata(token).decimals() != t.decimals) revert BadAsset();
        } else {
            if (t.chainId != svmChainId) revert BadAsset();
            token = vault.createWrapped(asset, t.name, t.symbol, t.decimals);
        }
        _store(
            asset, Asset(token, home, true, home ? address(0) : t.token, t.cap, t.dailyLimit, t.minAmount)
        );
        emit TokenAdded(asset, token, home, t.symbol);
    }

    function _store(uint32 asset, Asset memory a) private {
        if (_known[a.token] || (!a.home && _knownSvm[a.svmToken])) revert BadAsset();
        if (_assetIds.length >= BridgeTypes.MAX_TOKENS || a.cap > BridgeTypes.MAX_AMOUNT || a.dailyLimit > BridgeTypes.MAX_AMOUNT) {
            revert BadAsset();
        }
        _known[a.token] = true;
        if (!a.home) _knownSvm[a.svmToken] = true;
        assets[asset] = a;
        _assetIds.push(asset);
    }

    function _addMessenger(address messenger) private {
        if (messenger == address(0)) revert BadTarget();
        if (_messengerIndex[messenger] == 0) {
            _messengers.push(messenger);
            _messengerIndex[messenger] = _messengers.length;
            emit MessengerAdded(messenger);
        }
    }

    function _applySetting(uint256 nonce, uint8 kind, address target, uint256 value) private {
        Asset storage a = assets[uint32(uint160(target))];
        if (kind == BridgeTypes.SET_CAP) a.cap = value;
        else if (kind == BridgeTypes.SET_DAILY_LIMIT) a.dailyLimit = value;
        else if (kind == BridgeTypes.SET_MIN_AMOUNT) a.minAmount = value;
        else a.open = value == 1;
        emit SettingApplied(nonce, kind, target, value);
    }

    /// @dev Actions about the same thing share a group, and only a higher nonce is accepted. So an old
    /// signed action that nobody carried can't undo a newer one. Pausing and unpausing don't share one: an
    /// unpause names the pause it lifts.
    function _group(uint8 kind, address target) private pure returns (bytes32) {
        if (kind == BridgeTypes.REMOVE_MESSENGER) kind = BridgeTypes.ADD_MESSENGER;
        return keccak256(abi.encode(kind, target));
    }

    function _action(
        uint256 nonce,
        uint8 kind,
        address target,
        uint256 value,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs,
        uint256 need
    ) private {
        // A nonce contains the time of the proposal. One from the future is refused, so nobody can block a
        // group for good. How many votes SteemVM has seen doesn't matter here.
        _checkAge(nonce, kind == BridgeTypes.PAUSE ? PAUSE_LIFETIME : ACTION_LIFETIME);
        bytes32 group = _group(kind, target);
        if (nonce <= lastNonce[group]) revert StaleNonce();
        bytes32 h = BridgeTypes.hashAction(nonce, kind, target, value);
        _verify(h, set, sigs, need, need);
        lastNonce[group] = nonce;
        carried[nonce] = Carried(msg.sender, uint64(block.number), h);
        emit ActionCarried(nonce, kind, target, value, msg.sender);
    }

    /// @dev Something signed on SteemVM contains the time it was made there.
    function _checkAge(uint256 nonce, uint256 lifetime) private view {
        uint256 time = BridgeTypes.timeOf(nonce);
        if (time > block.timestamp + CLOCK_SKEW || block.timestamp > time + lifetime) revert Expired();
    }

    /// @dev Counts signatures until they reach `most`, and refuses less than `need`.
    function _verify(
        bytes32 structHash,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs,
        uint256 need,
        uint256 most
    ) private view returns (uint256 weight) {
        if (BridgeTypes.setHash(set) != setHash) revert WrongSet();
        weight = _weigh(structHash, set, sigs, most);
        if (weight < need) revert NotEnoughWeight(weight, need);
    }

    function _weigh(
        bytes32 structHash,
        BridgeTypes.ValidatorSet calldata set,
        BridgeTypes.Sig[] calldata sigs,
        uint256 need
    ) internal view returns (uint256 weight) {
        bytes32 digest = BridgeTypes.digest(domainSeparator, structHash);
        uint256 next; // indices must ascend, so nobody counts twice
        for (uint256 i; i < sigs.length && weight < need; ++i) {
            BridgeTypes.Sig calldata sig = sigs[i];
            if (sig.index < next || sig.index >= set.signers.length) revert BadSignatureOrder();
            next = uint256(sig.index) + 1;
            if (BridgeTypes.recover(digest, sig.v, sig.r, sig.s) != set.signers[sig.index]) {
                revert BridgeTypes.BadSignature();
            }
            weight += set.weights[sig.index];
        }
    }

    /// @dev Which validators it knows, and whose signatures it takes.
    function _identity(MinterNext m) private view returns (bytes32) {
        return keccak256(abi.encode(m.setHash(), m.setNonce(), m.domainSeparator()));
    }

    /// @dev Runs in this code, after the proxy switched to the next one. Any two numbers are somebody's signature of a
    /// message, so nobody has to sign for this.
    function _trySuccessor(bytes32 domain, bytes32 state) private view {
        MinterNext next = MinterNext(address(this));
        BridgeTypes.Sig[] memory sigs = new BridgeTypes.Sig[](1);
        // The first is the x coordinate of secp256k1's generator, so it's always a valid one.
        sigs[0] = BridgeTypes.Sig(0, 27, 0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798, bytes32(uint256(1)));
        BridgeTypes.ValidatorSet memory set = BridgeTypes.ValidatorSet(1, new address[](1), new uint16[](1));
        bytes32 message = bytes32(uint256(2)); // 1 would cancel out against s
        set.signers[0] = BridgeTypes.recover(BridgeTypes.digest(domain, message), 27, sigs[0].r, sigs[0].s);
        set.weights[0] = uint16(BridgeTypes.TOTAL_WEIGHT);
        if (
            _identity(next) != state || next.upgradeDelay() > 60 days
                || next.weightOf(message, set, sigs) != BridgeTypes.TOTAL_WEIGHT
        ) revert BadTarget();
        try next.weightOf(bytes32(0), set, sigs) returns (uint256 weight) { // the same signature for something else
            if (weight != 0) revert BadTarget();
        } catch {}
    }

    function _checkSet(BridgeTypes.ValidatorSet memory set) private pure {
        uint256 n = set.signers.length;
        if (n == 0 || n != set.weights.length) revert BadSet();
        uint256 sum;
        address prev;
        for (uint256 i; i < n; ++i) {
            if (set.signers[i] <= prev || set.weights[i] == 0) revert BadSet();
            prev = set.signers[i];
            sum += set.weights[i];
        }
        if (sum != BridgeTypes.TOTAL_WEIGHT) revert BadSet();
    }
}
