// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "bridge/SvmBridgeCustody.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeSets} from "bridge/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "bridge/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "bridge/SvmBridgeTokens.sol";
import {SvmBridgeVotes} from "bridge/SvmBridgeVotes.sol";
import {SvmBridgeFees} from "bridge/SvmBridgeFees.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {BridgeVault} from "bridge/BridgeVault.sol";
import {BridgeProxy} from "bridge/BridgeProxy.sol";
import {HubV2, CustodyV2, VotesV2, SetsV2, RpcsV2, TokensV2, FeesV2, MinterV2, VaultV2} from "./V2.sol";
import {Cheats, MockToken, MockStaking, MockPrices, Refuser, Burner, Hungry, Reenterer} from "./Mocks.sol";

/// Both sides of the bridge behind their real proxies, the validators' keys, and what must be true. The rules here
/// are written from the spec, independently of the contracts (own constants, own sums, own clock arithmetic).
contract World {
    Cheats internal constant vm = Cheats(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    MockStaking internal constant STAKING = MockStaking(0x0000000000000000000000000000000000000800);
    MockPrices internal constant PRICES = MockPrices(0x0000000000000000000000000000000000000902);
    address internal constant GOV = 0x7b5Fe22B5446f7C62Ea27B8BD71CeF94e03f3dF2;
    uint64 internal constant REMOTE = 56;
    uint256 internal constant ONE = 1e18;
    uint256 internal constant NONE = type(uint128).max; // "no limit"
    uint256 internal constant HALF_N = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    address internal constant alice = address(0xA11CE);
    address internal constant bob = address(0xB0B);
    address internal constant mallory = address(0xBAD);

    // The rules, from the spec and not from BridgeTypes, so a wrong constant there is noticed.
    uint256 internal constant NEED = 7_500;
    uint256 internal constant NEED_PAUSE = 6_700;
    uint256 internal constant NEED_FAST = 9_000;
    uint256 internal constant WAIT = 48 hours; // raises, unpausing, upgrades, some settings
    uint256 internal constant SET_WAIT = 6 hours;
    /// BNB's clock is at most this far from SteemVM's, either way.
    uint256 internal constant MAX_SKEW = 90;

    enum P {
        Accounting,
        Balances,
        Fees,
        Once,
        Limits,
        Minimum,
        Weights,
        SetsInStep,
        Strangers,
        Threshold,
        PauseHolds,
        Timelocks,
        Upgrades,
        Settings,
        Payouts,
        LivePause,
        LiveUnpause,
        LiveSet,
        LiveHubUpgrade,
        LiveMinterUpgrade,
        LiveDeliver,
        LivePay,
        LiveMessenger,
        Harness
    }

    enum Op {
        Out,
        Back,
        SignW,
        Deliver,
        ConfirmW,
        ConfirmR,
        Pay,
        Parked,
        Claim,
        Propose,
        SignA,
        Passed,
        Apply,
        Carry,
        Finish,
        ConfirmA,
        StartSet,
        SignS,
        CarryS,
        ApplyS,
        ConfirmS,
        SetActive,
        SetCancelled,
        Join,
        Leave,
        Drop,
        MessengerAdded,
        MessengerRemoved,
        FeesMessenger,
        FeesValidator,
        FeesTreasury,
        RaiseFee,
        Report,
        FeeMoved,
        Payee,
        Treasury,
        Stake,
        Jail,
        Rotate,
        NewVal,
        Price,
        Describe,
        TokenListed,
        HubPaused,
        HubUnpaused,
        BnbPaused,
        BnbUnpaused,
        UpLocal,
        UpLocalCancel,
        UpQueued,
        UpRemote,
        UpKilled,
        LimitSet,
        LimitGone,
        RaiseApplied,
        SettingSvm,
        MinimumBites,
        Lie,
        Rogue,
        Spam,
        Live100,
        Live101,
        Live102,
        Live103,
        Live104,
        Live105,
        Live106,
        Live107,
        Live75a,
        Live75b,
        Live75c,
        Live75d,
        Live75e,
        Live75f,
        Live75g,
        Live75h
    }

    uint256 internal constant OPS = 76;

    struct Val {
        address op;
        address[] keys; // every address it can sign with, the operator address first
    }

    struct Asset {
        uint32 id;
        bool local; // home is SteemVM
        uint8 dec;
        address svm;
        address bnb;
    }

    /// One token's settings on one chain, as the votes made them.
    struct Rules {
        uint256 cap;
        uint256 daily;
        uint256 min;
        bool open;
    }

    struct Seen {
        uint64 at; // when it was proposed
        uint64 hubPauses; // pauses before it, on SteemVM
        uint64 bnbPauses;
        uint64 queuedAt; // on BNB, its clock
        uint64 queuedPauses;
    }

    /// The upgrade or set that waits on BNB.
    struct Waiting {
        uint256 number;
        bytes32 set;
        address target;
        address next;
        uint256 at;
        uint256 pauses;
        uint8 level; // of a validator set: 1 two thirds, 2 75%, 3 90%
    }

    event Broken(P what, uint256 code);
    event Refused(Op what, bytes4 why);

    uint256[OPS] public done;
    uint256 public broken; // one bit per property
    mapping(uint8 what => uint256) public code;

    uint256 public clock = 1_800_000_000;
    uint256 internal height = 700_000;
    int256 public skew; // BNB's clock minus SteemVM's
    uint256 internal waited; // time a liveness run has needed
    uint64 internal LOCAL;
    bytes4 internal why; // of the last refusal

    Val[] internal vals;
    mapping(address => uint256) internal keyFor;
    MockToken[6] internal coins; // SBD, SHERPA, USDT (BNB), LATE, CAKE (BNB), DOGE
    SvmBridgeCustody public custody;
    SvmBridgeTokens public tokens;
    SvmBridgeFees public book;
    SvmBridgeHub public hub;
    SvmBridgeSets public sets;
    SvmBridgeRpcs public rpcs;
    SvmBridgeVotes public votes;
    BridgeVault public vault;
    BridgeMinter public minter;
    Asset[] internal assets; // everything BNB accepts
    address[4] internal actors; // Refuser, Burner, Reenterer, Hungry
    address[] internal treasuries;

    // What must be true, tracked by the steps below.
    mapping(uint32 => uint256) internal openOut; // requested on SteemVM, not yet delivered
    mapping(uint32 => uint256) internal unpaid; // burned or locked on BNB, not yet paid out
    mapping(uint32 => uint256) internal openFees; // of transfers whose delivery isn't confirmed
    mapping(address => uint256) internal parked; // STEEM a recipient didn't accept
    uint256 internal allParked;
    mapping(uint256 id => address) internal deliveredBy;
    mapping(uint256 number => bool) internal paid;
    mapping(uint32 => mapping(uint256 hour => int256)) internal netSvm;
    mapping(uint32 => mapping(uint256 hour => int256)) internal netBnb;
    mapping(bytes32 => address[]) internal voters; // by digest or fact
    mapping(bytes32 => mapping(address => bool)) internal isVoter;
    mapping(uint256 number => address) internal carriedBy;
    bool internal hubPaused;
    uint256 internal hubPausedAt;
    uint256 internal hubPauses;
    uint256 internal hubPauseNonce;
    bool internal bnbPaused;
    uint256 internal bnbPausedAt; // BNB's clock
    uint256 internal bnbPausedReal; // the harness's clock
    uint256 internal bnbPauses;
    uint256 internal bnbPauseNonce;
    mapping(uint32 => Rules) internal svmRules;
    mapping(uint32 => Rules) internal bnbRules;
    mapping(bytes32 => uint256) internal svmRaiseAt; // when a raise was applied on SteemVM
    mapping(bytes32 => uint256) internal svmRaiseTo;
    mapping(bytes32 => uint256) internal svmRaisePauses;
    uint256 internal minUsd = 5 * ONE;
    uint256 internal feeBps = 10;
    uint256 internal minBalance = 5e15;
    uint256 internal rpcCount = 4;
    mapping(uint32 => bytes32) internal feedOf;
    mapping(uint32 => uint256) internal rateOf;
    mapping(bytes32 feed => uint256) internal price;
    mapping(bytes32 feed => uint256) internal priceAt;
    mapping(bytes32 => uint256) internal latestSvm; // highest vote number in effect, by subject
    mapping(bytes32 => uint256) internal latestBnb;
    mapping(address key => uint256) internal reportOf;
    mapping(address key => uint256) internal reportAt;
    Waiting internal upWaits;
    Waiting internal setWaits;
    mapping(uint256 number => Seen) internal seen;
    uint256[] internal ballots; // numbers of all votes but the spam
    uint256 internal noted;
    bytes32 internal checkedSet;
    uint256 internal nextKey = 0x9000;
    uint256 internal hourAt; // when the hour of the messenger fee began, and what it was then
    uint256 internal hourFrom;

    // ------------------------------------------------------------- deployment

    constructor() {
        LOCAL = uint64(block.chainid);
        vm.warp(clock);
        vm.roll(height);
        if (address(STAKING).code.length == 0) vm.etch(address(STAKING), type(MockStaking).runtimeCode);
        if (address(PRICES).code.length == 0) vm.etch(address(PRICES), type(MockPrices).runtimeCode);
        uint16[5] memory stakes = [2500, 2500, 2500, 2499, 1]; // 7499 and 7500 are both reachable
        for (uint256 i; i < 5; ++i) {
            _newVal(uint256(stakes[i]) * ONE);
        }
        _setPrice("STEEM/USD_External", 39e15, clock);
        _setPrice("SBD/USD_External", 39e16, clock);
        _coins();
        actors[0] = address(new Refuser());
        actors[1] = address(new Burner());
        actors[2] = address(new Reenterer());
        actors[3] = address(new Hungry()); // the tenth contract
        treasuries.push(address(0x73EA5));
        _deploySvm();
        for (uint256 i; i < 5; ++i) {
            require(_rotate(i), "register");
        }
        vm.prank(vals[0].keys[1]);
        hub.start();
        _deployBnb();
        for (uint32 i; i < 3; ++i) {
            _track(i);
        }
        (feedOf[0], rateOf[0]) = ("STEEM/USD_External", ONE);
        (feedOf[1], rateOf[1]) = ("SBD/USD_External", ONE);
        (feedOf[2], rateOf[2]) = ("STEEM/USD_External", 4e15);
        Reenterer(payable(actors[2])).arm(address(hub), address(custody), address(minter));
        vm.deal(alice, 1e12 * ONE);
        vm.deal(address(this), 1e12 * ONE); // Medusa takes the value of a pranked call from the caller
        vm.deal(mallory, 1e12 * ONE);
        for (uint256 i; i < 6; ++i) {
            coins[i].mint(alice, 1e12 * 10 ** coins[i].decimals());
            vm.prank(alice);
            coins[i].approve(address(custody), type(uint256).max);
            vm.prank(alice);
            coins[i].approve(address(vault), type(uint256).max);
        }
        // A new bridge is closed until the validators open it.
        (hubPaused, hubPausedAt) = (true, clock);
        require(_firstOpening(), "opening");
        // Two messengers join and USDT is listed (with limits) the normal way, so runs start from a working bridge.
        require(_join(0) && _join(1), "messengers");
        require(_listCoin(2), "usdt");
        (clock, height) = (clock + 1 days, height + 14_400); // so the proposals above don't count against anyone
        _tick();
        _setPrice("STEEM/USD_External", 39e15, clock);
        _setPrice("SBD/USD_External", 39e16, clock);
        (uint256 bit, uint256 c) = check();
        require(bit == 0 && c == 0 && broken == 0, "bad start");
    }

    function _coins() private {
        coins[0] = new MockToken("Steem Backed Dollars", "SBD", 18);
        coins[1] = new MockToken("Sherpa", "SHERPA", 18);
        coins[2] = new MockToken("Tether USD", "USDT", 6);
        coins[3] = new MockToken("Late", "LATE", 18);
        coins[4] = new MockToken("Cake", "CAKE", 18);
        coins[5] = new MockToken("Doge", "DOGE", 8);
    }

    function _first() private view returns (T.Token[] memory first) {
        first = new T.Token[](3);
        first[0] = T.Token(LOCAL, address(0), 18, "STEEM", "STEEM", NONE, NONE, ONE);
        // SBD starts with a cap and a daily limit, the others with "none".
        first[1] = T.Token(
            LOCAL, address(coins[0]), 18, "Steem Backed Dollars", "SBD", 100_000 * ONE, 20_000 * ONE, ONE / 10
        );
        first[2] = T.Token(LOCAL, address(coins[1]), 18, "Sherpa", "SHERPA", NONE, NONE, 100 * ONE);
    }

    /// Each contract's code is created right before its proxy. This contract's creates so far: 10.
    /// Next: custody 11/12, tokens 13/14, fees 15/16, sets 17/18, rpcs 19/20, votes 21/22, hub 23/24,
    /// vault 25/26, minter 27/28.
    function _deploySvm() private {
        address hubAt = _created(24);
        T.Token[] memory first = _first();
        {
            address[] memory a = new address[](3);
            uint256[] memory caps = new uint256[](3);
            uint256[] memory daily = new uint256[](3);
            for (uint256 i; i < 3; ++i) {
                (a[i], caps[i], daily[i]) = (first[i].token, first[i].cap, first[i].dailyLimit);
            }
            custody = SvmBridgeCustody(
                _proxy(
                    address(new SvmBridgeCustody()),
                    hubAt,
                    GOV,
                    abi.encodeCall(SvmBridgeCustody.init, (hubAt, GOV, WAIT, a, caps, daily))
                )
            );
        }
        {
            SvmBridgeTokens.PriceRule[] memory r = new SvmBridgeTokens.PriceRule[](3);
            r[0] = SvmBridgeTokens.PriceRule("STEEM/USD_External", ONE);
            r[1] = SvmBridgeTokens.PriceRule("SBD/USD_External", ONE);
            r[2] = SvmBridgeTokens.PriceRule("STEEM/USD_External", 4e15);
            tokens = SvmBridgeTokens(
                _proxy(
                    address(new SvmBridgeTokens()),
                    hubAt,
                    GOV,
                    abi.encodeCall(SvmBridgeTokens.init, (hubAt, custody, REMOTE, _created(26), first, r, 5 * ONE))
                )
            );
        }
        book = SvmBridgeFees(
            _proxy(
                address(new SvmBridgeFees()),
                hubAt,
                GOV,
                abi.encodeCall(SvmBridgeFees.init, (hubAt, treasuries[0], 10, 4e17))
            )
        );
        sets = SvmBridgeSets(
            _proxy(address(new SvmBridgeSets()), hubAt, GOV, abi.encodeCall(SvmBridgeSets.init, (hubAt, 14_400)))
        );
        {
            SvmBridgeRpcs.Rpc[] memory r = new SvmBridgeRpcs.Rpc[](4);
            r[0] = SvmBridgeRpcs.Rpc("one", "https://one.example", true);
            r[1] = SvmBridgeRpcs.Rpc("two", "https://two.example", true);
            r[2] = SvmBridgeRpcs.Rpc("three", "https://three.example", true);
            r[3] = SvmBridgeRpcs.Rpc("four", "https://four.example", true);
            rpcs = SvmBridgeRpcs(
                _proxy(address(new SvmBridgeRpcs()), hubAt, GOV, abi.encodeCall(SvmBridgeRpcs.init, (hubAt, r)))
            );
        }
        votes = SvmBridgeVotes(
            _proxy(
                address(new SvmBridgeVotes()),
                hubAt,
                GOV,
                abi.encodeCall(SvmBridgeVotes.init, (hubAt, custody, sets, rpcs, tokens, WAIT, WAIT))
            )
        );
        SvmBridgeHub.Config memory c;
        (c.custody, c.sets, c.rpcs, c.tokens, c.feeBook, c.votes) = (custody, sets, rpcs, tokens, book, votes);
        (c.gov, c.remoteChainId, c.minter) = (GOV, REMOTE, _created(28));
        (c.unpauseDelay, c.setInterval, c.messengerMinBalance) = (WAIT, 24 hours, 5e15);
        hub = SvmBridgeHub(
            _proxy(address(new SvmBridgeHub()), address(0), GOV, abi.encodeCall(SvmBridgeHub.init, (c)))
        );
        require(address(hub) == hubAt, "hub address");
    }

    function _deployBnb() private {
        address at = _created(28);
        vault = BridgeVault(
            _proxy(address(new BridgeVault()), at, address(0), abi.encodeCall(BridgeVault.init, (at)))
        );
        minter = BridgeMinter(
            _proxy(
                address(new BridgeMinter()),
                address(0),
                address(0),
                abi.encodeCall(
                    BridgeMinter.init,
                    (
                        _setOf(sets.activeHash()),
                        vault,
                        address(hub),
                        address(custody),
                        LOCAL,
                        _first(),
                        [WAIT, WAIT, WAIT, SET_WAIT]
                    )
                )
            )
        );
        require(address(minter) == at && address(vault) == tokens.remoteVault(), "minter address");
    }

    function _proxy(address code_, address upgrader, address gov, bytes memory init) private returns (address) {
        return address(new BridgeProxy(code_, upgrader, gov, init));
    }

    function _created(uint8 nonce) private view returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"d694", address(this), nonce)))));
    }

    /// The next release of a part: 0 hub, 1 custody, 2 votes, 3 sets, 4 rpcs, 5 tokens, 6 fees, 7 minter, 8 vault.
    function _newCode(uint256 part) internal returns (address) {
        uint256 r = SvmBridgeHub(_part(part)).bridgeRelease() + 1;
        if (part == 0) return address(new HubV2(r));
        if (part == 1) return address(new CustodyV2(r));
        if (part == 2) return address(new VotesV2(r));
        if (part == 3) return address(new SetsV2(r));
        if (part == 4) return address(new RpcsV2(r));
        if (part == 5) return address(new TokensV2(r));
        if (part == 6) return address(new FeesV2(r));
        if (part == 7) return address(new MinterV2(r));
        return address(new VaultV2(r));
    }

    function _part(uint256 part) internal view returns (address) {
        return [
            address(hub),
            address(custody),
            address(votes),
            address(sets),
            address(rpcs),
            address(tokens),
            address(book),
            address(minter),
            address(vault)
        ][part];
    }

    function _codeOf(address proxy) internal view returns (address) {
        return BridgeProxy(payable(proxy)).currentCode();
    }

    function _newVal(uint256 stake) internal {
        address op = _key();
        vals.push();
        Val storage v = vals[vals.length - 1];
        v.op = op;
        v.keys.push(op);
        STAKING.set(op, stake, 3);
    }

    function _key() internal returns (address a) {
        uint256 k = nextKey++;
        a = vm.addr(k);
        keyFor[a] = k;
    }

    function _setPrice(string memory name, uint256 rate, uint256 at) internal {
        bytes32 feed;
        assembly ("memory-safe") {
            feed := mload(add(name, 32))
        }
        (price[feed], priceAt[feed]) = (rate, at);
        PRICES.set(name, rate, at);
    }

    // --------------------------------------------------------------- plumbing

    function _fail(P what, uint256 why_) internal {
        if (broken >> uint8(what) & 1 == 1) return;
        broken |= 1 << uint8(what);
        code[uint8(what)] = why_;
        emit Broken(what, why_);
    }

    function _tick() internal {
        vm.warp(clock);
        vm.roll(height);
    }

    function _pass(uint256 dt) internal {
        clock += dt;
        waited += dt;
        height += dt / 6;
        _tick();
        _check();
    }

    /// What time it is on BNB.
    function _bnow() internal view returns (uint256) {
        return uint256(int256(clock) + skew);
    }

    function _raw(address from, address to, uint256 value, uint256 gasLimit, bytes memory data)
        internal
        returns (bool ok, bytes memory ret)
    {
        bool far = to == address(minter) || to == address(vault);
        if (far) vm.warp(_bnow());
        vm.prank(from);
        if (gasLimit == 0) (ok, ret) = to.call{value: value}(data);
        else (ok, ret) = to.call{value: value, gas: gasLimit}(data);
        if (far) vm.warp(clock);
    }

    function _call(Op what, address from, address to, uint256 value, bytes memory data) internal returns (bool) {
        return _callGas(what, from, to, value, 0, data);
    }

    function _callGas(Op what, address from, address to, uint256 value, uint256 gasLimit, bytes memory data)
        internal
        returns (bool ok)
    {
        bytes memory ret;
        (ok, ret) = _raw(from, to, value, gasLimit, data);
        if (!ok) {
            why = bytes4(ret);
            emit Refused(what, why);
            return false;
        }
        ++done[uint8(what)];
        if (what == Op.Propose || what == Op.Join || what == Op.Leave || what == Op.Drop) _note(true);
    }

    /// Remembers new votes, and how many pauses there had been when they were made.
    function _note(bool real) internal {
        for (uint256 n = votes.count(); noted < n;) {
            seen[++noted] = Seen(uint64(clock), uint64(hubPauses), uint64(bnbPauses), 0, 0);
            if (real) ballots.push(noted);
        }
    }

    function _sig(address signer, bytes32 digest) internal returns (T.Sig memory) {
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(keyFor[signer], digest);
        if (uint256(s) > HALF_N) {
            s = bytes32(0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141 - uint256(s));
        }
        if (ecrecover(digest, v, r, s) != signer) v = v == 27 ? 28 : 27;
        return T.Sig(0, v, r, s);
    }

    function _setOf(bytes32 h) internal view returns (T.ValidatorSet memory) {
        SvmBridgeSets.SetData memory d = sets.getSet(h);
        return T.ValidatorSet(d.nonce, d.signers, d.weights);
    }

    /// The address validator i has in the active set, or zero.
    function _member(uint256 i) internal view returns (address) {
        return _memberOf(i, sets.activeHash());
    }

    function _memberOf(uint256 i, bytes32 h) internal view returns (address) {
        address[] storage k = vals[i].keys;
        for (uint256 j = k.length; j > 0; --j) {
            if (sets.weightIn(h, k[j - 1]) != 0) return k[j - 1];
        }
        return address(0);
    }

    /// Signatures stored on the hub, in the order the minter wants, as a messenger reads them.
    function _stored(T.ValidatorSet memory set, bytes32 digest) internal view returns (T.Sig[] memory out) {
        (address[] memory signers, T.Sig[] memory sigs,) = hub.signaturesOf(digest);
        out = new T.Sig[](signers.length);
        uint256 n;
        for (uint256 i; i < set.signers.length; ++i) {
            for (uint256 k; k < signers.length; ++k) {
                if (signers[k] != set.signers[i]) continue;
                out[n] = sigs[k];
                out[n++].index = uint16(i);
            }
        }
        assembly ("memory-safe") {
            mstore(out, n)
        }
    }

    /// Weight of the distinct members of `set` that really signed.
    function _weight(T.ValidatorSet memory set, T.Sig[] memory sigs, bytes32 digest) internal pure returns (uint256 w) {
        bool[] memory had = new bool[](set.signers.length);
        for (uint256 i; i < sigs.length; ++i) {
            uint256 x = sigs[i].index;
            if (x >= had.length || had[x]) continue;
            if (ecrecover(digest, sigs[i].v, sigs[i].r, sigs[i].s) != set.signers[x]) continue;
            had[x] = true;
            w += set.weights[x];
        }
    }

    function _vote(bytes32 what, address who) internal {
        if (isVoter[what][who]) return;
        isVoter[what][who] = true;
        voters[what].push(who);
    }

    function _voted(bytes32 what, bytes32 set) internal view returns (uint256 w) {
        address[] storage v = voters[what];
        for (uint256 i; i < v.length; ++i) {
            w += sets.weightIn(set, v[i]);
        }
    }

    /// Current hour and the 24 before it, as the spec says ("rolling 24 hours, in hourly steps").
    function _sum(mapping(uint256 => int256) storage net, uint256 time) internal view returns (int256 total) {
        for (uint256 i; i <= 24; ++i) {
            total += net[time / 3600 - i];
        }
    }

    function _digest(bytes32 h) internal view returns (bytes32) {
        bytes32 domain = keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("SteemVM Bridge"),
                keccak256("1"),
                uint256(REMOTE),
                address(minter)
            )
        );
        return keccak256(abi.encodePacked(hex"1901", domain, h));
    }

    function _nonce(uint256 n) internal view returns (uint256) {
        return uint256(seen[n].at) * 2 ** 32 + n;
    }

    function _asset(uint32 id) internal view returns (Asset memory a) {
        for (uint256 i; i < assets.length; ++i) {
            if (assets[i].id == id) return assets[i];
        }
        revert("unknown asset");
    }

    function _track(uint32 id) internal {
        T.Token memory t = tokens.token(id).info;
        assets.push(
            Asset(id, t.chainId == LOCAL, t.decimals, t.chainId == LOCAL ? t.token : address(0), minter.tokenOf(id))
        );
        bnbRules[id] = Rules(t.cap, t.dailyLimit, t.minAmount, true);
        if (id < 3) svmRules[id] = bnbRules[id];
    }

    /// Whether `amount` is worth less than the minimum in dollars, by the last price if it's less than a day old.
    function _tooSmall(uint32 id, uint256 amount) internal view returns (bool) {
        bytes32 feed = feedOf[id];
        uint256 p = price[feed];
        if (minUsd == 0 || feed == 0 || rateOf[id] == 0 || p == 0 || p > NONE) return false;
        if (priceAt[feed] > clock || clock - priceAt[feed] > 1 days) return false;
        return amount * p * rateOf[id] < minUsd * ONE * 10 ** _asset(id).dec;
    }

    // ------------------------------------------------------------- invariants

    /// Everything that must hold between any two transactions. Returns 1 + the property that doesn't.
    function check() public view returns (uint256, uint256) {
        uint32[] memory ids = new uint32[](assets.length);
        for (uint256 i; i < assets.length; ++i) {
            Asset memory a = assets[i];
            ids[i] = a.id;
            uint256 transit = openOut[a.id] + unpaid[a.id];
            uint256 fees = a.svm == address(0) && a.id != 0 ? 0 : custody.fees(a.id);
            if (a.local) {
                uint256 locked = custody.locked(a.id);
                if (ERC20(a.bnb).totalSupply() + transit != locked) return (uint256(P.Accounting) + 1, a.id);
                uint256 have = a.id == 0
                    ? address(custody).balance - allParked
                    : a.svm == address(0) ? 0 : ERC20(a.svm).balanceOf(address(custody));
                if (have != locked + fees) return (uint256(P.Balances) + 1, a.id);
            } else {
                uint256 locked = vault.locked(a.bnb);
                uint256 supply = a.svm == address(0) ? 0 : ERC20(a.svm).totalSupply();
                if (supply + transit != locked) return (uint256(P.Accounting) + 1, a.id);
                if (ERC20(a.bnb).balanceOf(address(vault)) != locked) return (uint256(P.Balances) + 1, a.id);
                if (a.svm != address(0) && ERC20(a.svm).balanceOf(address(custody)) != fees) {
                    return (uint256(P.Balances) + 1, 50 + a.id);
                }
            }
            if (fees != 0 || openFees[a.id] != 0) {
                uint256 owed = openFees[a.id] + book.validatorPool(a.id);
                for (uint256 k; k < vals.length; ++k) {
                    owed += book.owed(vals[k].op, a.id);
                }
                for (uint256 k; k < treasuries.length; ++k) {
                    owed += book.owed(treasuries[k], a.id);
                }
                if (owed != fees) return (uint256(P.Fees) + 1, 100 + a.id);
            }
            BridgeMinter.Asset memory b = minter.assetInfo(a.id);
            Rules storage r = bnbRules[a.id];
            if (b.cap != r.cap || b.dailyLimit != r.daily || b.minAmount != r.min || b.open != r.open) {
                return (uint256(P.Settings) + 1, 100 + a.id);
            }
            if (!tokens.isListed(a.id)) continue;
            SvmBridgeTokens.Row memory row = tokens.token(a.id);
            (bytes32 feed, uint256 rate) = tokens.priceRule(a.id);
            if (
                row.minAmount != svmRules[a.id].min || row.open != svmRules[a.id].open || feed != feedOf[a.id]
                    || rate != rateOf[a.id]
            ) return (uint256(P.Settings) + 1, 200 + a.id);
        }
        if (custody.unclaimed(actors[0]) != parked[actors[0]] || custody.unclaimed(actors[1]) != parked[actors[1]]) {
            return (uint256(P.Payouts) + 1, 1);
        }
        if (Reenterer(payable(actors[2])).hits() != 0) return (uint256(P.Payouts) + 1, 2);
        if (
            tokens.minUsd() != minUsd || book.bridgeFeeBps() != feeBps || hub.messengerMinBalance() != minBalance
                || rpcs.list().length != rpcCount || rpcs.providersWithout(0) < 3
        ) return (uint256(P.Settings) + 1, 1);
        if (hub.paused() != hubPaused) return (uint256(P.PauseHolds) + 1, 20);
        if (minter.paused() != bnbPaused) return (uint256(P.PauseHolds) + 1, 21);
        if (hub.retired() || hub.minter() != address(minter) || custody.controller() != address(hub)) {
            return (uint256(P.Settings) + 1, 2);
        }

        bytes32 active = sets.activeHash();
        if (active != checkedSet) {
            T.ValidatorSet memory s = _setOf(active);
            uint256 sum;
            for (uint256 i; i < s.signers.length; ++i) {
                if (s.weights[i] == 0 || (i > 0 && s.signers[i] <= s.signers[i - 1])) {
                    return (uint256(P.Weights) + 1, 1);
                }
                if (sets.weightIn(active, s.signers[i]) != s.weights[i]) return (uint256(P.Weights) + 1, 2);
                sum += s.weights[i];
            }
            if (sum != 10_000) return (uint256(P.Weights) + 1, 3);
        }
        uint64 mine = sets.nonceOf(active);
        bytes32 theirs = minter.setHash();
        if (theirs != active && (uint32(minter.setNonce()) != uint32(mine) + 1 || uint32(sets.nonceOf(theirs)) != uint32(mine) + 1)) {
            return (uint256(P.SetsInStep) + 1, 1);
        }
        return (0, 0);
    }

    /// Runs after every action: the invariants, and that SteemVM's limits rose only by a vote and 48 h later.
    function _check() internal {
        (bool ok, bytes memory ret) = address(this).staticcall(abi.encodeCall(this.check, ()));
        if (!ok) {
            _fail(P.Harness, 1);
        } else {
            (uint256 bit, uint256 why_) = abi.decode(ret, (uint256, uint256));
            if (bit != 0) _fail(P(bit - 1), why_);
        }
        checkedSet = sets.activeHash();
        for (uint256 i; i < assets.length; ++i) {
            uint32 id = assets[i].id;
            if (!tokens.isListed(id)) continue;
            svmRules[id].cap = _checkRaise(T.SET_CAP, id, svmRules[id].cap, custody.capOf(id));
            svmRules[id].daily = _checkRaise(T.SET_DAILY_LIMIT, id, svmRules[id].daily, custody.dailyLimitOf(id));
        }
    }

    function _checkRaise(uint8 kind, uint32 id, uint256 old, uint256 now_) private returns (uint256) {
        if (now_ == old) return old;
        bytes32 g = keccak256(abi.encode(kind, id));
        if (svmRaiseTo[g] != now_) _fail(P.Settings, 300 + kind);
        if (now_ > old) {
            ++done[uint8(Op.RaiseApplied)];
            if (now_ == NONE) ++done[uint8(Op.LimitGone)];
            if (clock < svmRaiseAt[g] + WAIT) _fail(P.Timelocks, 7);
            if (hubPauses != svmRaisePauses[g]) _fail(P.Timelocks, 8); // a pause cancels what waits
        }
        return now_;
    }

    function _is(P what) internal view returns (bool) {
        return broken >> uint8(what) & 1 == 1;
    }

    // ------------------------------------------- joining and listing, used from the constructor on

    function _rotate(uint256 i) internal returns (bool ok) {
        Val storage v = vals[i];
        address k = _key();
        bytes32 h = keccak256(
            abi.encode(
                keccak256("RegisterBridgeKey(address operator,address bridgeKey,uint256 nonce)"),
                v.op,
                k,
                sets.keyNonce(v.op)
            )
        );
        T.Sig memory s = _sig(v.op, keccak256(abi.encodePacked(hex"1901", sets.domainSeparator(), h)));
        ok = _call(Op.Rotate, k, address(sets), 0, abi.encodeCall(sets.registerBridgeKey, (v.op, s.v, s.r, s.s)));
        if (ok) v.keys.push(k);
    }

    /// Implemented with the other steps; the constructor needs them.
    function _join(uint256 i) internal virtual returns (bool) {}
    function _firstOpening() internal virtual returns (bool) {}
    function _listCoin(uint256 c) internal virtual returns (bool) {}
}
