// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {World} from "./World.sol";

/// What the fuzzers call. `mask` picks the validators that take part in a step: bit i is validator i.
/// The liveness runs (`live`) come last: honest validators with 100% of the weight try a whole procedure from
/// whatever state the fuzzer reached, and it must work.
contract BridgeFuzz is World {
    error LiveEnd(uint256 broken, uint256 step);

    uint256 internal brokenBefore; // when a liveness run started

    modifier act() {
        _tick();
        _;
        _check();
    }

    function _b(uint256 x, uint256 lo, uint256 hi) internal pure returns (uint256) {
        return hi <= lo ? lo : lo + x % (hi - lo + 1);
    }

    function _in(uint8 mask, uint256 i) internal pure returns (bool) {
        return mask >> i & 1 == 1;
    }

    /// Mostly the live minter; sometimes one that was replaced, as a slow or bad relayer would use.
    function _minter(uint256 pick) internal view returns (BridgeMinter) {
        return pick % 4 == 0 ? minters[(pick / 4) % minters.length] : _live();
    }

    function _relayer(BridgeMinter m, uint256 pick) internal view returns (address) {
        address[] memory r = m.relayers();
        return r.length == 0 ? vals[pick % vals.length].op : r[pick % r.length];
    }

    // -------------------------------------------------------------- transfers

    function out(uint8 which, uint256 amount, uint256 fee) public act {
        _request(which, amount, fee);
    }

    function _request(uint8 which, uint256 amount, uint256 fee) internal returns (bool) {
        Asset memory a = assets[which % assets.length];
        uint256 max = custody.dailyLimitOf(a.id);
        amount = amount % 5 == 0 ? max : _b(amount, a.min, max);
        if (!a.local && a.svm != address(0)) {
            uint256 have = ERC20(a.svm).balanceOf(alice);
            if (amount > have) amount = have;
        }
        return _out(a.id, amount, fee % (5 * ONE), a.local ? bob : alice);
    }

    function back(uint8 which, uint256 amount, uint256 old) public act {
        _giveBack(_minter(old), which, amount);
    }

    function _giveBack(BridgeMinter m, uint8 which, uint256 amount) internal returns (bool) {
        Asset memory a = assets[which % assets.length];
        uint256 max = m.assetInfo(a.id).dailyLimit;
        if (a.local) {
            uint256 have = ERC20(a.bnb).balanceOf(bob);
            if (max > have) max = have;
        }
        return _back(m, a.id, amount % 5 == 0 ? max : _b(amount, a.min, max));
    }

    function signWithdrawal(uint256 pick, uint8 mask) public act {
        if (custody.lastId() == 0) return;
        uint256 id = _transfer(pick, false);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signW(id, i);
        }
    }

    function deliver(uint256 pick, uint256 by, uint256 old) public act {
        if (custody.lastId() == 0) return;
        _deliverStored(_minter(old), _transfer(pick, false), by);
    }

    function _deliverStored(BridgeMinter m, uint256 id, uint256 by) internal returns (bool) {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        T.ValidatorSet memory set = _setOf(m.setHash());
        return _deliver(
            m, id, _relayer(m, by), set, _stored(set, _digest(m, T.hashDeliver(id, w.asset, w.to, w.amount)))
        );
    }

    function confirmDelivery(uint256 pick, uint8 mask) public act {
        if (custody.lastId() == 0) return;
        uint256 id = _transfer(pick, true);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmW(id, i);
        }
    }

    /// A whole transfer to BNB in one step, so that runs get deep.
    function wholeTransfer(uint8 which, uint256 amount, uint256 fee, uint8 mask) public act {
        if (!_request(which, amount, fee)) return;
        uint256 id = custody.lastId();
        for (uint256 i; i < vals.length; ++i) {
            _signW(id, i);
        }
        if (!_deliverStored(_live(), id, fee)) return;
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmW(id, i);
        }
    }

    function confirmReturn(uint256 pick, uint256 old, uint8 mask) public act {
        BridgeMinter m = _minter(old);
        if (m.returnCount() == 0) return;
        uint256 n = _return(m, pick);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmR(m, n, i);
        }
    }

    function payOut(uint256 pick, uint256 old, uint8 by) public act {
        BridgeMinter m = _minter(old);
        if (m.returnCount() == 0) return;
        address k = _member(by % vals.length);
        _pay(m, _return(m, pick), by % 5 == 0 || k == address(0) ? alice : k);
    }

    /// A whole transfer from BNB in one step.
    function wholeReturn(uint8 which, uint256 amount, uint256 by, uint8 mask) public act {
        if (!_giveBack(_live(), which, amount)) return;
        BridgeMinter m = _live();
        uint256 n = m.returnCount();
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmR(m, n, i);
        }
        address k = _member(by % vals.length);
        if (k != address(0)) _pay(m, n, k);
    }

    function raiseFee(uint256 pick, uint256 fee) public act {
        if (custody.lastId() == 0) return;
        fee = 1 + fee % ONE;
        uint256 id = 1 + pick % custody.lastId();
        if (_call(Op.RaiseFee, mallory, address(hub), fee, abi.encodeCall(hub.raiseRelayFee, (id)))) openFees += fee;
    }

    function fund(uint256 amount) public act {
        _call(Op.Fund, alice, address(hub), 1 + amount % (10 * ONE), abi.encodeCall(hub.fundRewards, ()));
    }

    function claim(uint256 i) public act {
        i %= vals.length;
        bool wasPaused = hub.paused();
        if (_call(Op.Claim, vals[i].op, address(hub), 0, abi.encodeCall(hub.claimFees, (vals[i].op))) && wasPaused) {
            _fail(P.PauseHolds, 10);
        }
    }

    // ------------------------------------------------------------------ votes

    /// Starts a vote of any kind.
    function propose(uint8 kind, uint256 target, uint256 value, uint8 mask) public act {
        _propose(kind, target, value, mask);
    }

    function _propose(uint8 kind, uint256 target, uint256 value, uint8 mask) internal returns (uint256 nonce) {
        address t;
        kind = uint8(_b(kind, 1, 14));
        if (kind <= 2) {
            value = 0;
        } else if (kind <= 5 || kind == 10) {
            uint32 id = assets[target % assets.length].id;
            if (!tokens.isListed(id)) return 0;
            t = address(uint160(id));
            BridgeMinter.Asset memory a = _live().assetInfo(id);
            if (kind == 3) value = _b(value, a.cap / 2, a.cap * 2);
            else if (kind == 4) value = _b(value, a.dailyLimit / 2, a.dailyLimit * 2);
            else if (kind == 5) value = _b(value, 0, a.dailyLimit / 10);
            else value %= 2;
        } else if (kind == 8) {
            if (spares.length == 0) return 0;
            (t, value) = (address(spares[target % spares.length]), 0);
        } else if (kind == 9) {
            uint32 id = uint32(_b(target, 3, tokens.count() - 1));
            (t, value) = (address(uint160(id)), uint256(T.tokenHash(tokens.token(id).info)));
        } else if (kind == 6 || kind == 11) {
            (kind, value) = (T.SET_RELAY_REWARD, value % (10 * ONE));
        } else if (kind == 7 || kind == 12) {
            (kind, value) = (T.SET_RELAYER_MIN_BALANCE, value % ONE);
        } else {
            (kind, value) = (kind == 13 ? T.ADD_RPC : T.REMOVE_RPC, uint256(_rpc(value)));
        }
        if (_skipKnown()) {
            if (!_mayCreate(kind)) return 0;
            if (kind == T.PAUSE) mask = 255; // no half-voted pause that an unpause can overtake
        }
        nonce = hub.actionCount() + 1;
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signA(nonce, kind, t, value, i);
        }
        if (hub.actionCount() < nonce) return 0;
    }

    function _rpc(uint256 pick) private view returns (bytes32) {
        string[4] memory names = ["one", "two", "three", "four"];
        string memory n = names[pick % 4];
        return keccak256(abi.encode(n, string.concat("https://", n, ".example")));
    }

    function vote(uint256 pick, uint8 mask) public act {
        uint256 nonce = _recent(pick);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signOpen(nonce, i);
        }
    }

    /// One of the last 24 votes, more often a newer one.
    function _recent(uint256 pick) internal view returns (uint256) {
        return votes[_recentAt(pick)];
    }

    function _recentAt(uint256 pick) private view returns (uint256) {
        uint256 n = votes.length;
        uint256 span = n < 24 ? n : 24;
        if (pick % 3 == 0) span = span < 3 ? span : 3;
        return n - 1 - (pick / 3) % span;
    }

    /// Usually the nearest older action that is ready for a step, so that random runs waste fewer calls.
    /// 0: passed, not applied. 1: passed, not carried. 2: waiting on BNB. 3: carried, not confirmed.
    function _ready(uint256 pick, uint8 stage) internal view returns (uint256) {
        uint256 at = _recentAt(pick);
        uint256 n = votes[at];
        if (pick % 7 == 0) return n;
        BridgeMinter m = _live();
        for (uint256 i; i < 60 && i <= at; ++i) {
            uint256 x = votes[at - i];
            if (stage == 2) {
                (,,, uint64 readyAt,) = m.queued(x);
                if (readyAt != 0) return x;
                continue;
            }
            SvmBridgeHub.Action memory a = hub.action(x);
            if (stage == 3 ? carriedOn[x] != address(0) && !a.carried : a.passedAt != 0) {
                if (stage == 0 && !a.applied && a.kind != T.PAUSE) return x;
                if (stage == 1 && carriedOn[x] == address(0) && a.kind < T.SET_RELAYER_MIN_BALANCE) return x;
                if (stage == 3) return x;
            }
        }
        return n;
    }

    /// Usually a transfer whose delivery is (`delivered_`) or isn't on BNB yet.
    function _transfer(uint256 pick, bool delivered_) internal view returns (uint256 id) {
        uint256 last = custody.lastId();
        id = 1 + pick % last;
        if (pick % 3 == 0) return id;
        for (uint256 i; i < last && i < 60; ++i) {
            uint256 x = 1 + (id - 1 + i) % last;
            if ((deliveredBy[x] != address(0)) != delivered_) continue;
            if (!delivered_ || !hub.withdrawal(x).delivered) return x;
        }
    }

    function _return(BridgeMinter m, uint256 pick) internal view returns (uint256 n) {
        uint256 last = m.returnCount();
        n = 1 + pick % last;
        if (pick % 3 == 0) return n;
        for (uint256 i; i < last && i < 60; ++i) {
            uint256 x = 1 + (n - 1 + i) % last;
            if (!paid[address(m)][x]) return x;
        }
    }

    function applyVote(uint256 pick, uint8 by) public act {
        address k = _member(by % vals.length);
        if (k != address(0)) _applyV(_ready(pick, 0), k);
    }

    function carry(uint256 pick, uint256 by, uint256 old) public act {
        uint256 n = _ready(pick, 1);
        BridgeMinter m = _minter(old);
        SvmBridgeHub.Action memory a = hub.action(n);
        _carry(m, n, a.kind == T.ADD_RELAYER && by % 2 == 0 ? a.target : _relayer(m, by));
    }

    function applySetting(uint256 pick, uint256 by, uint256 old) public act {
        BridgeMinter m = _minter(old);
        _finish(m, _ready(pick, 2), _relayer(m, by));
    }

    function confirmAction(uint256 pick, uint8 mask) public act {
        uint256 n = _ready(pick, 3);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmA(n, i);
        }
    }

    /// A vote that passes, takes effect on SteemVM and is carried and confirmed, or stops where it must wait.
    function wholeVote(uint8 kind, uint256 target, uint256 value, uint256 by, uint8 stopAt) public act {
        uint256 n = _propose(kind, target, value, uint8(by >> 8) | uint8(by >> 16)); // most take part
        if (n == 0 || stopAt % 4 == 0) return;
        address k = _member(by % vals.length);
        if (k != address(0)) _applyV(n, k);
        if (stopAt % 4 == 1 || !_carry(_live(), n, _relayer(_live(), by)) || stopAt % 4 == 2) return;
        for (uint256 i; i < vals.length; ++i) {
            _confirmA(n, i);
        }
        if (stopAt % 8 != 7) return;
        (,,, uint64 readyAt,) = _live().queued(n);
        if (readyAt == 0) return;
        _pass(readyAt - clock); // and the wait of a raise or a migration
        _finish(_live(), n, _relayer(_live(), by));
    }

    function describeToken(uint8 which) public act {
        _describe(which % 6);
    }

    function deployReplacement() public act {
        if (spares.length < 6) spares.push(_replacement());
    }

    // --------------------------------------------------- validators, relayers

    /// Changes one validator's stake or status. At least three stay bonded.
    function stake(uint256 i, uint256 amount, uint8 what) public act {
        i %= vals.length;
        if (what % 4 == 0) {
            uint256 bonded;
            for (uint256 k; k < vals.length; ++k) {
                if (k != i && STAKING.status(vals[k].op) == 3) ++bonded;
            }
            if (bonded < 3) return;
            if (what % 8 == 0) STAKING.jail(vals[i].op);
            else STAKING.set(vals[i].op, STAKING.tokens(vals[i].op), 1);
            ++done[uint8(Op.Jail)];
        } else {
            STAKING.set(vals[i].op, _b(amount, 1, 5_000) * ONE, 3);
            ++done[uint8(Op.Stake)];
        }
    }

    function newValidator(uint256 amount, bool register) public act {
        if (vals.length == 8) return;
        _newVal(_b(amount, 1, 5_000) * ONE);
        ++done[uint8(Op.NewVal)];
        if (register) _rotate(vals.length - 1);
    }

    function rotateKey(uint256 i) public act {
        i %= vals.length;
        if (vals[i].keys.length < 5) _rotate(i);
    }

    function startSetUpdate(uint256 by) public act {
        address k = _member(by % vals.length);
        if (k != address(0)) _startSet(k);
    }

    function signSet(uint8 mask) public act {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signS(i);
        }
    }

    /// Relayers carry to the contract the hub names, which can already be the replaced one.
    function carrySet(uint256 by, uint256 old) public act {
        BridgeMinter m = old % 4 == 0 ? _minter(old) : BridgeMinter(hub.minter());
        if (_skipKnown() && m.migratedTo() != address(0)) return;
        bytes32 h = sets.pendingHash();
        if (h != 0) _carryS(m, h, _relayer(m, by));
    }

    function confirmSet(uint8 mask) public act {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmS(i);
        }
    }

    function wholeSetUpdate(uint256 i, uint256 amount, uint256 by, uint8 stopAt) public act {
        STAKING.set(vals[i % vals.length].op, _b(amount, 1, 5_000) * ONE, 3);
        address k = _member(by % vals.length);
        if (k == address(0) || !_startSet(k) || stopAt % 4 == 0) return;
        for (uint256 j; j < vals.length; ++j) {
            _signS(j);
        }
        BridgeMinter m = BridgeMinter(hub.minter());
        if (stopAt % 4 == 1 || (_skipKnown() && m.migratedTo() != address(0))) return;
        if (!_carryS(m, sets.pendingHash(), _relayer(m, by)) || stopAt % 4 == 2) return;
        for (uint256 j; j < vals.length; ++j) {
            _confirmS(j);
        }
    }

    function joinRelayer(uint256 i, bool whole) public act {
        i %= vals.length;
        if (whole) {
            _join(i);
            return;
        }
        address k = _member(i);
        if (k != address(0)) {
            _call(Op.Join, k, address(hub), 0, abi.encodeCall(hub.registerRelayer, (ONE, address(0))));
        }
    }

    function leaveRelayer(uint256 i, uint256 target, uint8 how) public act {
        address k = _member(i % vals.length);
        if (k == address(0)) return;
        uint256 n = hub.actionCount();
        if (how % 2 == 0) {
            address op = vals[target % vals.length].op;
            _call(Op.Drop, k, address(hub), 0, abi.encodeCall(hub.dropRelayer, (op)));
        } else {
            _call(Op.Leave, k, address(hub), 0, abi.encodeCall(hub.leaveRelayer, ()));
        }
        if (how % 4 > 1 || hub.actionCount() == n) return;
        for (uint256 j; j < vals.length; ++j) {
            _signOpen(n + 1, j);
        }
        if (!_carry(_live(), n + 1, _relayer(_live(), target))) return;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n + 1, j);
        }
    }

    function time(uint256 dt, uint8 how) public act {
        if (how % 8 == 0) _pass(_b(dt, 1 days, 8 days));
        else if (how % 8 < 3) _pass(48 hours);
        else _pass(_b(dt, 1 minutes, 30 hours));
    }

    // ------------------------------------------------------- bad participants

    /// Validators with less than 75% together report things that never happened.
    function lie(uint8 mask, uint8 what, uint256 pick) public act {
        bytes32 v;
        bytes memory data;
        uint256 n = 1_000_000 + pick % 3;
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        if (what % 3 == 0) {
            SvmBridgeHub.ReturnFact[] memory r = new SvmBridgeHub.ReturnFact[](1);
            r[0] = SvmBridgeHub.ReturnFact(address(_live()), n, uint32(pick % 3), mallory, mallory, 40 * ONE);
            data = abi.encodeCall(hub.confirmReturns, (r));
            v = keccak256(data);
        } else if (what % 3 == 1) {
            if (custody.lastId() == 0) return;
            n = 1 + pick % custody.lastId();
            if (deliveredBy[n] != address(0)) return;
            f[0] = SvmBridgeHub.CarriedFact(n, mallory);
            data = abi.encodeCall(hub.confirmDeliveries, (f));
            v = keccak256(abi.encode("lie w", n));
        } else {
            n = _recent(pick);
            if (carriedOn[n] != address(0) || hub.action(n).carried) return;
            f[0] = SvmBridgeHub.CarriedFact(n, mallory);
            data = abi.encodeCall(hub.confirmActions, (f));
            v = keccak256(abi.encode("lie a", n));
        }
        bytes32 active = sets.activeHash();
        for (uint256 i; i < vals.length; ++i) {
            address k = _member(i);
            if (!_in(mask, i) || k == address(0)) continue;
            if (_voted(v, active) + (isVoter[v][k] ? 0 : sets.weightIn(active, k)) >= NEED) continue;
            if (_call(Op.Lie, k, address(hub), 0, data)) _vote(v, k);
        }
        if (what % 3 == 0 && hub.returnState(address(_live()), n).finalizedAt != 0) _fail(P.Threshold, 20);
        if (what % 3 == 1 && hub.withdrawal(n).delivered) _fail(P.Threshold, 21);
        if (what % 3 == 2 && hub.action(n).carried) _fail(P.Threshold, 22);
    }

    /// A listed relayer sends BNB something signed by too few, with repeated, unsorted or changed signatures.
    function rogueRelayer(uint8 mask, uint8 what, uint256 pick, uint8 trick) public act {
        BridgeMinter m = _live();
        T.ValidatorSet memory set = _setOf(m.setHash());
        uint256 nonce = m.highestNonce() + 1 + pick % 300;
        uint8 kind = [T.PAUSE, T.SET_CAP, T.ADD_RELAYER, T.REMOVE_RELAYER, T.UNPAUSE][what % 5];
        address target = kind == T.ADD_RELAYER ? mallory : kind == T.REMOVE_RELAYER ? vals[0].op : address(0);
        uint256 value = kind == T.SET_CAP ? 1 : 0;
        bool mint = what % 6 == 5;
        bytes32 d = _digest(
            m, mint ? T.hashDeliver(1_000_000, 0, mallory, ONE) : T.hashAction(nonce, kind, target, value)
        );
        uint256 need = mint ? NEED : _need(m, kind);
        T.Sig[] memory s = new T.Sig[](set.signers.length * 2);
        uint256 n;
        uint256 weight;
        for (uint256 i; i < set.signers.length; ++i) {
            if (!_in(mask, i) || weight + set.weights[i] >= need || keyFor[set.signers[i]] == 0) continue;
            weight += set.weights[i];
            s[n] = _sig(set.signers[i], d);
            s[n++].index = uint16(i);
        }
        if (n == 0) return;
        uint256 real = n;
        if (trick % 5 == 1) { // everyone again, same index
            for (uint256 i; i < real; ++i) {
                s[n++] = s[i];
            }
        } else if (trick % 5 == 2) { // each one twice in a row
            for (uint256 i = real; i > 0; --i) {
                (s[2 * i - 1], s[2 * i - 2]) = (s[i - 1], s[i - 1]);
            }
            n = 2 * real;
        } else if (trick % 5 == 3) { // under somebody else's index
            for (uint256 i; i < set.signers.length && n < s.length; ++i) {
                s[n] = s[0];
                s[n++].index = uint16(i);
            }
        } else if (trick % 5 == 4) { // a made-up set where they weigh everything
            set.weights[s[0].index] = 10_000;
        }
        assembly ("memory-safe") {
            mstore(s, n)
        }
        bytes memory data = mint
            ? abi.encodeCall(m.deliver, (1_000_000, 0, mallory, ONE, set, s))
            : _carryData(m, nonce, kind, target, value, set, s);
        if (_call(Op.Rogue, _relayer(m, pick), address(m), 0, data)) _fail(P.Threshold, 30 + kind);
    }

    /// One validator, whatever its weight, opens votes nobody asked for.
    function spamVotes(uint256 i, uint256 count) public act {
        address k = _member(i % vals.length);
        if (k == address(0)) return;
        count = _b(count, 1, 90);
        BridgeMinter m = BridgeMinter(hub.minter());
        for (uint256 j; j < count; ++j) {
            uint256 n = hub.actionCount() + 1;
            if (_skipKnown() && n > m.highestNonce() + 100) break;
            bytes32 d = _digest(m, T.hashAction(n, T.SET_RELAY_REWARD, address(0), 1e30 + n));
            T.Sig memory s = _sig(k, d);
            vm.prank(k);
            hub.signAction(n, T.SET_RELAY_REWARD, address(0), 1e30 + n, s);
            _vote(d, k);
            ++done[uint8(Op.Spam)];
        }
        noted = hub.actionCount();
    }

    /// Someone who is neither validator nor relayer tries every restricted function, with valid data.
    function stranger(uint256 what, uint256 pick) public act {
        BridgeMinter m = _live();
        T.ValidatorSet memory set = _setOf(m.setHash());
        uint256 n = _recent(pick);
        uint256 id = custody.lastId() == 0 ? 1 : 1 + pick % custody.lastId();
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(id, mallory);
        SvmBridgeHub.ReturnFact[] memory r = new SvmBridgeHub.ReturnFact[](1);
        r[0] = SvmBridgeHub.ReturnFact(address(m), 1, 0, bob, mallory, ONE);
        address to = address(hub);
        bytes memory data;
        what %= 40;
        if (what < 16) {
            if (what == 0) data = abi.encodeCall(hub.payOut, (address(m), 1 + pick % (m.returnCount() + 1)));
            else if (what == 1) data = abi.encodeCall(hub.start, ());
            else if (what == 2) data = abi.encodeCall(hub.applyVote, (n));
            else if (what == 3) data = abi.encodeCall(hub.confirmReturns, (r));
            else if (what == 4) data = abi.encodeCall(hub.confirmDeliveries, (f));
            else if (what == 5) data = abi.encodeCall(hub.confirmActions, (f));
            else if (what == 6) data = abi.encodeCall(hub.confirmSetUpdate, (sets.activeHash(), mallory));
            else if (what == 7) data = abi.encodeCall(hub.startSetUpdate, ());
            else if (what == 8) data = abi.encodeCall(hub.registerRelayer, (0, mallory));
            else if (what == 9) data = abi.encodeCall(hub.leaveRelayer, ());
            else if (what == 10) data = abi.encodeCall(hub.dropRelayer, (vals[pick % vals.length].op));
            else if (what == 11) data = abi.encodeCall(hub.claimFees, (vals[pick % vals.length].op));
            else if (what == 12) data = abi.encodeCall(hub.retire, ());
            else if (what == 13) data = abi.encodeCall(hub.describeRpc, ("evil", "https://evil.example"));
            else if (what == 14) {
                keyFor[mallory] = 0;
                T.Sig memory s;
                data = abi.encodeCall(hub.signAction, (hub.actionCount() + 1, T.PAUSE, address(0), 0, s));
            } else data = abi.encodeCall(hub.confirmReturns, (r));
        } else if (what < 26) {
            to = address(custody);
            if (what == 16) data = abi.encodeCall(custody.release, (0, mallory, 1));
            else if (what == 17) data = abi.encodeCall(custody.payFee, (mallory, 1));
            else if (what == 18) data = abi.encodeCall(custody.setCap, (0, 1));
            else if (what == 19) data = abi.encodeCall(custody.setDailyLimit, (0, 1));
            else if (what == 20) data = abi.encodeCall(custody.cancelRaises, ());
            else if (what == 21) data = abi.encodeCall(custody.setController, (mallory));
            else if (what == 22) data = abi.encodeCall(custody.addAsset, (99, mallory, true, 1, 1));
            else if (what == 23) data = abi.encodeCall(custody.lock, (1, alice, ONE, 0));
            else if (what == 24) data = abi.encodeCall(custody.addFees, ());
            else (to, data) = (address(vault), abi.encodeCall(vault.lock, (address(coins[2]), alice, 1e6)));
        } else if (what < 32) {
            to = address(sets);
            if (what == 26) data = abi.encodeCall(sets.start, ());
            else if (what == 27) data = abi.encodeCall(sets.propose, ());
            else if (what == 28) data = abi.encodeCall(sets.activate, (sets.pendingHash()));
            else if (what == 29) (to, data) = (address(tokens), abi.encodeCall(tokens.setOpen, (0, false)));
            else if (what == 30) (to, data) = (address(tokens), abi.encodeCall(tokens.setMinAmount, (0, 0)));
            else (to, data) = (address(vault), abi.encodeCall(vault.release, (address(coins[2]), mallory, 1)));
        } else {
            to = address(m);
            SvmBridgeHub.Action memory a = hub.action(n);
            if (what == 32) data = abi.encodeCall(m.applySetting, (n));
            else if (what == 33) data = abi.encodeCall(m.adopt, ());
            else if (what == 34) (to, data) = (address(vault), abi.encodeCall(vault.setController, (address(m))));
            else if (what == 35) {
                (to, data) = (assets[0].bnb, abi.encodeWithSignature("mint(address,uint256)", mallory, ONE));
            } else if (what < 38 || sets.pendingHash() == 0) {
                T.Sig[] memory s = _stored(set, hub.actionDigest(n));
                data = _carryData(m, n, a.kind, a.target, a.value, set, s);
            } else {
                bytes32 h = sets.pendingHash();
                data = abi.encodeCall(m.updateValidatorSet, (_setOf(h), set, _stored(set, hub.setDigest(h))));
            }
        }
        vm.prank(mallory);
        (bool ok,) = to.call(data);
        if (ok) _fail(P.Strangers, what);
    }

    // --------------------------------------------------------------- liveness

    /// Tries a whole honest procedure from the current state. Normally undone afterwards, so the run goes on
    /// from where it was; with `keep` it stays, which also takes runs into states only honest work reaches.
    function live(uint8 what, uint256 pick, bool keep) public act {
        what = uint8(P.LivePause) + what % 7;
        brokenBefore = broken;
        if (_skipKnown() && _openUnpause() != 0) keep = false;
        (bool ok, bytes memory ret) =
            address(this).call(abi.encodeCall(this.liveRun, (P(what), pick, keep && what != uint8(P.LiveMigrate) || (keep && pick % 3 == 0))));
        _tick();
        if (!ok) {
            if (bytes4(ret) != LiveEnd.selector) {
                _fail(P.Harness, 1000 + what);
                return;
            }
            assembly ("memory-safe") {
                ret := add(ret, 4)
            }
            (uint256 bad, uint256 step) = abi.decode(_copy(ret), (uint256, uint256));
            for (uint8 i; i <= uint8(P.Harness); ++i) {
                if (bad >> i & 1 == 1) _fail(P(i), step);
            }
            if (bad != 0) return;
        }
        ++done[uint8(Op.LivePauseOk) + what - uint8(P.LivePause)];
    }

    /// `ret` was moved past a selector, so its length word is garbage: rebuild it.
    function _copy(bytes memory ret) private pure returns (bytes memory out_) {
        out_ = new bytes(64);
        assembly ("memory-safe") {
            mstore(add(out_, 32), mload(add(ret, 32)))
            mstore(add(out_, 64), mload(add(ret, 64)))
        }
    }

    function liveRun(P what, uint256 pick, bool keep) external {
        require(msg.sender == address(this));
        if (what == P.LivePause) _doPause();
        else if (what == P.LiveUnpause) _doUnpause(true);
        else if (what == P.LiveSet) _doSet(pick);
        else if (what == P.LiveDeliver) _doDeliver(pick);
        else if (what == P.LivePay) _doPay(pick);
        else if (what == P.LiveMigrate) _doMigrate();
        else _doRelayer();
        _check();
        uint256 fresh = broken & ~brokenBefore;
        if (keep && fresh == 0) return;
        uint8 first;
        while (fresh != 0 && fresh >> first & 1 == 0) {
            ++first;
        }
        revert LiveEnd(fresh, code[first]);
    }

    function _dead(P what, uint256 step) internal {
        _fail(what, step);
        revert LiveEnd(broken & ~brokenBefore, step);
    }

    /// What honest oracles do by themselves: finish confirming a migration and a set update.
    function _settle(P what) internal {
        for (uint256 r; r < minters.length && hub.minter() != address(_live()); ++r) {
            for (uint256 v = votes.length; v > 0; --v) {
                uint256 n = votes[v - 1];
                SvmBridgeHub.Action memory a = hub.action(n);
                if (a.kind == T.MIGRATE && !a.carried && BridgeMinter(hub.minter()).migratedTo() == a.target) {
                    _everyoneConfirmsA(n);
                    break;
                }
            }
        }
        if (hub.minter() != address(_live())) _dead(what, 1);
        if (sets.activeHash() != _live().setHash()) {
            for (uint256 i; i < vals.length; ++i) {
                _confirmS(i);
            }
            if (sets.activeHash() != _live().setHash()) _dead(what, 2);
        }
    }

    function _everyoneConfirmsA(uint256 n) internal {
        for (uint256 i; i < vals.length; ++i) {
            _confirmA(n, i);
        }
    }

    /// Everybody votes for one action: a new one, or the open one if the hub says there is one.
    function _vote100(P what, uint8 kind, address target, uint256 value) internal returns (uint256 nonce) {
        nonce = hub.actionCount() + 1;
        for (uint256 i; i < vals.length; ++i) {
            _signA(nonce, kind, target, value, i);
        }
        if (hub.actionCount() < nonce) {
            nonce = 0;
            for (uint256 v = votes.length; v > 0; --v) {
                nonce = votes[v - 1];
                SvmBridgeHub.Action memory a = hub.action(nonce);
                if (a.kind == kind && a.target == target && a.value == value && !a.applied && !a.carried) break;
                nonce = 0;
            }
            if (nonce == 0) _dead(what, 10);
            for (uint256 i; i < vals.length; ++i) {
                _signOpen(nonce, i);
            }
        }
        if (hub.action(nonce).passedAt == 0) _dead(what, 11);
    }

    /// A relayer BNB accepts. If the list is empty, a validator joins first.
    function _someRelayer(P what) internal returns (address) {
        address[] memory r = _live().relayers();
        if (r.length != 0) return r[0];
        for (uint256 round; round < 2; ++round) {
            for (uint256 i; i < vals.length; ++i) {
                if (_member(i) == address(0) || !sets.bonded(vals[i].op)) continue;
                if (_openNonce(vals[i].op) != 0) _everyoneConfirmsA(_openNonce(vals[i].op));
                if (_join(i)) return vals[i].op;
            }
            _pass(8 days); // requests that got no votes have expired by then
        }
        _dead(what, 20);
        return address(0);
    }

    function _doRelayer() internal {
        _settle(P.LiveRelayer);
        // Whoever isn't a relayer yet can become one.
        for (uint256 i; i < vals.length; ++i) {
            address op = vals[i].op;
            if (_live().isRelayer(op) || _member(i) == address(0) || !sets.bonded(op)) continue;
            uint256 n = _openNonce(op);
            if (n != 0 && carriedOn[n] != address(0)) _everyoneConfirmsA(n);
            if (n != 0 && _infoStatus(op) == SvmBridgeHub.RelayerStatus.Leaving) {
                // It is on its way out: finish that first.
                if (hub.action(n).passedAt == 0) _pass(0);
                continue;
            }
            if (!_join(i)) _dead(P.LiveRelayer, 21);
            return;
        }
        _someRelayer(P.LiveRelayer);
    }

    function _infoStatus(address op) internal view returns (SvmBridgeHub.RelayerStatus) {
        (address[] memory list, SvmBridgeHub.RelayerInfo[] memory infos) = hub.relayers();
        for (uint256 i; i < list.length; ++i) {
            if (list[i] == op) return infos[i].status;
        }
        return SvmBridgeHub.RelayerStatus.None;
    }

    function _doPause() internal {
        _settle(P.LivePause);
        uint256 n = _vote100(P.LivePause, T.PAUSE, address(0), 0);
        if (!hub.paused()) _dead(P.LivePause, 30);
        if (!_carry(_live(), n, _someRelayer(P.LivePause)) || !_live().paused()) _dead(P.LivePause, 31);
    }

    function _doUnpause(bool pauseFirst) internal {
        _settle(P.LiveUnpause);
        BridgeMinter m = _live();
        if (!hub.paused() && !m.paused()) {
            if (!pauseFirst) return;
            _doPause();
        }
        if (!hub.paused()) {
            // Only BNB is paused: the vote that unpaused SteemVM may still work there.
            uint256 n = _latest(T.UNPAUSE);
            if (n != 0 && hub.action(n).applied) {
                for (uint256 i; i < vals.length; ++i) {
                    _signOpen(n, i);
                }
                _carry(m, n, _someRelayer(P.LiveUnpause));
            }
            if (!m.paused()) return;
            _doPause();
        }
        uint256 u = _latest(T.UNPAUSE);
        if (u != 0 && carriedOn[u] != address(0)) _everyoneConfirmsA(u);
        u = _vote100(P.LiveUnpause, T.UNPAUSE, address(0), 0);
        if (!_applyV(u, _anyMember())) {
            _pass(48 hours);
            if (!_applyV(u, _anyMember())) _dead(P.LiveUnpause, 40);
        }
        if (!m.paused()) return;
        address r = _someRelayer(P.LiveUnpause);
        if (!_carry(m, u, r)) {
            _pass(48 hours);
            if (!_carry(m, u, r)) _dead(P.LiveUnpause, 41);
        }
        _everyoneConfirmsA(u);
        if (hub.paused() || m.paused()) _dead(P.LiveUnpause, 42);
        _pass(1 minutes); // BNB drops a raise queued in the very second of a pause
    }

    function _latest(uint8 kind) internal view returns (uint256 n) {
        for (uint256 v = votes.length; v > 0; --v) {
            if (hub.action(votes[v - 1]).kind == kind) return votes[v - 1];
        }
    }

    function _anyMember() internal view returns (address k) {
        for (uint256 i; k == address(0); ++i) {
            k = _member(i);
        }
    }

    function _doSet(uint256 pick) internal {
        _settle(P.LiveSet);
        _doUnpause(false);
        address r = _someRelayer(P.LiveSet);
        if (!sets.updateNeeded()) {
            address op = vals[pick % vals.length].op;
            uint256 t = STAKING.tokens(op);
            STAKING.set(op, t > 1_000 * ONE ? t / 3 : 5_000 * ONE, 3);
        }
        if (!sets.updateNeeded()) return;
        uint256 from = sets.lastChange() + 2 * hub.setInterval();
        if (clock < from) _pass(from - clock);
        if (!_startSet(_anyMember())) _dead(P.LiveSet, 50);
        for (uint256 i; i < vals.length; ++i) {
            _signS(i);
        }
        bytes32 h = sets.pendingHash();
        if (!_carryS(_live(), h, r)) _dead(P.LiveSet, 51);
        for (uint256 i; i < vals.length; ++i) {
            _confirmS(i);
        }
        if (sets.activeHash() != h || _live().setHash() != h) _dead(P.LiveSet, 52);
    }

    /// Raises a limit on BNB to at least `want`.
    function _raiseBnb(uint8 kind, uint32 id, uint256 want, address r) internal {
        uint256 n = _vote100(P.LiveDeliver, kind, address(uint160(id)), 2 * want + hub.actionCount());
        if (!_carry(_live(), n, r)) _dead(P.LiveDeliver, 60);
        _pass(48 hours);
        if (!_finish(_live(), n, r)) _dead(P.LiveDeliver, 61);
    }

    function _doDeliver(uint256 pick) internal {
        uint256 last = custody.lastId();
        uint256 id;
        for (uint256 i; i < last && id == 0; ++i) {
            if (deliveredBy[1 + (pick % last + i) % last] == address(0)) id = 1 + (pick % last + i) % last;
        }
        if (id == 0) return;
        _settle(P.LiveDeliver);
        _doUnpause(false);
        address r = _someRelayer(P.LiveDeliver);
        BridgeMinter m = _live();
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        BridgeMinter.Asset memory a = m.assetInfo(w.asset);
        if (w.amount > a.dailyLimit) _raiseBnb(T.SET_DAILY_LIMIT, w.asset, w.amount, r);
        if (!a.home && ERC20(a.token).totalSupply() + w.amount > a.cap) {
            _raiseBnb(T.SET_CAP, w.asset, ERC20(a.token).totalSupply() + w.amount, r);
        }
        _pass(25 hours); // yesterday's transfers no longer count
        for (uint256 i; i < vals.length; ++i) {
            _signW(id, i);
        }
        if (!_deliverStored(m, id, 0)) _dead(P.LiveDeliver, 62);
        for (uint256 i; i < vals.length; ++i) {
            _confirmW(id, i);
        }
        if (!hub.withdrawal(id).delivered) _dead(P.LiveDeliver, 63);
    }

    function _raiseSvm(uint8 kind, uint32 id, uint256 want) internal {
        uint256 n = _vote100(P.LivePay, kind, address(uint160(id)), 2 * want + hub.actionCount());
        if (!_applyV(n, _anyMember())) _dead(P.LivePay, 70);
        _pass(48 hours);
    }

    function _doPay(uint256 pick) internal {
        BridgeMinter m = minters[pick % minters.length];
        uint256 last = m.returnCount();
        uint256 n;
        for (uint256 i; i < last && n == 0; ++i) {
            if (!paid[address(m)][1 + (pick % last + i) % last]) n = 1 + (pick % last + i) % last;
        }
        if (n == 0) return;
        _settle(P.LivePay);
        _doUnpause(false);
        BridgeMinter.Return memory r = m.returnsFrom(n, 1)[0];
        if (!tokens.isListed(r.asset)) {
            for (uint256 v = votes.length; v > 0; --v) {
                uint256 x = votes[v - 1];
                SvmBridgeHub.Action memory a = hub.action(x);
                if (a.kind == T.ADD_TOKEN && a.target == address(uint160(r.asset)) && carriedOn[x] != address(0)) {
                    _everyoneConfirmsA(x);
                }
            }
            if (!tokens.isListed(r.asset)) _dead(P.LivePay, 71);
        }
        for (uint256 i; i < vals.length; ++i) {
            _confirmR(m, n, i);
        }
        if (hub.returnState(address(m), n).finalizedAt == 0) _dead(P.LivePay, 72);
        if (r.amount > custody.dailyLimitOf(r.asset)) _raiseSvm(T.SET_DAILY_LIMIT, r.asset, r.amount);
        if (!_asset(r.asset).local) {
            uint256 want = ERC20(custody.tokenOf(r.asset)).totalSupply() + r.amount;
            if (want > custody.capOf(r.asset)) _raiseSvm(T.SET_CAP, r.asset, want);
        }
        _pass(25 hours);
        if (!_pay(m, n, _anyMember())) _dead(P.LivePay, 73);
    }

    function _doMigrate() internal {
        _settle(P.LiveMigrate);
        address r = _someRelayer(P.LiveMigrate);
        BridgeMinter next = _replacement();
        uint256 n = _vote100(P.LiveMigrate, T.MIGRATE, address(next), 0);
        if (!_carry(_live(), n, r)) _dead(P.LiveMigrate, 80);
        _pass(7 days);
        if (!_finish(_live(), n, r)) _dead(P.LiveMigrate, 81);
        _everyoneConfirmsA(n);
        if (hub.minter() != address(next)) _dead(P.LiveMigrate, 82);
    }

    // ------------------------------------------------------- the known problems

    /// An unpause vote that isn't in effect yet, on SteemVM.
    function _openUnpause() internal view returns (uint256) {
        for (uint256 v = votes.length; v > 0; --v) {
            uint256 n = votes[v - 1];
            SvmBridgeHub.Action memory a = hub.action(n);
            if (a.kind == T.UNPAUSE && !a.applied && !a.carried) {
                if (a.passedAt != 0 || clock <= uint256(a.createdAt) + 7 days) return n;
            }
        }
        return 0;
    }

    function _mayCreate(uint8 kind) internal view returns (bool) {
        if (kind == T.PAUSE && _openUnpause() != 0) return false; // the second pause would lock everything
        return hub.actionCount() < BridgeMinter(hub.minter()).highestNonce() + 200;
    }

    // ------------------------------------------------------------- properties

    /// All of them in one, which makes a fuzzer several times faster where no failure is expected. The event `Broken`
    /// names the property.
    function all_properties_hold() public view returns (bool) {
        return broken == 0;
    }

    function echidna_wrapped_plus_transit_equals_locked() public view returns (bool) {
        return !_is(P.Accounting);
    }

    function echidna_balances_cover_locked_and_fees() public view returns (bool) {
        return !_is(P.Balances);
    }

    function echidna_fees_add_up() public view returns (bool) {
        return !_is(P.Fees);
    }

    function echidna_nothing_delivered_or_paid_twice() public view returns (bool) {
        return !_is(P.Once);
    }

    function echidna_caps_and_daily_limits_hold() public view returns (bool) {
        return !_is(P.Limits);
    }

    function echidna_daily_limit_holds_across_migration() public view returns (bool) {
        return !_is(P.DailyAcrossMigration);
    }

    function echidna_weights_sum_to_10000_sorted_unique() public view returns (bool) {
        return !_is(P.Weights);
    }

    function echidna_validator_sets_in_step() public view returns (bool) {
        return !_is(P.SetsInStep);
    }

    function echidna_strangers_change_nothing() public view returns (bool) {
        return !_is(P.Strangers);
    }

    function echidna_thresholds_hold() public view returns (bool) {
        return !_is(P.Threshold);
    }

    function echidna_pause_holds() public view returns (bool) {
        return !_is(P.PauseHolds);
    }

    function echidna_pause_survives_migration() public view returns (bool) {
        return !_is(P.PauseSurvivesMigration);
    }

    function echidna_raises_wait_48_hours() public view returns (bool) {
        return !_is(P.Timelocks);
    }

    function echidna_live_pause() public view returns (bool) {
        return !_is(P.LivePause);
    }

    function echidna_live_unpause() public view returns (bool) {
        return !_is(P.LiveUnpause);
    }

    function echidna_live_set_update() public view returns (bool) {
        return !_is(P.LiveSet);
    }

    function echidna_live_delivery() public view returns (bool) {
        return !_is(P.LiveDeliver);
    }

    function echidna_live_payout() public view returns (bool) {
        return !_is(P.LivePay);
    }

    function echidna_live_migration() public view returns (bool) {
        return !_is(P.LiveMigrate);
    }

    function echidna_live_relayer() public view returns (bool) {
        return !_is(P.LiveRelayer);
    }

    function echidna_harness_is_sound() public view returns (bool) {
        return !_is(P.Harness);
    }
}
