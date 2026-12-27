// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BridgeTypes} from "./lib/BridgeTypes.sol";
import {SvmBridgeSets} from "./SvmBridgeSets.sol";
import {Upgradable} from "./Upgradable.sol";

interface IHubSetsOnly {
    function sets() external view returns (SvmBridgeSets);
}

/// @title What sending to BNB Chain costs, and who is owed what. Coming back is free.
/// Holds no funds: custody does, and the hub pays out what this book says.
///
/// There are two fees. The BRIDGE FEE is a share of the amount, in the same token: 25% goes to the treasury,
/// 25% to the validators by weight, and the rest to the messenger that delivers. The MESSENGER FEE is STEEM for
/// the gas on BNB, and all of it goes to the messenger. Validators' oracles report what a delivery costs, and
/// the middle one of their reports is the least a transfer has to pay. Messengers pay for carrying validator sets and
/// settings themselves.
contract SvmBridgeFees is Upgradable {
    struct Report {
        uint128 fee;
        uint64 at;
    }

    uint256 internal constant TREASURY_SHARE = 2_500; // of 10000
    uint256 internal constant VALIDATOR_SHARE = 2_500;
    uint256 internal constant REPORT_LIFETIME = 1 days;
    uint256 internal constant REPORT_QUORUM = 6_700; // the fee moves only while this much weight has reported

    // Storage: add new variables at the end only.
    address public hub;
    address public treasury;
    uint256 public bridgeFeeBps; // of 10000; 10 = 0.10%
    uint256 public messengerFee; // least STEEM for a delivery

    mapping(address account => mapping(uint32 asset => uint256)) public owed;
    mapping(uint32 asset => uint256) public validatorPool; // not split between the validators yet
    mapping(address account => address) internal _payee;
    mapping(address signer => Report) public reports;
    uint64 public hourStart; // the messenger fee can at most double in an hour
    uint256 public hourFee; // what it was at `hourStart`

    event Credited(address indexed account, uint32 indexed asset, uint256 amount);
    event PayeeSet(address indexed account, address payee);
    event TreasuryChanged(address indexed from, address indexed to);
    event BridgeFeeSet(uint256 bps);
    event MessengerFeeSet(uint256 fee);
    event FeeReported(address indexed signer, uint256 fee);

    error OnlyHub();
    error OnlyTreasury();
    error NotValidator();
    error BadAmount();
    error BadAddress();
    error FeeTooLow(uint256 needed);

    modifier onlyHub() {
        if (msg.sender != hub) revert OnlyHub();
        _;
    }

    function init(address hub_, address treasury_, uint256 bridgeFeeBps_, uint256 messengerFee_) external initializer {
        if (hub_ == address(0) || treasury_ == address(0)) revert BadAddress();
        if (bridgeFeeBps_ > BridgeTypes.MAX_BRIDGE_FEE || messengerFee_ > BridgeTypes.MAX_AMOUNT) revert BadAmount();
        (hub, treasury, bridgeFeeBps, messengerFee) = (hub_, treasury_, bridgeFeeBps_, messengerFee_);
    }

    function bridgePart() external pure override returns (bytes32) {
        return "fees";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 2;
    }

    // --------------------------------------------------------------- accounts

    /// @notice Sends the caller's own earnings to another address from now on. Zero = the caller itself. A
    /// validator does this with its operator key, so a stolen bridge key can't.
    function setPayee(address payee) external {
        _payee[msg.sender] = payee;
        emit PayeeSet(msg.sender, payee);
    }

    /// @notice The treasury can hand its share over to a new address. Nobody else can.
    function setTreasury(address next) external {
        if (msg.sender != treasury) revert OnlyTreasury();
        if (next == address(0)) revert BadAddress();
        emit TreasuryChanged(treasury, next);
        treasury = next;
    }

    // ------------------------------------------------------------- validators

    /// @notice Reports what a delivery costs now, in STEEM: BNB gas plus 10%. The fee becomes the weighted
    /// middle of the last day's reports, so nobody with less than half their weight can move it far. It at most doubles
    /// per hour: half the weight could otherwise set one that nobody can pay.
    function reportFee(uint256 fee) external {
        SvmBridgeSets sets = IHubSetsOnly(hub).sets();
        (address me, uint16 weight) = sets.memberOf(msg.sender);
        if (weight == 0) revert NotValidator();
        if (fee == 0 || fee > BridgeTypes.MAX_AMOUNT) revert BadAmount();
        reports[me] = Report(uint128(fee), uint64(block.timestamp));
        emit FeeReported(me, fee);
        (uint256 middle, uint256 total) = _middle(sets.getSet(sets.activeHash()));
        if (total < REPORT_QUORUM) return;
        if (block.timestamp >= hourStart + 1 hours) (hourStart, hourFee) = (uint64(block.timestamp), messengerFee);
        if (hourFee != 0 && middle > 2 * hourFee) middle = 2 * hourFee;
        if (middle != messengerFee) {
            messengerFee = middle;
            emit MessengerFeeSet(middle);
        }
    }

    // -------------------------------------------------------------------- hub

    /// @notice The bridge fee on `amount`. Refuses a transfer that pays the messenger too little.
    function charge(uint256 amount, uint256 forMessenger) external view returns (uint256 bridgeFee) {
        if (forMessenger < messengerFee) revert FeeTooLow(messengerFee);
        return bridgeFeeOn(amount);
    }

    /// @notice Books the fees of a delivered transfer.
    function deliveredBy(address messenger, uint32 asset, uint256 bridgeFee, uint256 forMessenger) external onlyHub {
        uint256 toTreasury = bridgeFee * TREASURY_SHARE / 10_000;
        uint256 toValidators = bridgeFee * VALIDATOR_SHARE / 10_000;
        _credit(treasury, asset, toTreasury);
        validatorPool[asset] += toValidators;
        _credit(messenger, asset, bridgeFee - toTreasury - toValidators);
        _credit(messenger, BridgeTypes.STEEM, forMessenger);
    }

    /// @notice Clears what an account is owed in one token. The hub then pays it.
    function take(address account, uint32 asset) external onlyHub returns (address to, uint256 amount) {
        _split(asset);
        amount = owed[account][asset];
        if (amount == 0) revert BadAmount();
        owed[account][asset] = 0;
        to = payeeOf(account);
    }

    function setBridgeFee(uint256 bps) external onlyHub {
        bridgeFeeBps = bps;
        emit BridgeFeeSet(bps);
    }

    // ------------------------------------------------------------------ reads

    /// @notice What a transfer of `amount` costs: how much arrives, the bridge fee, and the least STEEM to add
    /// for the messenger. Apps should add a little more, in case the fee rises before the transaction lands.
    function quote(uint256 amount) external view returns (uint256 arrives, uint256 bridgeFee, uint256 forMessenger) {
        bridgeFee = bridgeFeeOn(amount);
        return (amount - bridgeFee, bridgeFee, messengerFee);
    }

    function bridgeFeeOn(uint256 amount) public view returns (uint256) {
        return amount * bridgeFeeBps / 10_000;
    }

    function payeeOf(address account) public view returns (address) {
        address p = _payee[account];
        return p == address(0) ? account : p;
    }

    /// @notice What `take` would give the account for each token, its part of the validators' share included.
    function claimable(address account, uint32[] calldata assets) external view returns (uint256[] memory amounts) {
        SvmBridgeSets sets = IHubSetsOnly(hub).sets();
        SvmBridgeSets.SetData memory s = sets.getSet(sets.activeHash());
        uint256 weight;
        for (uint256 i; i < s.operators.length; ++i) {
            if (s.operators[i] == account) weight = s.weights[i];
        }
        amounts = new uint256[](assets.length);
        for (uint256 i; i < assets.length; ++i) {
            amounts[i] = owed[account][assets[i]] + validatorPool[assets[i]] * weight / BridgeTypes.TOTAL_WEIGHT;
        }
    }

    // --------------------------------------------------------------- internal

    function _credit(address account, uint32 asset, uint256 amount) private {
        if (amount == 0) return;
        owed[account][asset] += amount;
        emit Credited(account, asset, amount);
    }

    /// @dev Splits the validators' share of one token by today's weights. What rounding leaves waits for the
    /// next time.
    function _split(uint32 asset) private {
        uint256 pool = validatorPool[asset];
        if (pool < BridgeTypes.TOTAL_WEIGHT) return;
        SvmBridgeSets sets = IHubSetsOnly(hub).sets();
        SvmBridgeSets.SetData memory s = sets.getSet(sets.activeHash());
        uint256 left = pool;
        for (uint256 i; i < s.operators.length; ++i) {
            uint256 part = pool * s.weights[i] / BridgeTypes.TOTAL_WEIGHT;
            left -= part;
            _credit(s.operators[i], asset, part);
        }
        validatorPool[asset] = left;
    }

    /// @dev The weighted middle of the reports that are less than a day old, and how much weight made them.
    function _middle(SvmBridgeSets.SetData memory s) private view returns (uint256 middle, uint256 total) {
        uint256[] memory fees = new uint256[](s.signers.length);
        uint256[] memory weights = new uint256[](s.signers.length);
        uint256 n;
        for (uint256 i; i < s.signers.length; ++i) {
            Report memory r = reports[s.signers[i]];
            if (r.at == 0 || block.timestamp > r.at + REPORT_LIFETIME) continue;
            uint256 k = n++;
            for (; k > 0 && fees[k - 1] > r.fee; --k) {
                (fees[k], weights[k]) = (fees[k - 1], weights[k - 1]);
            }
            (fees[k], weights[k]) = (r.fee, s.weights[i]);
            total += s.weights[i];
        }
        uint256 below;
        for (uint256 i; i < n; ++i) {
            below += weights[i];
            if (below * 2 >= total) return (fees[i], total);
        }
    }
}
