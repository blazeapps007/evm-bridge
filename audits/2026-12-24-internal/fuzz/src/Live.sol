// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "bridge/SvmBridgeCustody.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeVotes} from "bridge/SvmBridgeVotes.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {Steps} from "./Steps.sol";

/// Liveness: from whatever state the fuzzer reached, honest validators do a whole procedure, and it must work within a
/// bounded number of steps and MAX_WAIT of waiting. They are everybody, or a `crew` that holds just over 75%; the
/// others then do nothing more (what they did before still stands).
abstract contract Live is Steps {
    error LiveEnd(uint256 broken, uint256 step, uint256 waited);

    uint256 internal constant MAX_WAIT = 45 days;

    uint256 internal brokenBefore; // when a liveness run started
    uint256 internal crew = type(uint256).max; // bit i: validator i takes part
    bool internal fewOnly;
    uint256 internal crewPick;
    uint256[16] public longest; // longest wait of each procedure, with everybody and with few

    function _in(uint256 mask, uint256 i) internal pure returns (bool) {
        return mask >> i & 1 == 1;
    }

    function _live(uint8 what, uint256 pick, bool keep, bool few) internal {
        brokenBefore = broken;
        pick = uint128(pick); // room to count on from it
        (bool ok, bytes memory ret) =
            address(this).call(abi.encodeCall(this.liveRun, (P(uint8(P.LivePause) + what), pick, keep, few)));
        _tick();
        uint8 slot = few ? 8 + what : what;
        if (!ok) {
            if (bytes4(ret) != LiveEnd.selector || ret.length != 100) {
                _fail(P.Harness, 1000 + what);
                return;
            }
            uint256 bad;
            uint256 step;
            uint256 long;
            assembly ("memory-safe") {
                bad := mload(add(ret, 36))
                step := mload(add(ret, 68))
                long := mload(add(ret, 100))
            }
            if (long > longest[slot]) longest[slot] = long;
            for (uint8 i; i <= uint8(P.Harness); ++i) {
                if (bad >> i & 1 == 1) _fail(P(i), step);
            }
            if (bad != 0) return;
        } else if (waited > longest[slot]) {
            longest[slot] = waited;
        }
        ++done[uint8(Op.Live100) + slot];
    }

    function liveRun(P what, uint256 pick, bool keep, bool few) external {
        require(msg.sender == address(this));
        (waited, fewOnly, crewPick) = (0, few, pick);
        _pickCrew();
        _settle(what);
        if (what == P.LivePause) _doPause(what);
        else if (what == P.LiveUnpause) _doUnpause(what, true);
        else if (what == P.LiveSet) _doSet(pick);
        else if (what == P.LiveHubUpgrade) _doHubUpgrade();
        else if (what == P.LiveMinterUpgrade) _doMinterUpgrade();
        else if (what == P.LiveDeliver) _doDeliver(pick);
        else if (what == P.LivePay) _doPay(pick);
        else _doMessenger(pick);
        _check();
        if (waited > MAX_WAIT) _fail(what, 99);
        uint256 fresh = broken & ~brokenBefore;
        if (keep && fresh == 0) {
            crew = type(uint256).max;
            return;
        }
        uint8 first;
        while (fresh != 0 && fresh >> first & 1 == 0) {
            ++first;
        }
        revert LiveEnd(fresh, code[first], waited);
    }

    function _dead(P what, uint256 step) internal {
        _fail(what, step);
        revert LiveEnd(broken & ~brokenBefore, step, waited);
    }

    /// Everybody; or the smallest group, by dropping one after another while the rest has 75% in the set SteemVM uses
    /// and in the one BNB uses. Jailed ones go first, and at least one that's bonded stays.
    function _pickCrew() internal {
        crew = type(uint256).max;
        if (!fewOnly) return;
        for (uint256 round; round < 2; ++round) {
            for (uint256 j; j < vals.length; ++j) {
                uint256 i = (j + crewPick) % vals.length;
                if (!_in(crew, i) || (round == 0 && sets.bonded(vals[i].op))) continue;
                uint256 less = crew & ~(1 << i);
                if (_crewWeight(less, sets.activeHash()) < NEED || _crewWeight(less, minter.setHash()) < NEED) continue;
                if (!_someBonded(less)) continue;
                crew = less;
            }
        }
    }

    function _crewWeight(uint256 mask, bytes32 set) private view returns (uint256 w) {
        for (uint256 i; i < vals.length; ++i) {
            if (!_in(mask, i)) continue;
            address k = _memberOf(i, set);
            if (k != address(0)) w += sets.weightIn(set, k);
        }
    }

    function _someBonded(uint256 mask) private view returns (bool) {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i) && _member(i) != address(0) && sets.bonded(vals[i].op)) return true;
        }
        return false;
    }

    /// What honest oracles do by themselves: finish confirming a set update.
    function _settle(P what) internal {
        if (sets.activeHash() == minter.setHash()) return;
        _pass(2 * MAX_SKEW); // SteemVM's clock may be behind, and it checks the 28 days as well
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _confirmS(i);
        }
        if (sets.activeHash() != minter.setHash()) _dead(what, 2);
        _pickCrew();
    }

    function _crewConfirms(uint256 n) internal {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _confirmA(n, i);
        }
    }

    function _crewSigns(uint256 n) internal {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _signA(n, i);
        }
    }

    function _crewMember() internal view returns (address k) {
        for (uint256 i; k == address(0) && i < vals.length; ++i) {
            if (_in(crew, i)) k = _member(i);
        }
    }

    /// The crew votes for something: a new vote, or the open one if there is one. If nobody may propose more today,
    /// they wait. A pause proposed in the very second of an odd unpause vote doesn't count, so they may try twice.
    function _voteAll(P what, uint8 kind, address target, uint256 value) internal returns (uint256 n) {
        for (uint256 round; round < 2; ++round) {
            n = _proposal(what, kind, target, value);
            _crewSigns(n);
            if (votes.action(n).passedAt != 0) return n;
            _pass(6);
        }
        _dead(what, 12);
    }

    function _proposal(P what, uint8 kind, address target, uint256 value) private returns (uint256 n) {
        for (uint256 round; round < 5; ++round) {
            bool busy;
            for (uint256 i; i < vals.length; ++i) {
                if (!_in(crew, i)) continue;
                n = _open(kind, target, value, i);
                if (n != 0) return n;
                if (why == SvmBridgeVotes.AlreadyDone.selector) {
                    n = _findOpen(kind, target, value);
                    if (n != 0) return n;
                    _dead(what, 13);
                }
                if (why == SvmBridgeVotes.TooMany.selector) busy = true;
                else if (why != 0) _dead(what, 10);
            }
            if (!busy) _dead(what, 11);
            _pass(3 hours);
        }
        _dead(what, 14);
    }

    function _findOpen(uint8 kind, address target, uint256 value) private view returns (uint256) {
        for (uint256 n = votes.count(); n > 0; --n) {
            SvmBridgeVotes.Action memory a = votes.action(n);
            if (a.kind == kind && a.target == target && a.value == value) return votes.isOpen(n) ? n : 0;
        }
        return 0;
    }

    // -------------------------------------------------- messengers

    /// A messenger BNB lists whose operator takes part. If there is none, one of the crew joins first.
    function _someMessenger(P what) internal returns (address) {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i) && minter.isMessenger(vals[i].op)) return vals[i].op;
        }
        for (uint256 i; i < vals.length; ++i) {
            if (!_in(crew, i) || _member(i) == address(0) || !sets.bonded(vals[i].op)) continue;
            _joinNow(what, i);
            return vals[i].op;
        }
        _dead(what, 20);
    }

    /// Validator i becomes a messenger, whatever happened to its earlier requests: finish what is in progress, leave
    /// if SteemVM still lists it, ask again. It carries its own votes.
    function _joinNow(P what, uint256 i) internal {
        address op = vals[i].op;
        address k = _member(i);
        for (uint256 round; round < 40; ++round) {
            for (uint256 v; v < ballots.length; ++v) {
                uint256 x = ballots[v];
                if (carriedBy[x] == address(0)) continue;
                SvmBridgeVotes.Action memory a = votes.action(x);
                if (a.target == op && !a.carried && (a.kind == T.ADD_MESSENGER || a.kind == T.REMOVE_MESSENGER)) {
                    _crewConfirms(x);
                }
            }
            if (minter.isMessenger(op)) return;
            SvmBridgeHub.MessengerInfo memory info = _infoOf(op);
            bool open = info.openVote != 0 && votes.isOpen(info.openVote);
            bool moved;
            if (info.status == SvmBridgeHub.MessengerStatus.None
                || (info.status == SvmBridgeHub.MessengerStatus.Pending && !open)) {
                moved = _call(Op.Join, k, address(hub), 0, abi.encodeCall(hub.registerMessenger, ()));
            } else if (info.status == SvmBridgeHub.MessengerStatus.Listed || !open) {
                moved = _call(Op.Leave, k, address(hub), 0, abi.encodeCall(hub.leaveMessenger, ()));
            }
            uint256 n = _infoOf(op).openVote;
            if (n != 0 && votes.isOpen(n)) {
                _crewSigns(n);
                if (_carry(n, op)) {
                    _crewConfirms(n);
                    moved = true;
                }
            }
            if (!moved) _pass(1 days); // too many proposals today, or an old vote that BNB no longer takes
        }
        _dead(what, 21);
    }

    /// Whoever of the crew isn't a messenger yet can become one.
    function _doMessenger(uint256 pick) internal {
        for (uint256 j; j < vals.length; ++j) {
            uint256 i = (pick + j) % vals.length;
            if (!_in(crew, i) || minter.isMessenger(vals[i].op) || _member(i) == address(0)) continue;
            if (!sets.bonded(vals[i].op)) continue;
            _joinNow(P.LiveMessenger, i);
            return;
        }
        _someMessenger(P.LiveMessenger);
    }

    // -------------------------------------------------- pause and unpause

    function _doPause(P what) internal {
        uint256 n = _voteAll(what, T.PAUSE, address(0), 0);
        if (!hub.paused()) _dead(what, 30);
        // Any key in BNB's set may carry a pause.
        address k;
        for (uint256 i; k == address(0) && i < vals.length; ++i) {
            if (_in(crew, i)) k = _memberOf(i, minter.setHash());
        }
        if (!_carry(n, k) || !minter.paused()) _dead(what, 31);
    }

    function _doUnpause(P what, bool pauseFirst) internal {
        for (uint256 round; round < 3; ++round) {
            bool there = minter.paused();
            if (!hub.paused() && !there) {
                if (round > 0 || !pauseFirst) return;
                _doPause(what);
                there = true;
            }
            uint256 a = votes.pauseNonce();
            uint256 last = minter.lastPause() > a ? minter.lastPause() : a;
            if (!hub.paused() && (last == a || last <= votes.lifted())) {
                // Only BNB is paused, by a pause SteemVM has lifted: carry that vote, or pause once more.
                for (uint256 v = ballots.length; v > 0; --v) {
                    SvmBridgeVotes.Action memory x = votes.action(ballots[v - 1]);
                    if (x.kind != T.UNPAUSE || x.passedAt == 0 || x.value < last) continue;
                    _crewSigns(ballots[v - 1]);
                    if (_carryOrWait(ballots[v - 1], _someMessenger(what))) return;
                    break;
                }
                _doPause(what);
                continue;
            }
            uint256 u = _voteAll(what, T.UNPAUSE, address(0), last);
            if (hub.paused() && !_applyV(u, _crewMember())) {
                _pass(WAIT);
                if (!_applyV(u, _crewMember())) _dead(what, 40);
            }
            if (!there) return;
            if (_carryOrWait(u, _someMessenger(what))) {
                _crewConfirms(u);
                return;
            }
            // The open vote was too old for BNB. A new pause makes a new unpause possible.
            if (round < 2) _doPause(what);
        }
        _dead(what, 42);
    }

    function _carryOrWait(uint256 n, address by) private returns (bool) {
        if (_carry(n, by)) return true;
        _pass(WAIT + 2 * MAX_SKEW);
        return _carry(n, by);
    }

    // -------------------------------------------------- validator sets and upgrades

    /// Works while paused, so it doesn't unpause.
    function _doSet(uint256 pick) internal {
        P what = P.LiveSet;
        (, uint256 ready) = _waiting();
        if (fewOnly && pick % 2 == 0 && setWaits.level < 2) {
            _doSlowSet();
            return;
        }
        address m = _someMessenger(what);
        if (setWaits.level > 1) { // one that only two thirds signed makes room
            if (_bnow() < ready) _pass(ready - _bnow());
            if (!_applyS(m)) _dead(what, 50);
            _settle(what);
            m = _someMessenger(what);
        }
        uint256 from = sets.lastChange() + 2 * hub.setInterval();
        if (clock < from) _pass(from - clock);
        if (!sets.updateNeeded()) {
            address op = vals[pick % vals.length].op;
            uint256 t = STAKING.tokens(op);
            STAKING.set(op, t > 1_000 * ONE ? t / 3 : 5_000 * ONE, 3);
            if (!sets.updateNeeded()) return;
        }
        if (!_startSet(_crewMember())) _dead(what, 51);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _signS(i);
        }
        bytes32 h = sets.pendingHash();
        if (!_carryS(h, m)) _dead(what, 52);
        _pass(SET_WAIT);
        if (!_applyS(m)) _dead(what, 53);
        _settle(what);
        if (sets.activeHash() != h) _dead(what, 54);
    }

    /// The others are gone for good, stake and all. Two thirds are enough to take them out of the set.
    function _doSlowSet() private {
        P what = P.LiveSet;
        for (uint256 j; j < vals.length; ++j) {
            uint256 i = (j + crewPick) % vals.length;
            if (!_in(crew, i)) continue;
            uint256 less = crew & ~(1 << i);
            if (_crewWeight(less, sets.activeHash()) >= 6_667 && _someBonded(less) && _listed(less) != address(0)) crew = less;
        }
        address m = _listed(crew);
        if (m == address(0) || !_someBonded(crew)) return; // joining would need 75%
        for (uint256 i; i < vals.length; ++i) {
            if (!_in(crew, i)) STAKING.set(vals[i].op, STAKING.tokens(vals[i].op), 1);
        }
        uint256 from = sets.lastChange() + 2 * hub.setInterval();
        if (clock < from) _pass(from - clock);
        if (!sets.updateNeeded()) return;
        if (!_startSet(_crewMember())) _dead(what, 55);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _signS(i);
        }
        bytes32 h = sets.pendingHash();
        if (setWaits.level == 0 && !_carryS(h, m)) _dead(what, 56);
        h = setWaits.set; // an older one goes first
        (, uint256 ready) = _waiting();
        if (_bnow() < ready) _pass(ready - _bnow());
        if (!_applyS(m)) _dead(what, 57);
        _pass(2 * MAX_SKEW);
        // With the keys of the new set, like the oracles: too few are left of the old one.
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _confirmSBy(_memberOf(i, h), h, sets.activeHash());
        }
        // One from before may still count somebody who left since.
        if (sets.activeHash() != h && _crewWeight(crew, h) >= NEED) _dead(what, 58);
    }

    function _listed(uint256 mask) private view returns (address) {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i) && minter.isMessenger(vals[i].op)) return vals[i].op;
        }
        return address(0);
    }

    /// Also works while paused. What's proposed in the very second of a pause counts as older, so wait a little.
    function _doHubUpgrade() internal {
        P what = P.LiveHubUpgrade;
        _pass(5 minutes);
        address next = _newCode(0);
        uint256 n = _voteAll(what, T.UPGRADE_LOCAL, address(hub), uint160(next));
        _pass(WAIT);
        if (!_applyV(n, _crewMember())) _dead(what, 60);
        if (_codeOf(address(hub)) != next) _dead(what, 61);
    }

    function _doMinterUpgrade() internal {
        P what = P.LiveMinterUpgrade;
        address m = _someMessenger(what);
        _pass(5 minutes);
        // One for the vault has to go first.
        (uint256 ready,) = _waiting();
        if (ready != 0 && upWaits.target != address(minter)) {
            if (_bnow() < ready) _pass(ready - _bnow());
            if (!_applyUp(m)) _dead(what, 65);
        }
        address next = _newCode(7);
        uint256 n = _voteAll(what, T.UPGRADE_REMOTE, address(minter), uint160(next));
        if (!_carry(n, m)) _dead(what, 62);
        _pass(WAIT);
        if (!_applyUp(m)) _dead(what, 63);
        _crewConfirms(n);
        if (_codeOf(address(minter)) != next || !votes.action(n).carried) _dead(what, 64);
    }

    // -------------------------------------------------- transfers

    /// Raises a limit on BNB to at least `want`.
    function _raiseBnb(uint8 kind, uint32 id, uint256 want, address m) private {
        uint256 value = 2 * want + clock; // never the same twice
        uint256 n = _voteAll(P.LiveDeliver, kind, address(uint160(id)), value > NONE ? NONE : value);
        if (!_carry(n, m)) _dead(P.LiveDeliver, 70);
        if (seen[n].queuedAt == 0) return;
        _pass(WAIT);
        if (!_finish(n, m)) _dead(P.LiveDeliver, 71);
    }

    /// Delivers an open withdrawal, whichever limits are in its way. If there is none, a user makes one.
    function _doDeliver(uint256 pick) internal {
        P what = P.LiveDeliver;
        _doUnpause(what, false);
        _pass(5 minutes); // a raise proposed in the very second of a pause would count as older
        uint256 id;
        uint256 last = custody.lastId();
        for (uint256 i; i < last && id == 0; ++i) {
            if (deliveredBy[1 + (pick % last + i) % last] == address(0)) id = 1 + (pick % last + i) % last;
        }
        address m = _someMessenger(what);
        if (id == 0) {
            _makeOne();
            id = custody.lastId();
        }
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        BridgeMinter.Asset memory a = minter.assetInfo(w.asset);
        if (w.amount > a.dailyLimit) _raiseBnb(T.SET_DAILY_LIMIT, w.asset, w.amount, m);
        if (!a.home && ERC20(a.token).totalSupply() + w.amount > a.cap) {
            _raiseBnb(T.SET_CAP, w.asset, ERC20(a.token).totalSupply() + w.amount, m);
        }
        _pass(25 hours); // yesterday's transfers no longer count
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _signW(id, i);
        }
        if (!_deliverStored(id, m)) _dead(what, 72);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _confirmW(id, i);
        }
        if (!hub.withdrawal(id).delivered) _dead(what, 73);
    }

    /// A user sends STEEM. First the crew undoes whatever setting is in the way.
    function _makeOne() private {
        P what = P.LiveDeliver;
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _report(i, 4e17);
        }
        if (book.messengerFee() > 100 * ONE) _dead(what, 74);
        if (!tokens.isOpen(0)) _applyNow(what, T.SET_TOKEN_OPEN, 1);
        if (minUsd != 0) _applyNow(what, T.SET_MIN_USD, 0);
        if (svmRules[0].min > 1_000 * ONE) _applyNow(what, T.SET_MIN_AMOUNT, ONE);
        uint256 want = 1_000 * ONE;
        if (custody.dailyLimitOf(0) < want) _applyNow(what, T.SET_DAILY_LIMIT, want + clock);
        if (custody.capOf(0) < custody.locked(0) + want) _applyNow(what, T.SET_CAP, custody.locked(0) + want + clock);
        if (!_out(0, want, book.messengerFee(), bob)) _dead(what, 75);
    }

    /// A vote about STEEM, or about nothing in particular, that takes effect on SteemVM; if it's a raise, 48 hours later.
    function _applyNow(P what, uint8 kind, uint256 value) private {
        uint256 n = _voteAll(what, kind, address(0), value);
        _bnbFirst(what, n);
        if (!_applyV(n, _crewMember())) _dead(what, 76);
        if (kind == T.SET_DAILY_LIMIT || kind == T.SET_CAP) _pass(WAIT);
    }

    /// A higher limit counts on SteemVM only once BNB has it, unless the token is a wrapped one there.
    function _bnbFirst(P what, uint256 n) private {
        SvmBridgeVotes.Action memory a = votes.action(n);
        if (!_isRaise(a) || a.carried || custody.kindOf(uint32(uint160(a.target))) == SvmBridgeCustody.AssetKind.Wrapped) {
            return;
        }
        if (!_carry(n, _someMessenger(what))) _dead(what, 77);
        _crewConfirms(n);
    }

    function _deliverStored(uint256 id, address by) internal returns (bool) {
        if (id == 0) return false;
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        T.ValidatorSet memory set = _setOf(minter.setHash());
        return _deliver(id, by, set, _stored(set, _digest(_deliverHash(id, w))));
    }

    function _raiseSvm(uint8 kind, uint32 id, uint256 want) private {
        uint256 value = 2 * want + clock;
        uint256 n = _voteAll(P.LivePay, kind, address(uint160(id)), value > NONE ? NONE : value);
        _bnbFirst(P.LivePay, n);
        if (!_applyV(n, _crewMember())) _dead(P.LivePay, 80);
        _pass(WAIT);
    }

    function _doPay(uint256 pick) internal {
        P what = P.LivePay;
        uint256 last = minter.returnCount();
        uint256 n;
        for (uint256 i; i < last && n == 0; ++i) {
            if (!paid[1 + (pick % last + i) % last]) n = 1 + (pick % last + i) % last;
        }
        if (n == 0) return;
        _doUnpause(what, false);
        _pass(5 minutes);
        BridgeMinter.Return memory r = _returnOf(n);
        if (!tokens.isListed(r.asset)) {
            for (uint256 v; v < ballots.length; ++v) {
                uint256 x = ballots[v];
                SvmBridgeVotes.Action memory a = votes.action(x);
                if (a.kind == T.ADD_TOKEN && a.target == address(uint160(r.asset)) && carriedBy[x] != address(0)) {
                    _crewConfirms(x);
                }
            }
            if (!tokens.isListed(r.asset)) _dead(what, 81);
        }
        for (uint256 i; i < vals.length; ++i) {
            if (_in(crew, i)) _confirmR(n, i);
        }
        if (hub.returnState(address(minter), n).finalizedAt == 0) _dead(what, 82);
        if (r.amount > custody.dailyLimitOf(r.asset)) _raiseSvm(T.SET_DAILY_LIMIT, r.asset, r.amount);
        if (!_asset(r.asset).local) {
            uint256 want = ERC20(custody.tokenOf(r.asset)).totalSupply() + r.amount;
            if (want > custody.capOf(r.asset)) _raiseSvm(T.SET_CAP, r.asset, want);
        }
        _pass(25 hours);
        if (!_pay(n, _crewMember(), 0)) _dead(what, 83);
    }
}
