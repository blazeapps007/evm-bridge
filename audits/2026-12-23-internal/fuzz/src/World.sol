// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "bridge/SvmBridgeCustody.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeSets} from "bridge/SvmBridgeSets.sol";
import {SvmBridgeRpcs} from "bridge/SvmBridgeRpcs.sol";
import {SvmBridgeTokens} from "bridge/SvmBridgeTokens.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {BridgeVault} from "bridge/BridgeVault.sol";
import {Cheats, MockToken, MockStaking} from "./Mocks.sol";

/// Both sides of the bridge, the validators' keys, and one function per real-world step. Every step that
/// succeeds is checked against rules written here independently of the contracts (own constants, own sums).
contract World {
    Cheats internal constant vm = Cheats(0x7109709ECfa91a80626fF3989D68f67F5b1DD12D);
    MockStaking internal constant STAKING = MockStaking(0x0000000000000000000000000000000000000800);
    address internal constant GOV = 0x7b5Fe22B5446f7C62Ea27B8BD71CeF94e03f3dF2;
    uint64 internal constant REMOTE = 56;
    uint256 internal constant ONE = 1e18;
    uint256 internal constant HALF_N = 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0;
    address internal constant alice = address(0xA11CE);
    address internal constant bob = address(0xB0B);
    address internal constant mallory = address(0xBAD);

    // The rules, from the spec and not from BridgeTypes, so a wrong constant there is noticed.
    uint256 internal constant NEED = 7_500;
    uint256 internal constant NEED_PAUSE = 6_700;
    uint256 internal constant NEED_FAST = 9_000;

    enum P {
        Accounting,
        Balances,
        Fees,
        Once,
        Limits,
        Weights,
        SetsInStep,
        Strangers,
        Threshold,
        PauseHolds,
        Timelocks,
        LivePause,
        LiveUnpause,
        LiveSet,
        LiveDeliver,
        LivePay,
        LiveMigrate,
        LiveRelayer,
        DailyAcrossMigration,
        PauseSurvivesMigration,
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
        ConfirmS,
        Join,
        Leave,
        Drop,
        Claim,
        RaiseFee,
        Fund,
        Stake,
        Jail,
        Rotate,
        NewVal,
        Describe,
        Replace,
        HubPaused,
        HubUnpaused,
        BnbPaused,
        BnbUnpaused,
        TokenListed,
        Migrated,
        SetActive,
        RelayerRemoved,
        RaiseApplied,
        Lie,
        Rogue,
        Spam,
        LivePauseOk,
        LiveUnpauseOk,
        LiveSetOk,
        LiveDeliverOk,
        LivePayOk,
        LiveMigrateOk,
        LiveRelayerOk
    }

    struct Val {
        address op;
        address[] keys; // every address it can sign with, the operator address first
    }

    struct Asset {
        uint32 id;
        bool local; // home is SteemVM
        address svm;
        address bnb;
        uint256 min;
    }

    event Broken(P what, uint256 code);
    event Refused(Op what, bytes4 why);

    uint256[49] public done;
    uint256 public broken; // one bit per property
    mapping(uint8 what => uint256) public code;

    uint256 internal clock = 1_800_000_000;
    uint256 internal height = 700_000;
    uint64 internal LOCAL;

    Val[] internal vals;
    mapping(address => uint256) internal keyFor;
    MockToken[6] internal coins; // SBD, SHERPA, USDT (BNB), LATE, CAKE (BNB), DOGE
    SvmBridgeCustody public custody;
    SvmBridgeTokens public tokens;
    SvmBridgeHub public hub;
    SvmBridgeSets public sets;
    SvmBridgeRpcs public rpcs;
    BridgeVault public vault;
    BridgeMinter[] public minters; // the last one is live
    BridgeMinter[] internal spares; // replacements waiting for a vote
    Asset[] internal assets; // everything BNB accepts

    // What must be true, tracked by the steps below.
    mapping(uint32 => uint256) internal openOut; // requested on SteemVM, not yet delivered
    mapping(uint32 => uint256) internal unpaid; // burned or locked on BNB, not yet paid out
    uint256 internal openFees;
    mapping(uint256 id => address) internal deliveredBy;
    mapping(address minter => mapping(uint256 number => bool)) internal paid;
    mapping(uint32 => mapping(uint256 hour => int256)) internal netSvm;
    mapping(address => mapping(uint32 => mapping(uint256 => int256))) internal netBnb;
    mapping(uint32 => mapping(uint256 => int256)) internal netBnbAll; // same, across migrations
    mapping(bytes32 => address[]) internal voters; // by digest or fact
    mapping(bytes32 => mapping(address => bool)) internal isVoter;
    mapping(uint256 nonce => address) internal carriedOn;
    bool internal hubPaused;
    uint256 internal hubPausedAt;
    mapping(address => bool) internal bnbPaused;
    mapping(address => uint256) internal bnbPausedAt;
    mapping(uint32 => uint256) internal svmCap;
    mapping(uint32 => uint256) internal svmDaily;
    mapping(bytes32 => uint256) internal svmRaiseAt; // when a raise was applied on SteemVM
    mapping(bytes32 => uint256) internal svmRaiseTo;
    mapping(bytes32 => uint256) internal svmRaisePauses; // pauses seen when it was applied
    uint256 internal pauses;
    uint256[] internal votes; // nonces of all actions but the spam
    uint256 internal noted;
    bytes32 internal checkedSet;
    uint256 internal nextKey = 0x9000;

    // ------------------------------------------------------------- deployment

    constructor() {
        LOCAL = uint64(block.chainid);
        vm.warp(clock);
        vm.roll(height);
        if (address(STAKING).code.length == 0) vm.etch(address(STAKING), type(MockStaking).runtimeCode);
        uint16[5] memory stakes = [2500, 2500, 2500, 2499, 1]; // 7499 and 7500 are both reachable
        for (uint256 i; i < 5; ++i) {
            _newVal(uint256(stakes[i]) * ONE);
        }
        coins[0] = new MockToken("Steem Backed Dollars", "SBD", 18);
        coins[1] = new MockToken("Sherpa", "SHERPA", 18);
        coins[2] = new MockToken("Tether USD", "USDT", 6);
        coins[3] = new MockToken("Late", "LATE", 18);
        coins[4] = new MockToken("Cake", "CAKE", 18);
        coins[5] = new MockToken("Doge", "DOGE", 8);

        T.Token[] memory first = new T.Token[](3);
        first[0] = T.Token(LOCAL, address(0), 18, "STEEM", "STEEM", 25_000 * ONE, 5_000 * ONE, ONE);
        first[1] = T.Token(LOCAL, address(coins[0]), 18, "Steem Backed Dollars", "SBD", 100 * ONE, 50 * ONE, ONE / 10);
        first[2] =
            T.Token(LOCAL, address(coins[1]), 18, "Sherpa", "SHERPA", 3_000_000 * ONE, 500_000 * ONE, 100 * ONE);
        // This contract's creates so far: 6. Next: custody (7), token list (8), hub (9), minter (10).
        address hubAt = _created(9);
        address minterAt = _created(10);
        address[] memory a = new address[](3);
        uint256[] memory caps = new uint256[](3);
        uint256[] memory daily = new uint256[](3);
        for (uint256 i; i < 3; ++i) {
            (a[i], caps[i], daily[i]) = (first[i].token, first[i].cap, first[i].dailyLimit);
        }
        custody = new SvmBridgeCustody(hubAt, GOV, 48 hours, a, caps, daily);
        tokens = new SvmBridgeTokens(hubAt, custody, REMOTE, minterAt, first);
        SvmBridgeRpcs.Rpc[] memory r = new SvmBridgeRpcs.Rpc[](4);
        r[0] = SvmBridgeRpcs.Rpc("one", "https://one.example", true);
        r[1] = SvmBridgeRpcs.Rpc("two", "https://two.example", true);
        r[2] = SvmBridgeRpcs.Rpc("three", "https://three.example", true);
        r[3] = SvmBridgeRpcs.Rpc("four", "https://four.example", true);
        hub = new SvmBridgeHub(
            SvmBridgeHub.Config(
                custody, GOV, REMOTE, minterAt, tokens, 48 hours, 48 hours, 24 hours, 14_400, 5e15, 2 * ONE
            ),
            r
        );
        require(address(hub) == hubAt, "hub address");
        sets = hub.sets();
        rpcs = hub.rpcs();
        for (uint256 i; i < 5; ++i) {
            require(_rotate(i), "register");
        }
        vm.prank(vals[0].keys[1]);
        hub.start();
        BridgeMinter m = new BridgeMinter(
            _setOf(sets.activeHash()), address(hub), address(custody), LOCAL, address(0), first, _delays()
        );
        require(address(m) == minterAt, "minter address");
        minters.push(m);
        vault = m.vault();
        for (uint32 i; i < 3; ++i) {
            _track(i, m);
        }
        vm.deal(alice, 1e9 * ONE);
        vm.deal(address(this), 1e9 * ONE); // Medusa takes the value of a pranked call from the caller
        vm.deal(mallory, 1e9 * ONE);
        for (uint256 i; i < 6; ++i) {
            coins[i].mint(alice, 1e9 * 10 ** coins[i].decimals());
            vm.prank(alice);
            coins[i].approve(address(custody), type(uint256).max);
            vm.prank(alice);
            coins[i].approve(address(vault), type(uint256).max);
        }
        // Two relayers join and USDT is listed the normal way, so runs start from a working bridge.
        require(_join(0) && _join(1), "relayers");
        require(_listCoin(2), "usdt");
        hub.fundRewards{value: 0}();
        (uint256 bit,) = check();
        require(bit == 0, "bad start");
    }

    function _delays() internal pure returns (uint256[3] memory) {
        return [uint256(48 hours), 48 hours, 7 days];
    }

    function _created(uint8 nonce) internal view returns (address) {
        return address(uint160(uint256(keccak256(abi.encodePacked(hex"d694", address(this), nonce)))));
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

    // --------------------------------------------------------------- plumbing

    /// True in BridgeFuzzKnown: stays away from the problems already found, to look for others.
    function _skipKnown() internal pure virtual returns (bool) {
        return false;
    }

    function _fail(P what, uint256 why) internal {
        if (_skipKnown() && (what == P.DailyAcrossMigration || what == P.PauseSurvivesMigration)) return;
        if (broken >> uint8(what) & 1 == 1) return;
        broken |= 1 << uint8(what);
        code[uint8(what)] = why;
        emit Broken(what, why);
    }

    function _tick() internal {
        vm.warp(clock);
        vm.roll(height);
    }

    function _pass(uint256 dt) internal {
        clock += dt;
        height += dt / 6;
        _tick();
        _check();
    }

    function _call(Op what, address from, address to, uint256 value, bytes memory data) internal returns (bool ok) {
        bytes memory ret;
        vm.prank(from);
        (ok, ret) = to.call{value: value}(data);
        if (!ok) {
            emit Refused(what, bytes4(ret));
            return false;
        }
        ++done[uint8(what)];
        if (what == Op.Propose || what == Op.Join || what == Op.Leave || what == Op.Drop) {
            for (uint256 n = hub.actionCount(); noted < n;) {
                votes.push(++noted);
            }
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

    function _live() internal view returns (BridgeMinter) {
        return minters[minters.length - 1];
    }

    /// Signatures stored on the hub, in the order the minter wants, as a relayer reads them.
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
        bool[] memory seen = new bool[](set.signers.length);
        for (uint256 i; i < sigs.length; ++i) {
            uint256 x = sigs[i].index;
            if (x >= seen.length || seen[x]) continue;
            if (ecrecover(digest, sigs[i].v, sigs[i].r, sigs[i].s) != set.signers[x]) continue;
            seen[x] = true;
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
    function _sum(mapping(uint256 => int256) storage net) internal view returns (int256 total) {
        for (uint256 i; i <= 24; ++i) {
            total += net[clock / 3600 - i];
        }
    }

    function _digest(BridgeMinter m, bytes32 h) internal view returns (bytes32) {
        return keccak256(abi.encodePacked(hex"1901", m.domainSeparator(), h));
    }

    function _asset(uint32 id) internal view returns (Asset memory a) {
        for (uint256 i; i < assets.length; ++i) {
            if (assets[i].id == id) return assets[i];
        }
        revert("unknown asset");
    }

    function _track(uint32 id, BridgeMinter m) internal {
        SvmBridgeTokens.Row memory r = tokens.token(id);
        assets.push(Asset(id, r.info.chainId == LOCAL, r.svmToken, m.tokenOf(id), r.info.minAmount));
        svmCap[id] = r.info.cap;
        svmDaily[id] = r.info.dailyLimit;
        if (r.info.chainId == LOCAL) assets[assets.length - 1].svm = r.info.token;
    }

    // -------------------------------------------------- steps: transfers

    function _out(uint32 id, uint256 amount, uint256 fee, address to) internal returns (bool ok) {
        bool wasPaused = hub.paused();
        address from = alice;
        ok = _call(
            Op.Out, from, address(hub), id == 0 ? amount + fee : fee, abi.encodeCall(hub.bridgeOut, (id, to, amount, fee))
        );
        if (!ok) return false;
        if (wasPaused) _fail(P.PauseHolds, 1);
        openOut[id] += amount;
        openFees += fee;
        netSvm[id][clock / 3600] -= int256(amount);
        if (_asset(id).local && custody.locked(id) > custody.capOf(id)) _fail(P.Limits, 1);
        if (hub.withdrawal(custody.lastId()).amount != amount) _fail(P.Accounting, 100);
    }

    function _back(BridgeMinter m, uint32 id, uint256 amount) internal returns (bool ok) {
        Asset memory a = _asset(id);
        bool wasPaused = m.paused();
        ok = a.local
            ? _call(Op.Back, bob, address(m), 0, abi.encodeCall(m.returnTokens, (id, amount, alice)))
            : _call(Op.Back, alice, address(m), 0, abi.encodeCall(m.depositTokens, (id, amount, alice)));
        if (!ok) return false;
        if (wasPaused) _fail(P.PauseHolds, 2);
        unpaid[id] += amount;
        netBnb[address(m)][id][clock / 3600] -= int256(amount);
        netBnbAll[id][clock / 3600] -= int256(amount);
        if (!a.local && vault.locked(a.bnb) > m.assetInfo(id).cap) _fail(P.Limits, 2);
    }

    function _signW(uint256 id, uint256 i) internal returns (bool any) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        bytes32 d = hub.withdrawalDigest(id);
        T.Sig[] memory s = new T.Sig[](1);
        for (uint256 j; j < vals[i].keys.length; ++j) {
            address k = vals[i].keys[j];
            if (!sets.canSign(k)) continue;
            s[0] = _sig(k, d);
            if (_call(Op.SignW, k, address(hub), 0, abi.encodeCall(hub.signWithdrawals, (ids, s)))) any = true;
        }
    }

    function _deliver(BridgeMinter m, uint256 id, address relayer, T.ValidatorSet memory set, T.Sig[] memory s)
        internal
        returns (bool ok)
    {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        bool wasPaused = m.paused();
        ok = _call(
            Op.Deliver, relayer, address(m), 0, abi.encodeCall(m.deliver, (id, w.asset, w.to, w.amount, set, s))
        );
        if (!ok) return false;
        if (wasPaused) _fail(P.PauseHolds, 3);
        if (deliveredBy[id] != address(0)) _fail(P.Once, 1);
        else openOut[w.asset] -= w.amount;
        deliveredBy[id] = relayer;
        bytes32 d = _digest(m, T.hashDeliver(id, w.asset, w.to, w.amount));
        if (_weight(set, s, d) < NEED || T.setHash(set) != m.setHash()) _fail(P.Threshold, 1);
        BridgeMinter.Asset memory a = m.assetInfo(w.asset);
        netBnb[address(m)][w.asset][clock / 3600] += int256(w.amount);
        netBnbAll[w.asset][clock / 3600] += int256(w.amount);
        if (_sum(netBnb[address(m)][w.asset]) > int256(a.dailyLimit)) _fail(P.Limits, 3);
        else if (_sum(netBnbAll[w.asset]) > int256(a.dailyLimit)) _fail(P.DailyAcrossMigration, 1);
        if (!a.home && ERC20(a.token).totalSupply() > a.cap) _fail(P.Limits, 4);
    }

    function _confirmW(uint256 id, uint256 i) internal returns (bool ok) {
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(id, deliveredBy[id]);
        address k = _member(i);
        if (k == address(0) || f[0].relayer == address(0)) return false;
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        ok = _call(Op.ConfirmW, k, address(hub), 0, abi.encodeCall(hub.confirmDeliveries, (f)));
        if (!ok || w.delivered) return ok;
        bytes32 v = keccak256(abi.encode("w", id));
        _vote(v, k);
        if (!hub.withdrawal(id).delivered) return ok;
        openFees -= w.fee;
        if (_voted(v, sets.activeHash()) < NEED) _fail(P.Threshold, 2);
    }

    function _returnFact(BridgeMinter m, uint256 n) internal view returns (SvmBridgeHub.ReturnFact[] memory f) {
        BridgeMinter.Return memory r = m.returnsFrom(n, 1)[0];
        f = new SvmBridgeHub.ReturnFact[](1);
        f[0] = SvmBridgeHub.ReturnFact(address(m), n, r.asset, r.sender, r.to, r.amount);
    }

    function _confirmR(BridgeMinter m, uint256 n, uint256 i) internal returns (bool ok) {
        address k = _member(i);
        if (k == address(0)) return false;
        bool before = hub.returnState(address(m), n).finalizedAt != 0;
        ok = _call(Op.ConfirmR, k, address(hub), 0, abi.encodeCall(hub.confirmReturns, (_returnFact(m, n))));
        if (!ok || before) return ok;
        bytes32 v = keccak256(abi.encode("r", m, n));
        _vote(v, k);
        if (hub.returnState(address(m), n).finalizedAt != 0 && _voted(v, sets.activeHash()) < NEED) {
            _fail(P.Threshold, 3);
        }
    }

    function _pay(BridgeMinter m, uint256 n, address caller) internal returns (bool ok) {
        BridgeMinter.Return memory r = m.returnsFrom(n, 1)[0];
        bool wasPaused = hub.paused();
        ok = _call(Op.Pay, caller, address(hub), 0, abi.encodeCall(hub.payOut, (address(m), n)));
        if (!ok) return false;
        if (wasPaused) _fail(P.PauseHolds, 4);
        if (paid[address(m)][n]) _fail(P.Once, 2);
        else unpaid[r.asset] -= r.amount;
        paid[address(m)][n] = true;
        netSvm[r.asset][clock / 3600] += int256(r.amount);
        if (_sum(netSvm[r.asset]) > int256(custody.dailyLimitOf(r.asset))) _fail(P.Limits, 5);
        if (custody.kindOf(r.asset) == SvmBridgeCustody.AssetKind.Wrapped) {
            if (ERC20(custody.tokenOf(r.asset)).totalSupply() > custody.capOf(r.asset)) _fail(P.Limits, 6);
        }
    }

    // -------------------------------------------------- steps: votes

    function _signA(uint256 nonce, uint8 kind, address target, uint256 value, uint256 i) internal returns (bool ok) {
        address k = _member(i);
        if (k == address(0)) return false;
        bool isNew = nonce == hub.actionCount() + 1;
        uint256 passed = isNew ? 0 : hub.action(nonce).passedAt;
        bytes32 d = _digest(BridgeMinter(hub.minter()), T.hashAction(nonce, kind, target, value));
        T.Sig memory s = _sig(k, d);
        ok = _call(
            isNew ? Op.Propose : Op.SignA,
            k,
            address(hub),
            0,
            abi.encodeCall(hub.signAction, (nonce, kind, target, value, s))
        );
        if (!ok) return false;
        _vote(d, k);
        if (passed != 0 || hub.action(nonce).passedAt == 0) return ok;
        ++done[uint8(Op.Passed)];
        if (_voted(d, sets.activeHash()) < (kind == T.PAUSE ? NEED_PAUSE : NEED)) _fail(P.Threshold, 4);
        if (kind == T.PAUSE) {
            ++done[uint8(Op.HubPaused)];
            hubPaused = true;
            hubPausedAt = clock;
            ++pauses;
        }
    }

    function _signOpen(uint256 nonce, uint256 i) internal returns (bool) {
        SvmBridgeHub.Action memory a = hub.action(nonce);
        return _signA(nonce, a.kind, a.target, a.value, i);
    }

    function _applyV(uint256 nonce, address caller) internal returns (bool ok) {
        SvmBridgeHub.Action memory a = hub.action(nonce);
        uint32 id = uint32(uint160(a.target));
        bytes32 d = hub.actionDigest(nonce);
        ok = _call(Op.Apply, caller, address(hub), 0, abi.encodeCall(hub.applyVote, (nonce)));
        if (!ok) return false;
        if (a.passedAt == 0 || a.applied) _fail(P.Threshold, 5);
        if (a.kind == T.UNPAUSE) {
            ++done[uint8(Op.HubUnpaused)];
            if (!hubPaused || a.createdAt < hubPausedAt) _fail(P.PauseHolds, 5);
            if (clock < hubPausedAt + 48 hours && _voted(d, sets.activeHash()) < NEED_FAST) _fail(P.PauseHolds, 6);
            hubPaused = false;
        } else if (a.kind == T.SET_CAP || a.kind == T.SET_DAILY_LIMIT) {
            bytes32 g = keccak256(abi.encode(a.kind, id));
            (svmRaiseAt[g], svmRaiseTo[g], svmRaisePauses[g]) = (clock, a.value, pauses);
        } else if (a.kind >= T.SET_RELAYER_MIN_BALANCE && a.kind != T.REMOVE_RPC) {
            if (clock < a.passedAt + 48 hours) _fail(P.Timelocks, 1);
        }
    }

    function _need(BridgeMinter m, uint8 kind) internal view returns (uint256) {
        if (kind == T.PAUSE) return NEED_PAUSE;
        return kind == T.UNPAUSE && clock < bnbPausedAt[address(m)] + 48 hours ? NEED_FAST : NEED;
    }

    function _carryData(BridgeMinter m, uint256 nonce, uint8 kind, address target, uint256 value, T.ValidatorSet memory set, T.Sig[] memory s)
        internal
        view
        returns (bytes memory)
    {
        if (kind == T.PAUSE) return abi.encodeCall(m.pause, (nonce, set, s));
        if (kind == T.UNPAUSE) return abi.encodeCall(m.unpause, (nonce, set, s));
        if (kind == T.MIGRATE) return abi.encodeCall(m.migrate, (nonce, target, set, s));
        if (kind == T.ADD_RELAYER) return abi.encodeCall(m.addRelayer, (nonce, target, set, s));
        if (kind == T.REMOVE_RELAYER) return abi.encodeCall(m.removeRelayer, (nonce, target, set, s));
        if (kind == T.ADD_TOKEN) {
            uint32 id = uint32(uint160(target));
            return abi.encodeCall(m.addToken, (nonce, id, tokens.token(id).info, set, s));
        }
        return abi.encodeCall(m.queueSetting, (nonce, kind, target, value, set, s));
    }

    function _carry(BridgeMinter m, uint256 nonce, address relayer) internal returns (bool ok) {
        SvmBridgeHub.Action memory a = hub.action(nonce);
        bytes32 d = _digest(m, T.hashAction(nonce, a.kind, a.target, a.value));
        T.ValidatorSet memory set = _setOf(m.setHash());
        T.Sig[] memory s = _stored(set, d);
        uint32 id = uint32(uint160(a.target));
        BridgeMinter.Asset memory before = m.assetInfo(id);
        ok = _call(
            Op.Carry, relayer, address(m), 0, _carryData(m, nonce, a.kind, a.target, a.value, set, s)
        );
        if (!ok) return false;
        if (_weight(set, s, d) < _need(m, a.kind)) _fail(P.Threshold, 6);
        carriedOn[nonce] = address(m);
        if (a.kind == T.PAUSE) {
            ++done[uint8(Op.BnbPaused)];
            (bnbPaused[address(m)], bnbPausedAt[address(m)]) = (true, clock);
        } else if (a.kind == T.UNPAUSE) {
            ++done[uint8(Op.BnbUnpaused)];
            bnbPaused[address(m)] = false;
        } else if (a.kind == T.SET_CAP || a.kind == T.SET_DAILY_LIMIT) {
            BridgeMinter.Asset memory now_ = m.assetInfo(id);
            if (now_.cap > before.cap || now_.dailyLimit > before.dailyLimit) _fail(P.Timelocks, 2);
        } else if (a.kind == T.ADD_TOKEN) {
            if (bnbPaused[address(m)]) _fail(P.PauseHolds, 7);
            _track(id, m);
        } else if (a.kind == T.REMOVE_RELAYER) {
            ++done[uint8(Op.RelayerRemoved)];
        }
    }

    function _finish(BridgeMinter m, uint256 nonce, address relayer) internal returns (bool ok) {
        (uint8 kind, address target, uint64 queuedAt,, uint256 value) = m.queued(nonce);
        ok = _call(Op.Finish, relayer, address(m), 0, abi.encodeCall(m.applySetting, (nonce)));
        if (!ok) return false;
        if (kind != T.MIGRATE) {
            ++done[uint8(Op.RaiseApplied)];
            if (clock < uint256(queuedAt) + 48 hours) _fail(P.Timelocks, 3);
            if (bnbPaused[address(m)] || bnbPausedAt[address(m)] >= queuedAt) _fail(P.Timelocks, 4);
            BridgeMinter.Asset memory a = m.assetInfo(uint32(uint160(target)));
            if ((kind == T.SET_CAP ? a.cap : a.dailyLimit) != value) _fail(P.Timelocks, 5);
            return ok;
        }
        ++done[uint8(Op.Migrated)];
        if (clock < uint256(queuedAt) + 7 days) _fail(P.Timelocks, 6);
        BridgeMinter next = BridgeMinter(target);
        if (bnbPaused[address(m)] && !next.paused()) _fail(P.PauseSurvivesMigration, 1);
        if (next.setHash() != m.setHash() || next.setNonce() != m.setNonce()) _fail(P.SetsInStep, 9);
        minters.push(next);
    }

    function _confirmA(uint256 nonce, uint256 i) internal returns (bool ok) {
        BridgeMinter m = BridgeMinter(carriedOn[nonce]);
        address k = _member(i);
        if (address(m) == address(0) || k == address(0)) return false;
        SvmBridgeHub.Action memory a = hub.action(nonce);
        if (a.kind == T.MIGRATE && m.migratedTo() != a.target) return false; // oracles wait for the end
        (address relayer,,) = m.carried(nonce);
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(nonce, relayer);
        ok = _call(Op.ConfirmA, k, address(hub), 0, abi.encodeCall(hub.confirmActions, (f)));
        if (!ok || a.carried) return ok;
        bytes32 v = keccak256(abi.encode("a", nonce));
        _vote(v, k);
        if (!hub.action(nonce).carried) return ok;
        if (_voted(v, sets.activeHash()) < NEED) _fail(P.Threshold, 7);
        if (a.kind != T.ADD_TOKEN) return ok;
        ++done[uint8(Op.TokenListed)];
        uint32 id = uint32(uint160(a.target));
        SvmBridgeTokens.Row memory r = tokens.token(id);
        for (uint256 x; x < assets.length; ++x) {
            if (assets[x].id != id) continue;
            assets[x].svm = r.svmToken;
            if (r.remoteToken != assets[x].bnb) _fail(P.Accounting, 101);
        }
    }

    // -------------------------------------------------- steps: validator sets

    function _startSet(address caller) internal returns (bool ok) {
        bool wasPaused = hub.paused();
        ok = _call(Op.StartSet, caller, address(hub), 0, abi.encodeCall(hub.startSetUpdate, ()));
        if (ok && wasPaused) _fail(P.PauseHolds, 8);
    }

    function _signS(uint256 i) internal returns (bool any) {
        bytes32 h = sets.pendingHash();
        if (h == 0) return false;
        bytes32 d = hub.setDigest(h);
        for (uint256 j; j < vals[i].keys.length; ++j) {
            address k = vals[i].keys[j];
            if (!sets.canSign(k)) continue;
            T.Sig memory s = _sig(k, d);
            if (_call(Op.SignS, k, address(hub), 0, abi.encodeCall(hub.signSet, (h, s)))) any = true;
        }
    }

    function _carryS(BridgeMinter m, bytes32 h, address relayer) internal returns (bool ok) {
        T.ValidatorSet memory next = _setOf(h);
        T.ValidatorSet memory cur = _setOf(m.setHash());
        bytes32 d = _digest(m, T.hashSetStruct(next));
        T.Sig[] memory s = _stored(cur, d);
        bool wasPaused = m.paused();
        ok = _call(Op.CarryS, relayer, address(m), 0, abi.encodeCall(m.updateValidatorSet, (next, cur, s)));
        if (!ok) return false;
        if (wasPaused) _fail(P.PauseHolds, 9);
        if (_weight(cur, s, d) < NEED) _fail(P.Threshold, 8);
    }

    /// Oracles confirm the set the contract they follow (hub.minter) holds.
    function _confirmS(uint256 i) internal returns (bool ok) {
        BridgeMinter m = BridgeMinter(hub.minter());
        bytes32 h = m.setHash();
        bytes32 active = sets.activeHash();
        if (sets.nonceOf(h) != sets.nonceOf(active) + 1) return false;
        address k = _memberOf(i, active);
        if (k == address(0)) k = _memberOf(i, h);
        if (k == address(0)) return false;
        ok = _call(Op.ConfirmS, k, address(hub), 0, abi.encodeCall(hub.confirmSetUpdate, (h, m.setCarrier())));
        if (!ok) return false;
        bytes32 v = keccak256(abi.encode("s", h, m.setCarrier()));
        _vote(v, k);
        if (sets.activeHash() == active) return ok;
        ++done[uint8(Op.SetActive)];
        if (_voted(v, active) < NEED && _voted(v, h) < NEED) _fail(P.Threshold, 9);
    }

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
        ok = _call(
            Op.Rotate, k, address(sets), 0, abi.encodeCall(sets.registerBridgeKey, (v.op, s.v, s.r, s.s))
        );
        if (ok) v.keys.push(k);
    }

    // -------------------------------------------------- steps: relayers, tokens, migration

    /// Validator i joins, everyone approves, and it carries its own approval.
    function _join(uint256 i) internal returns (bool) {
        address k = _member(i);
        if (k == address(0)) return false;
        if (!_call(Op.Join, k, address(hub), 0, abi.encodeCall(hub.registerRelayer, (0, address(0))))) return false;
        uint256 n = _openNonce(vals[i].op);
        if (n == 0) return false;
        for (uint256 j; j < vals.length; ++j) {
            _signOpen(n, j);
        }
        if (!_carry(_live(), n, vals[i].op)) return false;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n, j);
        }
        return _live().isRelayer(vals[i].op);
    }

    function _openNonce(address op) internal view returns (uint256) {
        (address[] memory list, SvmBridgeHub.RelayerInfo[] memory infos) = hub.relayers();
        for (uint256 i; i < list.length; ++i) {
            if (list[i] == op) return infos[i].openNonce;
        }
        return 0;
    }

    function _describe(uint256 c) internal returns (bool ok) {
        address k;
        for (uint256 i; k == address(0); ++i) {
            k = _member(i);
        }
        uint256 unit = 10 ** coins[c].decimals();
        T.Token memory t = T.Token(
            c == 2 || c == 4 ? REMOTE : LOCAL,
            address(coins[c]),
            coins[c].decimals(),
            coins[c].name(),
            coins[c].symbol(),
            20_000 * unit,
            5_000 * unit,
            unit
        );
        ok = _call(Op.Describe, k, address(tokens), 0, abi.encodeCall(tokens.describe, (t)));
    }

    function _listCoin(uint256 c) internal returns (bool) {
        if (!_describe(c)) return false;
        uint32 id = uint32(tokens.count() - 1);
        uint256 n = hub.actionCount() + 1;
        uint256 h = uint256(T.tokenHash(tokens.token(id).info));
        for (uint256 j; j < vals.length; ++j) {
            _signA(n, T.ADD_TOKEN, address(uint160(id)), h, j);
        }
        if (!_carry(_live(), n, vals[0].op)) return false;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n, j);
        }
        return tokens.isListed(id);
    }

    function _replacement() internal returns (BridgeMinter m) {
        T.ValidatorSet memory none;
        m = new BridgeMinter(
            none, address(hub), address(custody), LOCAL, address(_live()), new T.Token[](0), _delays()
        );
        ++done[uint8(Op.Replace)];
    }

    // ------------------------------------------------------------- invariants

    /// Everything that must hold between any two transactions. Returns 1 + the property that doesn't.
    function check() public view returns (uint256, uint256) {
        for (uint256 i; i < assets.length; ++i) {
            Asset memory a = assets[i];
            uint256 transit = openOut[a.id] + unpaid[a.id];
            if (a.local) {
                uint256 locked = custody.locked(a.id);
                if (ERC20(a.bnb).totalSupply() + transit != locked) return (uint256(P.Accounting) + 1, a.id);
                if (a.svm != address(0) && ERC20(a.svm).balanceOf(address(custody)) != locked) {
                    return (uint256(P.Balances) + 1, a.id);
                }
            } else {
                uint256 locked = vault.locked(a.bnb);
                uint256 supply = a.svm == address(0) ? 0 : ERC20(a.svm).totalSupply();
                if (supply + transit != locked) return (uint256(P.Accounting) + 1, a.id);
                if (ERC20(a.bnb).balanceOf(address(vault)) != locked) return (uint256(P.Balances) + 1, a.id);
            }
        }
        uint256 fees = custody.fees();
        if (address(custody).balance != custody.locked(0) + fees) return (uint256(P.Balances) + 1, 100);
        uint256 owed = hub.rewardPool() + openFees;
        (address[] memory list, SvmBridgeHub.RelayerInfo[] memory infos) = hub.relayers();
        for (uint256 i; i < list.length; ++i) {
            owed += infos[i].owed;
        }
        if (owed != fees) return (uint256(P.Fees) + 1, 1);
        if (hub.paused() != hubPaused) return (uint256(P.PauseHolds) + 1, 20);
        BridgeMinter m = _live();
        if (m.paused() != bnbPaused[address(m)]) return (uint256(P.PauseHolds) + 1, 21);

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
        bytes32 theirs = m.setHash();
        if (theirs != active && (m.setNonce() != mine + 1 || sets.nonceOf(theirs) != mine + 1)) {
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
            (uint256 bit, uint256 why) = abi.decode(ret, (uint256, uint256));
            if (bit != 0) _fail(P(bit - 1), why);
        }
        checkedSet = sets.activeHash();
        for (uint256 i; i < assets.length; ++i) {
            uint32 id = assets[i].id;
            if (!tokens.isListed(id)) continue;
            svmCap[id] = _checkRaise(T.SET_CAP, id, svmCap[id], custody.capOf(id));
            svmDaily[id] = _checkRaise(T.SET_DAILY_LIMIT, id, svmDaily[id], custody.dailyLimitOf(id));
        }
    }

    function _checkRaise(uint8 kind, uint32 id, uint256 old, uint256 now_) private returns (uint256) {
        if (now_ > old) {
            bytes32 g = keccak256(abi.encode(kind, id));
            if (svmRaiseTo[g] != now_ || clock < svmRaiseAt[g] + 48 hours) _fail(P.Timelocks, 7);
            if (pauses != svmRaisePauses[g]) _fail(P.Timelocks, 8); // a pause cancels what waits
        }
        return now_;
    }

    function _is(P what) internal view returns (bool) {
        return broken >> uint8(what) & 1 == 1;
    }
}
