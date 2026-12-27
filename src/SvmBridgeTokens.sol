// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {BridgeTypes} from "./lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "./SvmBridgeCustody.sol";
import {Upgradable} from "./Upgradable.sol";
import {WrappedToken} from "./WrappedToken.sol";

interface IHubSets {
    function sets() external view returns (IActiveWeight);
}

interface IActiveWeight {
    function memberOf(address who) external view returns (address, uint16);
}

/// @title The tokens the bridge accepts. A token is its home chain's ID and its address there.
///
/// On its home chain a token is locked; on the other chain the same amount exists as a wrapped token. Every
/// token has one ID, the same on both chains, and transfers carry only that ID. Validators add a token by
/// vote: one of them describes it here, 75% sign its hash, a messenger carries it to BNB, and it's listed here
/// once that is confirmed. Holds no funds.
///
/// It also knows the least a transfer to BNB must be worth, in dollars. The price comes from the validators' own
/// price votes on SteemVM (precompile 0x902). Without a recent one, the token's fixed minimum counts alone.
contract SvmBridgeTokens is Upgradable {
    struct Row {
        BridgeTypes.Token info; // as voted on; cap, daily limit and minimum are the first values
        address svmToken; // zero = STEEM itself
        address remoteToken;
        uint256 minAmount;
        bool listed;
        bool open; // closed: no more transfers away from the home chain. The way back always works
    }

    struct Listed {
        uint32 asset;
        Row row;
        uint256 minimum; // least that can leave for BNB now
    }

    /// @dev One token is worth `rate` times the price called `feed`: SHERPA counts as 0.004 of "STEEM/USD_External".
    struct PriceRule {
        bytes32 feed; // the name, padded with zeros; zero = no price
        uint256 rate; // 18 decimals
    }

    /// @dev How tokens from the other chain are called here. The chain's own coin gets a "w", every other token the
    /// chain's short form, because other chains have a USDC too.
    struct RemoteNames {
        string chain; // "BNB Chain"
        string prefix; // "bnb", for bnb.USDC
        address coin; // the ERC-20 form of the chain's own coin, WBNB. Zero = none
        string coinSymbol; // "wBNB"
    }

    address internal constant PRICES = 0x0000000000000000000000000000000000000902;
    uint256 internal constant PRICE_LIFETIME = 1 days;
    uint256 internal constant PRICE_GAS = 200_000;

    // Storage: add new variables at the end only.
    address public hub;
    SvmBridgeCustody public custody;
    uint64 public remoteChainId;
    address public remoteVault; // creates the wrapped tokens on BNB

    Row[] internal _rows; // the asset ID is the position
    uint32[] internal _listed;
    mapping(bytes32 pair => bool) internal _pairs; // home chain and address of every listed token
    mapping(address => bool) internal _isRemoteToken;
    mapping(address => bool) internal _isWrapped; // wrapped tokens on SteemVM
    uint256 public minUsd; // least worth of a transfer to BNB, 18 decimals; 0 = off
    mapping(uint32 asset => PriceRule) public priceRule;
    RemoteNames public remoteNames;

    event TokenDescribed(uint32 indexed asset, uint64 indexed chainId, address indexed token, bytes32 hash);
    event TokenListed(uint32 indexed asset, address svmToken, address remoteToken);
    event TokenOpen(uint32 indexed asset, bool open);
    event MinAmountSet(uint32 indexed asset, uint256 value);
    event MinUsdSet(uint256 value);
    event PriceRuleSet(uint32 indexed asset, bytes32 feed, uint256 rate);

    error OnlyHub();
    error NotValidator();
    error BadToken();
    error BadAmount();
    error TooSmall(uint256 least);
    error BadRecipient();
    error Closed();
    error NoPrice();

    modifier onlyHub() {
        if (msg.sender != hub) revert OnlyHub();
        _;
    }

    /// @param first BNB starts with the same tokens under the same IDs. Those from BNB get their wrapped tokens now.
    /// @param rules How to price each of them.
    /// @param names How to call tokens from the other chain.
    function init(
        address hub_,
        SvmBridgeCustody custody_,
        uint64 remoteChainId_,
        address remoteVault_,
        BridgeTypes.Token[] calldata first,
        PriceRule[] calldata rules,
        uint256 minUsd_,
        RemoteNames calldata names
    ) external initializer {
        if (
            rules.length != first.length || bytes(names.prefix).length == 0
                || (names.coin == address(0)) != (bytes(names.coinSymbol).length == 0)
        ) revert BadToken();
        (hub, custody, remoteChainId, remoteVault, minUsd) = (hub_, custody_, remoteChainId_, remoteVault_, minUsd_);
        remoteNames = names;
        for (uint32 i; i < first.length; ++i) {
            BridgeTypes.Token memory t = first[i];
            _describe(t);
            (address svmToken, bool home) = _list(i);
            // Custody was deployed with these already.
            if (
                custody_.tokenOf(i) != svmToken || custody_.capOf(i) != t.cap || custody_.dailyLimitOf(i) != t.dailyLimit
                    || home == (custody_.kindOf(i) == SvmBridgeCustody.AssetKind.Wrapped) || (!home && t.token == address(0))
            ) revert BadToken();
            priceRule[i] = rules[i];
        }
    }

    function bridgePart() external pure override returns (bytes32) {
        return "tokens";
    }

    function bridgeRelease() external pure virtual override returns (uint256) {
        return 2;
    }

    // ------------------------------------------------------------- validators

    /// @notice Records a token so validators can vote on it, and gives it an ID. Nothing accepts it until
    /// they do. For a token from this chain, the contract must exist and have these decimals.
    function describe(BridgeTypes.Token calldata t) external returns (uint32 asset) {
        (, uint16 weight) = IHubSets(hub).sets().memberOf(msg.sender);
        if (weight == 0) revert NotValidator();
        if (t.token == address(0) || _pairs[_pair(t)] || (t.chainId == block.chainid && _isWrapped[t.token])) {
            revert BadToken();
        }
        if (t.chainId == remoteChainId && _isRemoteToken[t.token]) revert BadToken();
        return _describe(t);
    }

    // -------------------------------------------------------------------- hub

    /// @notice Lists a token that BNB now accepts. Creates the wrapped token if its home is BNB.
    function list(uint32 asset)
        external
        onlyHub
        returns (address svmToken, bool home, uint256 cap, uint256 dailyLimit)
    {
        (svmToken, home) = _list(asset);
        (cap, dailyLimit) = (_rows[asset].info.cap, _rows[asset].info.dailyLimit);
    }

    function setOpen(uint32 asset, bool open) external onlyHub {
        _rows[asset].open = open;
        emit TokenOpen(asset, open);
    }

    function setMinAmount(uint32 asset, uint256 value) external onlyHub {
        _rows[asset].minAmount = value;
        emit MinAmountSet(asset, value);
    }

    function setMinUsd(uint256 value) external onlyHub {
        minUsd = value;
        emit MinUsdSet(value);
    }

    function setPriceFeed(uint32 asset, bytes32 feed) external onlyHub {
        priceRule[asset].feed = feed;
        emit PriceRuleSet(asset, feed, priceRule[asset].rate);
    }

    function setPriceRate(uint32 asset, uint256 rate) external onlyHub {
        priceRule[asset].rate = rate;
        emit PriceRuleSet(asset, priceRule[asset].feed, rate);
    }

    // ------------------------------------------------------------------ reads

    /// @notice Reverts unless `amount` of the asset may leave SteemVM for `to`.
    function checkOut(uint32 asset, address to, uint256 amount, address minter) external view {
        if (!isListed(asset)) revert BadToken();
        Row storage r = _rows[asset];
        if (!r.open && r.info.chainId == block.chainid) revert Closed();
        if (amount == 0 || amount > custody.dailyLimitOf(asset)) revert BadAmount();
        (uint256 least, bool known) = _minimumOf(asset);
        if (!known) revert NoPrice();
        if (amount < least) revert TooSmall(least);
        if (to == address(0) || to == minter || to == remoteVault || _isRemoteToken[to]) revert BadRecipient();
    }

    /// @notice Least of a token that can leave for BNB now: `minUsd` worth of it, but never less than its fixed
    /// minimum. The price moves every hour, so apps should ask for a little more. Coming back has only the fixed one.
    function minimumOf(uint32 asset) public view returns (uint256 least) {
        (least,) = _minimumOf(asset);
    }

    function minAmountOf(uint32 asset) external view returns (uint256) {
        return _rows[asset].minAmount;
    }

    /// @dev `known` is false if the price couldn't be asked for, as opposed to there being none. A caller can cause
    /// that by using up the calls to built-in contracts that one transaction has.
    function _minimumOf(uint32 asset) private view returns (uint256 least, bool known) {
        least = _rows[asset].minAmount;
        PriceRule storage p = priceRule[asset];
        if (minUsd == 0 || p.feed == 0 || p.rate == 0) return (least, true);
        uint256 price;
        (price, known) = _priceNow(p.feed);
        if (price == 0) return (least, known);
        // price * rate has 36 decimals.
        uint256 worth = Math.ceilDiv(minUsd * 1e18 * 10 ** _rows[asset].info.decimals, price * p.rate);
        if (worth > least) least = worth;
    }

    /// @notice A dollar price validators published on SteemVM, with 18 decimals. Zero if there is none from the last
    /// day.
    function priceNow(bytes32 feed) public view returns (uint256 price) {
        (price,) = _priceNow(feed);
    }

    function _priceNow(bytes32 feed) private view returns (uint256 price, bool answered) {
        uint256 n;
        while (n < 32 && feed[n] != 0) ++n;
        bytes memory name = new bytes(n);
        for (uint256 i; i < n; ++i) {
            name[i] = feed[i];
        }
        (bool ok, bytes memory out) = PRICES.staticcall{gas: PRICE_GAS}(abi.encodeWithSignature("getPrice(string)", name));
        if (!ok || out.length < 96) return (0, ok);
        (uint256 rate,, uint256 at) = abi.decode(out, (uint256, uint256, uint256));
        if (rate > BridgeTypes.MAX_AMOUNT || at > block.timestamp || block.timestamp - at > PRICE_LIFETIME) return (0, true);
        return (rate, true);
    }

    function isListed(uint256 asset) public view returns (bool) {
        return asset < _rows.length && _rows[asset].listed;
    }

    /// @notice Whether a vote can list this description.
    function canList(uint256 asset, bytes32 hash) external view returns (bool) {
        if (asset >= _rows.length || _rows[asset].listed || _listed.length >= BridgeTypes.MAX_TOKENS) return false;
        BridgeTypes.Token memory t = _rows[asset].info;
        return !_pairs[_pair(t)] && BridgeTypes.tokenHash(t) == hash;
    }

    function isOpen(uint32 asset) external view returns (bool) {
        return _rows[asset].open;
    }

    /// @notice Number of tokens described, listed or not. IDs run from 0 to one less.
    function count() external view returns (uint256) {
        return _rows.length;
    }

    function token(uint32 asset) external view returns (Row memory) {
        return _rows[asset];
    }

    /// @notice Every listed token, closed ones too.
    function listed() external view returns (Listed[] memory out) {
        out = new Listed[](_listed.length);
        for (uint256 i; i < out.length; ++i) {
            out[i] = Listed(_listed[i], _rows[_listed[i]], minimumOf(_listed[i]));
        }
    }

    /// @notice Where BNB puts the wrapped token of an asset: CREATE2 with the asset ID as salt.
    function wrappedAt(uint32 asset) public view returns (address) {
        BridgeTypes.Token storage t = _rows[asset].info;
        (string memory name, string memory symbol) = BridgeTypes.awayNames(t.name, t.symbol);
        bytes32 code = keccak256(abi.encodePacked(type(WrappedToken).creationCode, abi.encode(name, symbol, t.decimals)));
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"ff", remoteVault, uint256(asset), code)))));
    }

    // --------------------------------------------------------------- internal

    function _pair(BridgeTypes.Token memory t) private pure returns (bytes32) {
        return keccak256(abi.encode(t.chainId, t.token));
    }

    function _describe(BridgeTypes.Token memory t) private returns (uint32 asset) {
        uint256 n = bytes(t.name).length;
        uint256 s = bytes(t.symbol).length;
        if (n == 0 || n > 64 || s == 0 || s > 16 || t.decimals > 18 || t.dailyLimit > t.cap) revert BadToken();
        if (t.cap > BridgeTypes.MAX_AMOUNT || t.minAmount > t.dailyLimit) revert BadToken();
        if (t.chainId == block.chainid) {
            if (t.token != address(0) && IERC20Metadata(t.token).decimals() != t.decimals) revert BadToken();
        } else if (t.chainId != remoteChainId) {
            revert BadToken();
        }
        asset = uint32(_rows.length);
        Row storage r = _rows.push();
        r.info = t;
        emit TokenDescribed(asset, t.chainId, t.token, BridgeTypes.tokenHash(t));
    }

    function _list(uint32 asset) private returns (address svmToken, bool home) {
        Row storage r = _rows[asset];
        BridgeTypes.Token memory t = r.info;
        bytes32 pair = _pair(t);
        if (r.listed || _pairs[pair]) revert BadToken();
        _pairs[pair] = true;
        home = t.chainId == block.chainid;
        if (home) {
            svmToken = t.token;
            r.remoteToken = wrappedAt(asset);
        } else {
            RemoteNames memory names = remoteNames;
            WrappedToken w = new WrappedToken(
                string.concat(t.name, " (", names.chain, ")"),
                t.token == names.coin ? names.coinSymbol : string.concat(names.prefix, ".", t.symbol),
                t.decimals
            );
            w.setMinter(address(custody));
            svmToken = address(w);
            _isWrapped[svmToken] = true;
            r.remoteToken = t.token;
        }
        r.svmToken = svmToken;
        r.minAmount = t.minAmount;
        r.listed = r.open = true;
        priceRule[asset].rate = 1e18;
        _isRemoteToken[r.remoteToken] = true;
        _listed.push(asset);
        emit TokenListed(asset, svmToken, r.remoteToken);
    }
}
