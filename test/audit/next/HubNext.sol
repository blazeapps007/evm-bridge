// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {BridgeTypes} from "../../../src/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "../../../src/SvmBridgeCustody.sol";
import {SvmBridgeSets} from "../../../src/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "../../../src/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "../../../src/SvmBridgeTokens.sol";
import {SvmBridgeVotes} from "../../../src/SvmBridgeVotes.sol";
import {SvmBridgeFees} from "../../../src/SvmBridgeFees.sol";
import {BridgeProxy} from "../../../src/BridgeProxy.sol";
import {Upgradable} from "../../../src/Upgradable.sol";

/// @title The SteemVM side of the bridge: transfers, confirmations, signatures and messengers.
/// It holds no funds (SvmBridgeCustody does) and has no owner. Validators can upgrade it and its helpers by vote.
///
/// The helpers are deployed just before it: SvmBridgeSets (who the validators are and what they weigh),
/// SvmBridgeRpcs (the shared BNB RPC list), SvmBridgeVotes (what was proposed and which votes count),
/// SvmBridgeTokens (the accepted tokens) and SvmBridgeFees (what a transfer costs and who earns it). Everything is counted against the ACTIVE set: the one the BNB contract holds now.
contract HubNext is Upgradable, ReentrancyGuard {
    // ------------------------------------------------------------------ types

    enum MessengerStatus {
        None,
        Pending, // asked to join; validators are checking it
        Listed, // confirmed on BNB: gets turns
        Leaving // on its way out: no more turns
    }

    struct Config {
        SvmBridgeCustody custody;
        SvmBridgeSets sets;
        SvmBridgeRpcs rpcs;
        SvmBridgeTokens tokens;
        SvmBridgeFees feeBook;
        SvmBridgeVotes votes;
        address gov;
        uint64 remoteChainId;
        address minter;
        uint256 unpauseDelay;
        uint256 setInterval; // least time between validator-set updates
        uint256 messengerMinBalance;
    }

    struct Withdrawal {
        uint32 asset;
        address sender;
        address to;
        uint64 createdAt;
        bool delivered;
        address messenger;
        uint256 amount; // what arrives on BNB
        uint256 bridgeFee; // in the same token
        uint256 fee; // for the messenger, in STEEM
    }

    struct ReturnFact {
        address minter;
        uint256 number;
        uint32 asset;
        address sender;
        address to;
        uint256 amount;
    }

    struct ReturnState {
        uint32 asset;
        address to;
        bool paid;
        uint64 finalizedAt;
        address finalizedBy; // its oracle pays first
        uint256 amount;
    }

    struct CarriedFact {
        uint256 number; // withdrawal id or vote number
        address messenger;
    }

    struct MessengerInfo {
        MessengerStatus status;
        uint256 lastVote; // latest vote about it that was carried to BNB
        uint256 openVote; // the one in progress
    }

    struct Tally {
        bytes32 setHash; // the set `weight` was counted against
        uint16 weight;
        uint64 reachedAt; // when it first reached 7500
        address[] voters;
        mapping(address => bool) voted;
    }

    // --------------------------------------------- storage: add new variables at the end only

    SvmBridgeCustody public custody;
    SvmBridgeSets public sets;
    SvmBridgeRpcs public rpcs;
    SvmBridgeTokens public tokens;
    SvmBridgeFees public feeBook;
    SvmBridgeVotes public votes;
    address public gov;
    uint64 public remoteChainId;
    uint256 public unpauseDelay;
    uint256 public setInterval;

    address public minter; // BridgeMinter on BNB
    bool public paused;
    bool public retired;
    uint64 public pausedAt;
    uint256 public messengerMinBalance;

    mapping(uint256 id => Withdrawal) internal _withdrawals;
    mapping(address minter => mapping(uint256 number => ReturnState)) internal _returns;
    mapping(bytes32 => Tally) internal _tally; // by signature digest or fact hash
    mapping(bytes32 digest => mapping(address signer => BridgeTypes.Sig)) internal _sigs;

    mapping(bytes32 setHash => bool) internal _setSigned; // by two thirds or more

    address[] internal _messengerList;
    mapping(address operator => MessengerInfo) internal _messengers;
    uint256 public nextFormatFrom; // transfers from this one on are signed with their time
    bytes32 internal constant DELIVER_NEXT = keccak256("Deliver(uint256 id,uint32 asset,address to,uint256 amount,uint64 createdAt)");

    function onUpgrade() external override reinitializer(2) {
        nextFormatFrom = custody.lastId() + 1;
    }


    // ----------------------------------------------------------------- events

    event WithdrawalRequested(
        uint256 indexed id,
        uint32 indexed asset,
        address indexed sender,
        address to,
        uint256 amount,
        uint256 bridgeFee,
        uint256 fee
    );
    event MessengerFeeRaised(uint256 indexed id, uint256 fee);
    event Signed(bytes32 indexed digest, address indexed signer, uint256 weight);
    event WithdrawalReady(uint256 indexed id);
    event WithdrawalDelivered(uint256 indexed id, address indexed messenger, uint256 fee);
    event ReturnFinalized(address indexed minter, uint256 indexed number, uint32 asset, address to, uint256 amount);
    event PaidOut(address indexed minter, uint256 indexed number, uint32 asset, address indexed to, uint256 amount);
    event ActionPassed(uint256 indexed number);
    event ActionApplied(uint256 indexed number);
    event ActionCarried(uint256 indexed number, address indexed messenger);
    event MessengerChanged(address indexed messenger, MessengerStatus status);
    event FeesClaimed(address indexed account, uint32 indexed asset, address indexed payee, uint256 amount);
    event Paused();
    event Unpaused();
    event Retired();

    // ----------------------------------------------------------------- errors

    error NotValidator();
    error NotMessenger();
    error NotStarted();
    error AlreadyStarted();
    error IsPaused();
    error IsRetired();
    error OnlyGov();
    error BadAmount();
    error BadAction();
    error BadConfig();
    error Unknown();
    error AlreadyDone();
    error TooEarly();
    error NotPassed();

    modifier live() {
        if (retired) revert IsRetired();
        if (sets.activeHash() == 0) revert NotStarted();
        _;
    }

    modifier notPaused() {
        if (paused) revert IsPaused();
        _;
    }

    /// @notice The last one deployed, so it checks that the others were made for it.
    function init(Config calldata c) external initializer {
        address me = address(this);
        if (
            c.custody.controller() != me || c.sets.hub() != me || c.rpcs.hub() != me || c.tokens.hub() != me
                || c.feeBook.hub() != me || c.votes.hub() != me || c.minter == address(0)
                || c.tokens.custody() != c.custody || c.tokens.remoteChainId() != c.remoteChainId
                || c.votes.custody() != c.custody || c.votes.sets() != c.sets || c.votes.rpcs() != c.rpcs
                || c.votes.tokens() != c.tokens
        ) revert BadConfig();
        (custody, sets, rpcs, tokens, feeBook, votes) = (c.custody, c.sets, c.rpcs, c.tokens, c.feeBook, c.votes);
        (gov, remoteChainId, minter) = (c.gov, c.remoteChainId, c.minter);
        unpauseDelay = BridgeTypes.checkWait(c.unpauseDelay, BridgeTypes.MIN_VOTE_WAIT);
        setInterval = BridgeTypes.checkWait(c.setInterval, BridgeTypes.MIN_SET_INTERVAL);
        messengerMinBalance = c.messengerMinBalance;
        // Transfers open by vote, once validators have checked what was deployed on both chains.
        (paused, pausedAt) = (true, uint64(block.timestamp));
    }

    function bridgePart() external pure override returns (bytes32) {
        return "hub";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 3;
    }

    // ------------------------------------------------------------------ users

    /// @notice Sends a listed token to `to` on BNB Chain (asset 0 = STEEM, 1 = SBD, 2 = SHERPA). The bridge fee
    /// comes off `amount`, and the messenger fee is STEEM on top; `feeBook.quote` gives both. For STEEM,
    /// msg.value is the amount plus the messenger fee. For the others it is the messenger fee, and the caller
    /// first approves the custody contract, except for wrapped tokens, which are burned.
    /// There is no refund: a signed withdrawal stays valid until it's delivered.
    function bridgeOut(uint32 asset, address to, uint256 amount, uint256 messengerFee)
        external
        payable
        live
        notPaused
        nonReentrant
        returns (uint256 id)
    {
        tokens.checkOut(asset, to, amount, minter);
        uint256 bridgeFee = feeBook.charge(amount, messengerFee);
        amount -= bridgeFee;
        id = custody.lock{value: msg.value}(asset, msg.sender, amount, bridgeFee, messengerFee);
        _withdrawals[id] =
            Withdrawal(asset, msg.sender, to, uint64(block.timestamp), false, address(0), amount, bridgeFee, messengerFee);
        emit WithdrawalRequested(id, asset, msg.sender, to, amount, bridgeFee, messengerFee);
    }

    function raiseMessengerFee(uint256 id) external payable live notPaused nonReentrant {
        Withdrawal storage w = _withdrawals[id];
        if (w.amount == 0) revert Unknown();
        if (w.delivered) revert AlreadyDone();
        if (msg.value == 0) revert BadAmount();
        w.fee += msg.value;
        custody.addFees{value: msg.value}();
        emit MessengerFeeRaised(id, w.fee);
    }

    /// @notice Pays a finalized return. The oracles send this; the recipient can too, as a backup. STEEM a
    /// recipient doesn't accept stays in custody, where only that recipient can claim it.
    function payOut(address minter_, uint256 number) external live notPaused nonReentrant {
        ReturnState storage r = _returns[minter_][number];
        if (r.finalizedAt == 0) revert Unknown();
        if (r.paid) revert AlreadyDone();
        if (msg.sender != r.to && !_isMember(msg.sender)) revert NotValidator();
        r.paid = true;
        custody.release(r.asset, r.to, r.amount);
        emit PaidOut(minter_, number, r.asset, r.to, r.amount);
    }

    /// @notice Starts the bridge with the first validator set, once validators holding 90% of the stake
    /// have registered. The set comes from live stake, so it doesn't matter which of them calls.
    function start() external {
        if (sets.activeHash() != 0) revert AlreadyStarted();
        if (retired) revert IsRetired();
        if (sets.operatorOfKey(msg.sender) == address(0)) revert NotValidator();
        sets.start();
    }

    // ------------------------------------------------------------- signatures

    // Anyone may hand in a validator's signature. So a validator whose bridge key was robbed of its STEEM can still vote
    // to pause.

    /// @notice Stores a validator's signatures for withdrawals, by id.
    function signWithdrawals(uint256[] calldata ids, BridgeTypes.Sig[] calldata sigs) external live {
        if (ids.length != sigs.length || ids.length == 0) revert BadAmount();
        for (uint256 i; i < ids.length; ++i) {
            if (_withdrawals[ids[i]].amount == 0) revert Unknown();
            if (_sign(withdrawalDigest(ids[i]), sigs[i])) emit WithdrawalReady(ids[i]);
        }
    }

    /// @notice Stores a validator's signature for a pending validator set.
    function signSet(bytes32 setHash, BridgeTypes.Sig calldata sig) external live {
        if (setHash != sets.pendingHash()) revert Unknown();
        bytes32 d = setDigest(setHash);
        _sign(d, sig);
        if (_tally[d].weight >= BridgeTypes.SLOW_SET_THRESHOLD) _setSigned[setHash] = true;
    }

    /// @notice Signs, and so votes for, what was proposed as vote `number`. The signature is also the proof
    /// on BNB. A pause takes effect here as soon as it has 6700 weight.
    function signAction(uint256 number, BridgeTypes.Sig calldata sig) external live {
        (bytes32 h, uint8 kind) = votes.toSign(number);
        bytes32 d = _remoteDigest(h);
        _sign(d, sig);
        uint256 need = kind == BridgeTypes.PAUSE ? BridgeTypes.PAUSE_THRESHOLD : BridgeTypes.THRESHOLD;
        if (_tally[d].weight < need || !votes.pass(number)) return;
        emit ActionPassed(number);
        if (kind == BridgeTypes.PAUSE) {
            paused = true;
            pausedAt = uint64(block.timestamp);
            custody.cancelRaises();
            emit Paused();
        }
    }

    /// @notice Puts a passed vote into effect on the hub.
    function applyVote(uint256 number) external live {
        if (!_isMember(msg.sender) && _messengers[msg.sender].status != MessengerStatus.Listed) revert NotValidator();
        (uint8 kind, address target, uint256 value) = votes.take(number);
        uint32 asset = uint32(uint160(target));
        if (kind == BridgeTypes.UNPAUSE) {
            if (
                paused && block.timestamp < pausedAt + unpauseDelay
                    && _count(_tally[actionDigest(number)], sets.activeHash()) < BridgeTypes.FAST_UNPAUSE_THRESHOLD
            ) revert TooEarly();
            paused = false;
            emit Unpaused();
        } else if (kind == BridgeTypes.SET_CAP) {
            custody.setCap(asset, value);
        } else if (kind == BridgeTypes.SET_DAILY_LIMIT) {
            custody.setDailyLimit(asset, value);
        } else if (kind == BridgeTypes.SET_MIN_AMOUNT) {
            tokens.setMinAmount(asset, value);
        } else if (kind == BridgeTypes.SET_TOKEN_OPEN) {
            tokens.setOpen(asset, value == 1);
        } else if (kind == BridgeTypes.ADD_RPC || kind == BridgeTypes.REMOVE_RPC) {
            rpcs.setActive(bytes32(value), kind == BridgeTypes.ADD_RPC);
        } else if (kind == BridgeTypes.SET_MESSENGER_MIN_BALANCE) {
            messengerMinBalance = value;
        } else if (kind == BridgeTypes.SET_BRIDGE_FEE) {
            feeBook.setBridgeFee(value);
        } else if (kind == BridgeTypes.SET_MIN_USD) {
            tokens.setMinUsd(value);
        } else if (kind == BridgeTypes.SET_PRICE_FEED) {
            tokens.setPriceFeed(asset, bytes32(value));
        } else if (kind == BridgeTypes.SET_PRICE_RATE) {
            tokens.setPriceRate(asset, value);
        } else if (kind == BridgeTypes.UPGRADE_LOCAL) {
            // Skipped for the code already in use: that vote only stopped an older one.
            address code = BridgeTypes.codeIn(value);
            BridgeProxy proxy = BridgeProxy(payable(target));
            if (code != proxy.currentCode()) proxy.upgradeCode(code);
        } else {
            revert BadAction(); // the rest take effect here once confirmed on BNB
        }
        emit ActionApplied(number);
    }

    /// @notice Records an RPC address so validators can vote on its id. It isn't used until they do.
    function describeRpc(string calldata provider, string calldata url) external live returns (bytes32 id) {
        if (!_isMember(msg.sender)) revert NotValidator();
        return rpcs.describe(provider, url);
    }

    // ---------------------------------------------------------- confirmations

    /// @notice Confirms returns seen on BNB. At 7500 weight a return is final and can be paid. Nothing is
    /// paid here, so one bad recipient can't block the others.
    function confirmReturns(ReturnFact[] calldata facts) external live {
        if (!_isMember(msg.sender)) revert NotValidator();
        for (uint256 i; i < facts.length; ++i) {
            ReturnFact calldata f = facts[i];
            if (f.minter != minter || !tokens.isListed(f.asset) || f.number == 0 || f.amount == 0) {
                revert Unknown();
            }
            ReturnState storage r = _returns[f.minter][f.number];
            if (r.finalizedAt != 0) continue;
            if (!_confirm(keccak256(abi.encode("return", f)))) continue;
            _returns[f.minter][f.number] =
                ReturnState(f.asset, f.to, false, uint64(block.timestamp), msg.sender, f.amount);
            emit ReturnFinalized(f.minter, f.number, f.asset, f.to, f.amount);
        }
    }

    /// @notice Confirms deliveries seen on BNB and credits its fees.
    function confirmDeliveries(CarriedFact[] calldata facts) external live {
        if (!_isMember(msg.sender)) revert NotValidator();
        for (uint256 i; i < facts.length; ++i) {
            CarriedFact calldata f = facts[i];
            Withdrawal storage w = _withdrawals[f.number];
            if (w.amount == 0) revert Unknown();
            if (w.delivered) continue;
            if (!_confirm(keccak256(abi.encode("delivery", f)))) continue;
            w.delivered = true;
            w.messenger = f.messenger;
            feeBook.deliveredBy(f.messenger, w.asset, w.bridgeFee, w.fee);
            emit WithdrawalDelivered(f.number, f.messenger, w.fee);
        }
    }

    /// @notice Confirms actions carried to BNB, and updates the messenger list or lists a new token.
    function confirmActions(CarriedFact[] calldata facts) external live {
        if (!_isMember(msg.sender)) revert NotValidator();
        for (uint256 i; i < facts.length; ++i) {
            CarriedFact calldata f = facts[i];
            if (votes.action(f.number).carried) continue;
            if (!_confirm(keccak256(abi.encode("action", f)))) continue;
            (uint8 kind, address target) = votes.carry(f.number);
            emit ActionCarried(f.number, f.messenger);
            if (kind == BridgeTypes.ADD_MESSENGER || kind == BridgeTypes.REMOVE_MESSENGER) {
                _messengerCarried(f.number, kind, target);
            } else if (kind == BridgeTypes.ADD_TOKEN) {
                uint32 asset = uint32(uint160(target));
                (address token, bool home, uint256 cap, uint256 dailyLimit) = tokens.list(asset);
                custody.addAsset(asset, token, home, cap, dailyLimit);
            }
        }
    }

    /// @notice Confirms that BNB now holds the set `setHash`. The old or the new set can confirm, so a
    /// handover can't get stuck when many validators left.
    function confirmSetUpdate(bytes32 setHash, address messenger) external live {
        if (!_isMember(msg.sender) && sets.weightIn(setHash, msg.sender) == 0) revert NotValidator();
        Tally storage t = _tally[keccak256(abi.encode("set", setHash, messenger))];
        if (t.voted[msg.sender]) revert AlreadyDone();
        t.voted[msg.sender] = true;
        t.voters.push(msg.sender);
        if (_count(t, sets.activeHash()) < BridgeTypes.THRESHOLD && _count(t, setHash) < BridgeTypes.THRESHOLD) return;
        // The new set may confirm itself, but only what the set before it signed. With less than 75%, it can't be in
        // effect on BNB before the long wait is over.
        if (
            !_setSigned[setHash]
                || (_tally[setDigest(setHash)].reachedAt == 0
                    && block.timestamp < BridgeTypes.timeOf(sets.nonceOf(setHash)) + BridgeTypes.slowSetWait())
        ) revert NotPassed();
        sets.activate(setHash); // refuses anything but the next set
    }

    // --------------------------------------------------------- validator sets

    /// @notice Computes new weights from live stake. Nobody can pass their own numbers. Listed messengers
    /// can call it `setInterval` after the last update; any validator can after twice that, or after an hour if the
    /// validators don't sign what somebody else started. It works while paused, so stolen bridge keys can be replaced.
    function startSetUpdate() external live {
        address op = sets.operatorOf(msg.sender);
        bool member = _isMember(msg.sender);
        // Not with a bridge key that was replaced and isn't in the set anymore.
        bool messenger = (member || msg.sender == op || msg.sender == sets.keyOf(op))
            && _messengers[op].status == MessengerStatus.Listed;
        if (!messenger && !member) revert NotValidator();
        sets.propose(op, messenger ? setInterval : 2 * setInterval, _setSigned[sets.pendingHash()]);
    }

    // --------------------------------------------------------------- messengers

    /// @notice Asks to become a messenger. That is always the validator's own operator address. Oracles check its BNB balance before they approve it.
    function registerMessenger() external live {
        address op = sets.operatorOf(msg.sender);
        if (!_isMember(msg.sender) || !sets.bonded(op)) revert NotValidator();
        MessengerInfo storage r = _messengers[op];
        if (r.status == MessengerStatus.Leaving) revert TooEarly();
        if (r.status == MessengerStatus.None && r.lastVote == 0 && r.openVote == 0) _messengerList.push(op);
        bool expired = r.openVote != 0 && !votes.isOpen(r.openVote);
        if (r.status == MessengerStatus.None || (r.status == MessengerStatus.Pending && expired)) {
            r.status = MessengerStatus.Pending;
            r.openVote = votes.proposeMessenger(BridgeTypes.ADD_MESSENGER, op, msg.sender);
        }
        emit MessengerChanged(op, r.status);
    }

    function leaveMessenger() external live {
        address op = sets.operatorOf(msg.sender);
        if (!_isMember(msg.sender)) revert NotValidator();
        _startRemoval(op);
    }

    /// @notice Starts removing a messenger whose validator is jailed or no longer bonded.
    function dropMessenger(address messenger) external live {
        if (!_isMember(msg.sender)) revert NotValidator();
        if (sets.bonded(messenger)) revert BadAction();
        _startRemoval(messenger);
    }

    /// @notice Pays what an account has earned in one token: a messenger, a validator (its operator address) or
    /// the treasury. It always goes to that account's own payee, so any validator may start it.
    function claimFees(address account, uint32 asset) external live notPaused nonReentrant {
        (address payee, uint256 amount) = feeBook.take(account, asset);
        if (
            msg.sender != account && msg.sender != payee && sets.operatorOf(msg.sender) != account
                && !_isMember(msg.sender)
        ) revert NotValidator();
        custody.payFee(asset, payee, amount);
        emit FeesClaimed(account, asset, payee, amount);
    }

    // -------------------------------------------------------------------- gov

    /// @notice Used by the phase 2 chain upgrade: the hub refuses every write from then on.
    function retire() external {
        if (msg.sender != gov) revert OnlyGov();
        retired = true;
        emit Retired();
    }

    // ------------------------------------------------------------------ reads

    function withdrawalDigest(uint256 id) public view returns (bytes32) {
        Withdrawal storage w = _withdrawals[id];
        if (nextFormatFrom != 0 && id >= nextFormatFrom) {
            return _remoteDigest(keccak256(abi.encode(DELIVER_NEXT, id, w.asset, w.to, w.amount, w.createdAt)));
        }
        return _remoteDigest(BridgeTypes.hashDeliver(id, w.asset, w.to, w.amount));
    }

    function setDigest(bytes32 setHash) public view returns (bytes32) {
        return _remoteDigest(sets.structHash(setHash));
    }

    function actionDigest(uint256 number) public view returns (bytes32) {
        return _remoteDigest(votes.structHash(number));
    }

    function withdrawal(uint256 id) external view returns (Withdrawal memory) {
        return _withdrawals[id];
    }

    function returnState(address minter_, uint256 number) external view returns (ReturnState memory) {
        return _returns[minter_][number];
    }

    /// @notice Everyone who signed a digest, their signatures, and when it first reached 7500.
    function signaturesOf(bytes32 digest)
        external
        view
        returns (address[] memory signers, BridgeTypes.Sig[] memory sigs, uint64 reachedAt)
    {
        Tally storage t = _tally[digest];
        signers = t.voters;
        reachedAt = t.reachedAt;
        sigs = new BridgeTypes.Sig[](signers.length);
        for (uint256 i; i < signers.length; ++i) {
            sigs[i] = _sigs[digest][signers[i]];
        }
    }

    /// @notice Whether `signer` already signed a digest or confirmed a fact.
    function hasVoted(bytes32 key, address signer) external view returns (bool) {
        return _tally[key].voted[signer];
    }

    function messengers() external view returns (address[] memory list, MessengerInfo[] memory infos) {
        list = _messengerList;
        infos = new MessengerInfo[](list.length);
        for (uint256 i; i < list.length; ++i) {
            infos[i] = _messengers[list[i]];
        }
    }

    // --------------------------------------------------------------- internal

    function _remoteDigest(bytes32 structHash) private view returns (bytes32) {
        return BridgeTypes.digest(BridgeTypes.minterDomain(remoteChainId, minter), structHash);
    }

    function _isMember(address signer) private view returns (bool) {
        (, uint16 weight) = sets.activeWeight(signer);
        return weight != 0;
    }

    /// @dev Weight of a tally's voters in one set.
    function _count(Tally storage t, bytes32 setHash) private view returns (uint256) {
        return sets.count(setHash, t.voters);
    }

    /// @dev Adds a validator to a tally and returns whether it now holds 7500 of the active set. After a set
    /// change the tally is recounted; someone who already voted may call again to trigger that.
    function _vote(Tally storage t, address voter) private returns (bool) {
        (bytes32 active, uint16 weight) = sets.activeWeight(voter);
        bool stale = t.setHash != active;
        if (t.voted[voter]) {
            if (!stale) revert AlreadyDone();
        } else {
            t.voted[voter] = true;
            t.voters.push(voter);
            if (!stale) t.weight += weight;
        }
        if (stale) {
            t.setHash = active;
            t.weight = uint16(_count(t, active));
        }
        if (t.weight < BridgeTypes.THRESHOLD) return false;
        if (t.reachedAt == 0) t.reachedAt = uint64(block.timestamp);
        return true;
    }

    function _confirm(bytes32 fact) private returns (bool) {
        if (!_isMember(msg.sender)) revert NotValidator();
        return _vote(_tally[fact], msg.sender);
    }

    /// @dev Stores a signature. Members of the pending set may sign too: BNB may already hold that set.
    /// Returns whether this signature made it ready. One that's already here changes nothing, so nobody can make a
    /// validator's batch fail by handing in part of it first.
    function _sign(bytes32 digest, BridgeTypes.Sig calldata sig) private returns (bool) {
        address signer = BridgeTypes.recover(digest, sig.v, sig.r, sig.s);
        if (!sets.canSign(signer)) revert NotValidator();
        Tally storage t = _tally[digest];
        if (t.voted[signer] && t.setHash == sets.activeHash()) return false;
        bool before = t.reachedAt != 0;
        _sigs[digest][signer] = sig;
        bool ready = _vote(t, signer);
        emit Signed(digest, signer, t.weight);
        return ready && !before;
    }

    // -- messengers

    function _startRemoval(address op) private {
        MessengerInfo storage r = _messengers[op];
        bool retry = r.status == MessengerStatus.Leaving && !votes.isOpen(r.openVote);
        if (r.status != MessengerStatus.Listed && r.status != MessengerStatus.Pending && !retry) revert NotMessenger();
        r.status = MessengerStatus.Leaving;
        r.openVote = votes.proposeMessenger(BridgeTypes.REMOVE_MESSENGER, op, msg.sender);
        emit MessengerChanged(op, r.status);
    }

    function _messengerCarried(uint256 number, uint8 kind, address messenger) private {
        MessengerInfo storage r = _messengers[messenger];
        if (number <= r.lastVote) return;
        r.lastVote = number;
        if (number != r.openVote) return; // a newer request is in progress
        r.status = kind == BridgeTypes.ADD_MESSENGER ? MessengerStatus.Listed : MessengerStatus.None;
        emit MessengerChanged(messenger, r.status);
    }
}
