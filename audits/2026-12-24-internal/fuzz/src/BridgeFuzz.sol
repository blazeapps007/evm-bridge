// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeVotes} from "bridge/SvmBridgeVotes.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {Live} from "./Live.sol";

/// What the fuzzers call, with any numbers. `mask` picks the validators that take part in a step: bit i is
/// validator i. The liveness runs are in Live.sol; `live` starts one from whatever state the fuzzer reached.
contract BridgeFuzz is Live {
    modifier act() {
        _tick();
        _;
        _check();
    }

    function _b(uint256 x, uint256 lo, uint256 hi) internal pure returns (uint256) {
        return hi <= lo ? lo : lo + x % (hi - lo + 1);
    }

    /// `pick` out of the messengers BNB lists; a validator's operator if there are none.
    function _messenger(uint256 pick) internal view returns (address) {
        address[] memory r = minter.messengers();
        return r.length == 0 ? vals[pick % vals.length].op : r[pick % r.length];
    }

    // -------------------------------------------------------------- transfers

    function out(uint8 which, uint256 amount, uint256 fee) public act {
        _request(which, amount, fee);
    }

    function _request(uint8 which, uint256 amount, uint256 fee) internal returns (bool) {
        Asset memory a = assets[which % assets.length];
        if (!tokens.isListed(a.id)) return false;
        uint256 least = tokens.minimumOf(a.id);
        uint256 unit = 10 ** a.dec;
        uint256 max = custody.dailyLimitOf(a.id);
        if (max > 1_000_000 * unit) max = 1_000_000 * unit;
        if (!a.local) {
            uint256 have = ERC20(a.svm).balanceOf(alice);
            if (have < max) max = have;
        }
        if (amount % 5 == 0) amount = max;
        else if (amount % 7 == 0) amount = least;
        else if (amount % 11 == 0 && least > 0) amount = least - 1; // must be refused
        else amount = _b(amount, least, max);
        uint256 need = book.messengerFee();
        address to = a.local ? bob : alice;
        if (fee % 23 == 0) to = [address(0), address(minter), address(vault), a.bnb][fee / 23 % 4];
        fee = fee % 9 == 0 && need > 0 ? need - 1 : need + fee % ONE;
        return _out(a.id, amount, fee, to);
    }

    function back(uint8 which, uint256 amount, uint8 to) public act {
        _giveBack(which, amount, to);
    }

    function _giveBack(uint8 which, uint256 amount, uint8 to) internal returns (bool) {
        Asset memory a = assets[which % assets.length];
        uint256 max = bnbRules[a.id].daily;
        if (max > 1_000_000 * 10 ** a.dec) max = 1_000_000 * 10 ** a.dec;
        if (a.local) {
            uint256 have = ERC20(a.bnb).balanceOf(bob);
            if (max > have) max = have;
        }
        address who = alice;
        if (to % 16 < 7 && a.id == 0) who = actors[to % 4]; // STEEM for contracts that refuse, burn gas or call back
        else if (to % 16 == 15) who = [address(hub), address(custody), address(minter), address(0)][to / 16 % 4];
        return _back(a.id, amount % 5 == 0 ? max : _b(amount, bnbRules[a.id].min, max), who);
    }

    function signWithdrawal(uint256 pick, uint8 mask) public act {
        if (custody.lastId() == 0) return;
        uint256 id = _transfer(pick, false);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signW(id, i);
        }
    }

    function deliver(uint256 pick, uint256 by) public act {
        if (custody.lastId() == 0) return;
        _deliverStored(_transfer(pick, false), _messenger(by));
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
        if (!_deliverStored(id, _messenger(fee))) return;
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmW(id, i);
        }
    }

    function confirmReturn(uint256 pick, uint8 mask) public act {
        if (minter.returnCount() == 0) return;
        uint256 n = _returned(pick);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmR(n, i);
        }
    }

    /// Sometimes with too little gas, which must never make a good payout look refused.
    function payOut(uint256 pick, uint8 by, uint256 gasLimit) public act {
        if (minter.returnCount() == 0) return;
        uint256 n = _returned(pick);
        address k = _member(by % vals.length);
        _pay(n, by % 5 == 0 || k == address(0) ? _returnOf(n).to : k, gasLimit % 3 == 0 ? _b(gasLimit, 100_000, 500_000) : 0);
    }

    /// A whole transfer from BNB in one step.
    function wholeReturn(uint8 which, uint256 amount, uint8 to, uint8 by, uint8 mask) public act {
        if (!_giveBack(which, amount, to)) return;
        uint256 n = minter.returnCount();
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmR(n, i);
        }
        address k = _member(by % vals.length);
        if (k == address(0)) return;
        // Now and then with too little gas first, which must not count as a refusal.
        if (mask % 3 == 0 && _pay(n, k, _b(amount, 100_000, 400_000))) return;
        _pay(n, k, 0);
    }

    /// A recipient asks for the STEEM a payout couldn't deliver, for itself or somewhere else.
    function claim(uint8 who, uint8 to) public act {
        address from = who % 5 == 4 ? alice : actors[who % 5];
        for (uint256 i; i < 4 && who % 7 != 0 && parked[from] == 0; ++i) {
            from = actors[i]; // usually someone with something to claim
        }
        _fetch(from, to % 3 == 0 ? actors[to / 3 % 4] : to % 3 == 1 ? bob : from);
    }

    // ------------------------------------------------------------------ fees

    function raiseFee(uint256 pick, uint256 fee) public act {
        if (custody.lastId() == 0) return;
        fee = 1 + fee % ONE;
        uint256 id = 1 + pick % custody.lastId();
        if (!_call(Op.RaiseFee, mallory, address(hub), fee, abi.encodeCall(hub.raiseMessengerFee, (id)))) return;
        openFees[0] += fee;
        if (hubPaused) _fail(P.PauseHolds, 12);
    }

    /// Most report something reasonable; one may say anything.
    function report(uint8 mask, uint256 fee, uint256 wild) public act {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _report(i, 1 + (fee >> 8 * i) % (2 * ONE));
        }
        if (wild % 3 == 0) _report(wild % vals.length, _b(wild, 1, 1e30));
    }

    /// Pays out what a messenger, a validator or the treasury has earned.
    function takeFees(uint256 who, uint8 which, uint8 by) public act {
        uint256 n = vals.length + treasuries.length;
        uint32 id = assets[which % assets.length].id;
        address account;
        for (uint256 i; i <= n; ++i) { // usually someone who has earned something
            uint256 x = (who % 1e9 + i) % n;
            account = x < vals.length ? vals[x].op : treasuries[x - vals.length];
            if (who % 5 == 0 || _claimable(account, id) != 0) break;
        }
        address k = _member(by % vals.length);
        address caller = by % 4 == 0 ? account : by % 4 == 1 ? book.payeeOf(account) : by % 32 == 3 ? mallory : k;
        if (caller == address(0)) return;
        _takeFees(account, id, caller);
    }

    function setPayee(uint256 who, uint8 to) public act {
        address account = who % 4 == 0 ? treasuries[treasuries.length - 1] : vals[who % vals.length].op;
        address payee = to % 2 == 0 ? address(0) : [bob, actors[0], actors[2], actors[1]][to / 2 % 4];
        _call(Op.Payee, account, address(book), 0, abi.encodeCall(book.setPayee, (payee)));
    }

    function newTreasury() public act {
        if (treasuries.length == 3) return;
        address next = address(uint160(0x73EA5 + treasuries.length));
        address old = treasuries[treasuries.length - 1];
        if (_call(Op.Treasury, old, address(book), 0, abi.encodeCall(book.setTreasury, (next)))) treasuries.push(next);
    }

    /// Prices move, go stale, vanish, or come from the future.
    function setPrice(uint8 which, uint256 rate, uint256 at, uint8 how) public act {
        string memory name = which % 3 == 0 ? "STEEM/USD_External" : which % 3 == 1 ? "SBD/USD_External" : "SHERPA/USD";
        rate = how % 8 == 0 ? 0 : how % 8 == 1 ? _b(rate, 1, 1e24) : _b(rate, 1e16, 1e18);
        at = how / 8 % 8 == 0 ? clock + _b(at, 1, 1 days) : how / 8 % 8 == 1 ? clock - _b(at, 0, 3 days) : clock;
        _setPrice(name, rate, at);
        ++done[uint8(Op.Price)];
    }

    // ------------------------------------------------------------------ votes

    /// Starts a vote of any kind. The first of `mask` proposes it, all of them sign.
    function propose(uint8 kind, uint256 target, uint256 value, uint8 mask) public act {
        _propose(kind, target, value, mask);
    }

    function _limit(uint256 value, uint256 now_, uint256 unit) private pure returns (uint256) {
        if (value % 4 == 0) return NONE;
        value /= 4;
        if (now_ == NONE) return _b(value, 0, 200_000 * unit);
        if (value % 3 == 0) return _b(value, now_ / 2, now_);
        return _b(value, now_, now_ > NONE / 4 ? NONE : now_ * 4 + 1_000 * unit);
    }

    /// 0 pause, 1 unpause, 2 cap, 3 daily limit, 4 minimum, 5 open or close, 6 dollars, 7 feed, 8 rate, 9 bridge fee,
    /// 10 messenger's balance, 11 and 12 RPCs, 13 list a token, 14 and 15 upgrades.
    function _propose(uint8 kind, uint256 target, uint256 value, uint8 mask) internal returns (uint256 n) {
        address t;
        kind %= 24;
        if (kind > 15) kind = [2, 2, 3, 3, 14, 15, 15, 4][kind - 16]; // the interesting ones more often
        if (kind == 0) {
            (kind, value) = (T.PAUSE, 0);
        } else if (kind == 1) {
            uint256 a = votes.pauseNonce();
            uint256 b = minter.lastPause();
            // Usually the latest pause; sometimes an old one or one that never was.
            uint256 last = value % 9 == 0 ? a : a > b ? a : b;
            (kind, value) = (T.UNPAUSE, value % 13 == 1 ? clock * 2 ** 32 + value % 2 ** 32 : last);
        } else if (kind <= 5 || kind == 7 || kind == 8) {
            Asset memory a = assets[target % assets.length];
            if (!tokens.isListed(a.id)) return 0;
            t = address(uint160(a.id));
            Rules memory r = value % 2 == 0 ? bnbRules[a.id] : svmRules[a.id];
            uint256 unit = 10 ** a.dec;
            value /= 2;
            if (kind == 2) (kind, value) = (T.SET_CAP, _limit(value, r.cap, unit));
            else if (kind == 3) (kind, value) = (T.SET_DAILY_LIMIT, _limit(value, r.daily, unit));
            else if (kind == 4) (kind, value) = (T.SET_MIN_AMOUNT, _b(value, 0, 200 * unit));
            else if (kind == 5) (kind, value) = (T.SET_TOKEN_OPEN, value % 2);
            else if (kind == 8) (kind, value) = (T.SET_PRICE_RATE, value % 5 == 0 ? ONE : _b(value, 1e12, 1e21));
            else (kind, value) = (T.SET_PRICE_FEED, value % 5 == 0
                ? 0
                : uint256([bytes32("STEEM/USD_External"), "SBD/USD_External", "SHERPA/USD"][value % 3]));
        } else if (kind == 6) {
            (kind, value) = (T.SET_MIN_USD, value % 4 == 0 ? 0 : _b(value, 0, 100 * ONE));
        } else if (kind == 9) {
            (kind, value) = (T.SET_BRIDGE_FEE, value % 101);
        } else if (kind == 10) {
            (kind, value) = (T.SET_MESSENGER_MIN_BALANCE, value % ONE);
        } else if (kind == 11 || kind == 12) {
            (kind, value) = (kind == 11 ? T.ADD_RPC : T.REMOVE_RPC, uint256(_rpc(value)));
        } else if (kind == 13) {
            uint32 id = uint32(_b(target, 3, tokens.count() - 1));
            (kind, t, value) = (T.ADD_TOKEN, address(uint160(id)), uint256(T.tokenHash(tokens.token(id).info)));
        } else {
            uint256 part = kind == 14 ? target % 7 : 7 + target % 2;
            t = _part(part);
            kind = kind == 14 ? T.UPGRADE_LOCAL : T.UPGRADE_REMOTE;
            // The code in use (that cancels), code for another part, or a new copy or version.
            if (value % 7 == 0) value = uint160(_codeOf(t));
            else if (value % 11 == 0) value = uint160(_newCode((part + 1) % 9));
            else value = uint160(_newCode(part));
        }
        for (uint256 i; i < vals.length; ++i) {
            if (!_in(mask, i)) continue;
            if (n == 0) n = _open(kind, t, value, i);
            if (n == 0) return 0;
            _signA(n, i);
        }
    }

    function _rpc(uint256 pick) private pure returns (bytes32) {
        string memory n = ["one", "two", "three", "four"][pick % 4];
        return keccak256(abi.encode(n, string.concat("https://", n, ".example")));
    }

    function vote(uint256 pick, uint8 mask) public act {
        uint256 n = _recent(pick);
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signA(n, i);
        }
    }

    /// One of the last 24 votes, more often a newer one.
    function _recent(uint256 pick) internal view returns (uint256) {
        return ballots[_recentAt(pick)];
    }

    function _recentAt(uint256 pick) private view returns (uint256) {
        uint256 n = ballots.length;
        uint256 span = n < 24 ? n : 24;
        if (pick % 3 == 0) span = span < 3 ? span : 3;
        return n - 1 - (pick / 3) % span;
    }

    /// Usually the nearest older vote that is ready for a step, so that random runs waste fewer calls.
    /// 0: passed, not applied. 1: passed, not carried. 2: waiting on BNB. 3: carried, not confirmed.
    function _ready(uint256 pick, uint8 stage) internal view returns (uint256) {
        uint256 at = _recentAt(pick);
        uint256 n = ballots[at];
        if (pick % 7 == 0) return n;
        for (uint256 i; i < 40 && i <= at; ++i) {
            uint256 x = ballots[at - i];
            if (stage == 2) {
                if (seen[x].queuedAt != 0) return x;
                continue;
            }
            SvmBridgeVotes.Action memory a = votes.action(x);
            if (stage == 3 ? carriedBy[x] != address(0) && !a.carried : a.passedAt != 0) {
                if (stage == 0 && !a.applied && _onSvm(a.kind)) return x;
                if (stage == 1 && carriedBy[x] == address(0) && a.kind < T.SET_MESSENGER_MIN_BALANCE) return x;
                if (stage == 3) return x;
            }
        }
        return n;
    }

    function _onSvm(uint8 kind) private pure returns (bool) {
        return kind != T.PAUSE && (kind < T.ADD_MESSENGER || kind > T.ADD_TOKEN);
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

    function _returned(uint256 pick) internal view returns (uint256 n) {
        uint256 last = minter.returnCount();
        n = 1 + pick % last;
        if (pick % 3 == 0) return n;
        for (uint256 i; i < last && i < 60; ++i) {
            uint256 x = 1 + (n - 1 + i) % last;
            if (!paid[x]) return x;
        }
    }

    function applyVote(uint256 pick, uint8 by) public act {
        address k = by % 5 == 0 ? _messenger(by) : _member(by % vals.length);
        if (k != address(0)) _applyV(_ready(pick, 0), k);
    }

    function carry(uint256 pick, uint256 by) public act {
        uint256 n = _ready(pick, 1);
        SvmBridgeVotes.Action memory a = votes.action(n);
        bool own = a.kind == T.ADD_MESSENGER || a.kind == T.REMOVE_MESSENGER;
        _carry(n, own && by % 2 == 0 ? a.target : _messenger(by));
    }

    function applySetting(uint256 pick, uint256 by) public act {
        _finish(_ready(pick, 2), _messenger(by));
    }

    function applyUpgrade(uint256 by) public act {
        _applyUp(_messenger(by));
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
        if (n == 0 || stopAt % 4 == 0 || votes.action(n).passedAt == 0) return;
        uint8 k = votes.action(n).kind;
        address who = _member(by % vals.length);
        bool waits = stopAt % 8 > 4;
        if (who != address(0) && _onSvm(k) && !_applyV(n, who) && waits) {
            _wait(WAIT, stopAt, by);
            _applyV(n, who);
        }
        if (stopAt % 4 == 1 || k >= T.SET_MESSENGER_MIN_BALANCE) return;
        if (!_carry(n, _messenger(by)) || stopAt % 4 == 2) return;
        for (uint256 i; i < vals.length; ++i) {
            _confirmA(n, i);
        }
        if (!waits) return;
        if (seen[n].queuedAt != 0) { // and the wait of a raise or an upgrade
            _wait(WAIT, stopAt, by);
            _finish(n, _messenger(by));
        } else if (upWaits.number == n) {
            _wait(WAIT, stopAt, by);
            _applyUp(_messenger(by));
        }
    }

    /// An upgrade of any contract on either side that everybody votes for. It then waits, is paused, or is tried early.
    function wholeUpgrade(uint256 part, uint256 value, uint256 by, uint8 how) public act {
        bool there = part % 3 == 0;
        uint256 n = _propose(there ? 15 : 14, part / 3, value, 255);
        if (n == 0 || votes.action(n).passedAt == 0) return;
        address m = _messenger(by);
        if (there && !_carry(n, m)) return;
        address k = _member(by % vals.length);
        if (how % 8 == 0) return;
        if (how % 8 == 4) { // a vote for the code in use stops it
            uint256 c = _propose(there ? 15 : 14, part / 3, value / 7 * 7, 255);
            if (c == 0 || votes.action(c).passedAt == 0) return;
            if (there ? !_carry(c, m) : k == address(0) || !_applyV(c, k)) return;
            _pass(WAIT + 2 * MAX_SKEW);
        } else if (how % 4 == 1) _wait(WAIT, 8, by);
        else if (how % 4 == 2) _pass(_b(value >> 128, 1, WAIT + 2 * MAX_SKEW));
        else _pass(WAIT + 2 * MAX_SKEW);
        if (!there) {
            if (k != address(0)) _applyV(n, k);
        } else if (_applyUp(m)) {
            for (uint256 i; i < vals.length; ++i) {
                _confirmA(n, i);
            }
        }
    }

    /// Everybody votes for something that both sides carry out.
    function _everybody(uint8 kind, address target, uint256 value, uint256 by) private returns (uint256 n) {
        for (uint256 i; n == 0 && i < vals.length; ++i) {
            n = _open(kind, target, value, i);
        }
        if (n == 0) return 0;
        for (uint256 i; i < vals.length; ++i) {
            _signA(n, i);
        }
        address k = _member(by % vals.length);
        if (k != address(0)) _applyV(n, k);
        _carry(n, _messenger(by));
    }

    /// A cap or daily limit goes up on both sides, or is lifted, after one was set. A pause in between must stop it.
    function wholeRaise(uint8 which, uint256 value, uint256 by, uint8 how) public act {
        Asset memory a = assets[which % assets.length];
        if (!tokens.isListed(a.id)) return;
        uint8 kind = how % 2 == 0 ? T.SET_CAP : T.SET_DAILY_LIMIT;
        address t = address(uint160(a.id));
        uint256 unit = 10 ** a.dec;
        uint256 at = kind == T.SET_CAP ? custody.capOf(a.id) : custody.dailyLimitOf(a.id);
        if (at == NONE) {
            at = _b(value, 20_000 * unit, 200_000 * unit);
            _everybody(kind, t, at, by);
            _check();
        }
        uint256 n = _everybody(kind, t, value % 3 == 0 ? NONE : at + 1 + (value >> 128) % (200_000 * unit), by);
        if (n == 0 || how % 8 > 5) return;
        _wait(WAIT + 2 * MAX_SKEW, how % 8 < 3 ? 8 : 0, by);
        _finish(n, _messenger(by));
    }

    /// STEEM comes back to a recipient that takes money only with nearly all the gas a payout gets, and the caller
    /// gives too little: that must fail as a whole, and not count as a refusal. Or it goes to one that refuses, which
    /// may then claim it once. A stranger may try to pay first.
    function stingyPayout(uint256 amount, uint256 gasLimit, uint8 by) public act {
        bool refuser = by % 4 == 0;
        if (!_giveBack(0, amount, refuser ? 0 : 3)) return;
        uint256 n = minter.returnCount();
        for (uint256 i; i < vals.length; ++i) {
            _confirmR(n, i);
        }
        if (by % 4 == 1) _pay(n, mallory, 0);
        address k = _member(by % vals.length);
        if (k != address(0) && !_pay(n, k, _b(gasLimit, 100_000, 500_000))) _pay(n, k, 0);
        if (!refuser) return;
        _fetch(actors[0], bob);
        _fetch(actors[0], bob);
    }

    /// Everybody pauses, then all but one vote to unpause: at once that needs 90%, two days later 75%.
    function hastyUnpause(uint256 pick, uint256 by) public act {
        uint256 n;
        for (uint256 i; !hubPaused && n == 0 && i < vals.length; ++i) {
            n = _open(T.PAUSE, address(0), 0, i);
        }
        for (uint256 i; n != 0 && i < vals.length; ++i) {
            _signA(n, i);
        }
        if (n != 0) _carry(n, _messenger(by));
        uint256 a = votes.pauseNonce();
        uint256 b = minter.lastPause();
        (n, pick) = (0, pick % vals.length);
        for (uint256 i; n == 0 && i < vals.length; ++i) {
            if (i != pick) n = _open(T.UNPAUSE, address(0), a > b ? a : b, i);
        }
        for (uint256 i; n != 0 && i < vals.length; ++i) {
            if (i != pick) _signA(n, i);
        }
        address k = _member(by % vals.length);
        if (n == 0 || k == address(0) || votes.action(n).passedAt == 0) return;
        for (uint256 round; round < 2; ++round) {
            _applyV(n, k);
            _carry(n, _messenger(by));
            _pass(WAIT + 2 * MAX_SKEW);
        }
    }

    /// Waits, sometimes with a pause in between: what waits must then not happen, though its time has come.
    function _wait(uint256 dt, uint256 how, uint256 by) private {
        if (how / 8 % 3 != 1) {
            _pass(dt);
            return;
        }
        _pass(dt / 2);
        uint256 n;
        for (uint256 i; n == 0 && i < vals.length; ++i) {
            n = _open(T.PAUSE, address(0), 0, i);
        }
        for (uint256 i; n != 0 && i < vals.length; ++i) {
            _signA(n, i);
        }
        if (n != 0) _carry(n, _messenger(by));
        _pass(dt);
    }

    function describeToken(uint8 which) public act {
        if (tokens.count() < 12) _describe(which % 6, which >= 128);
    }

    // --------------------------------------------------- validators, messengers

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
        address k = by % 3 == 0 ? _messenger(by) : _member(by % vals.length);
        if (k != address(0)) _startSet(k);
    }

    function signSet(uint8 mask) public act {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _signS(i);
        }
    }

    function carrySet(uint256 by) public act {
        bytes32 h = sets.pendingHash();
        if (h != 0) _carryS(h, _messenger(by));
    }

    function applySet(uint256 by) public act {
        _applyS(_messenger(by));
    }

    function confirmSet(uint8 mask) public act {
        for (uint256 i; i < vals.length; ++i) {
            if (_in(mask, i)) _confirmS(i);
        }
    }

    function wholeSetUpdate(uint256 i, uint256 amount, uint256 by, uint8 stopAt) public act {
        STAKING.set(vals[i % vals.length].op, _b(amount, 1, 5_000) * ONE, 3);
        address k = _member(by % vals.length);
        if (k == address(0)) return;
        uint256 from = sets.lastChange() + 48 hours;
        if (stopAt % 2 == 1 && clock < from) _pass(from - clock);
        stopAt /= 2;
        if (!_startSet(k) || stopAt % 5 == 0) return;
        for (uint256 j; j < vals.length; ++j) {
            if (stopAt / 25 != j + 1) _signS(j); // sometimes one doesn't sign: then two thirds have to do
        }
        if (stopAt % 5 == 1 || !_carryS(sets.pendingHash(), _messenger(by)) || stopAt % 5 == 2) return;
        (, uint256 ready) = _waiting();
        _wait(ready > _bnow() ? ready - _bnow() : 0, stopAt / 5, by);
        if (!_applyS(_messenger(by)) || stopAt % 5 == 3) return;
        for (uint256 j; j < vals.length; ++j) {
            _confirmS(j);
        }
    }

    function joinMessenger(uint256 i, bool whole) public act {
        i %= vals.length;
        if (whole) {
            _join(i);
            return;
        }
        address k = _member(i);
        if (k != address(0)) _call(Op.Join, k, address(hub), 0, abi.encodeCall(hub.registerMessenger, ()));
    }

    function leaveMessenger(uint256 i, uint256 target, uint8 how) public act {
        address k = _member(i % vals.length);
        if (k == address(0)) return;
        uint256 n = votes.count();
        address op = how % 2 == 0 ? vals[target % vals.length].op : sets.operatorOf(k);
        for (uint256 j; how % 2 == 0 && j < vals.length; ++j) { // usually one that may be dropped
            if (minter.isMessenger(vals[j].op) && !sets.bonded(vals[j].op)) op = vals[j].op;
        }
        if (how % 2 == 0) _call(Op.Drop, k, address(hub), 0, abi.encodeCall(hub.dropMessenger, (op)));
        else _call(Op.Leave, k, address(hub), 0, abi.encodeCall(hub.leaveMessenger, ()));
        if (how % 4 > 1 || votes.count() == n) return;
        for (uint256 j; j < vals.length; ++j) {
            _signA(n + 1, j);
        }
        if (!_carry(n + 1, how % 8 == 0 ? op : _messenger(target))) return;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n + 1, j);
        }
    }

    function time(uint256 dt, uint8 how) public act {
        if (how % 8 == 0) _pass(_b(dt, 1 days, 8 days));
        else if (how % 8 < 3) _pass(WAIT);
        else if (how % 8 == 3) _pass(SET_WAIT);
        else _pass(_b(dt, 1 minutes, 30 hours));
        if (how % 5 == 0) _drift(dt >> 128);
    }

    /// BNB's clock moves a little against SteemVM's. It never goes back.
    function _drift(uint256 x) private {
        _pass(2 * MAX_SKEW);
        skew = int256(x % (2 * MAX_SKEW + 1)) - int256(MAX_SKEW);
    }

    /// A token starts or stops taking a fee on transfers. The bridge must then refuse to lock it.
    function tax(uint8 which, bool on) public act {
        coins[which % 6].setFee(on && which % 3 == 0);
    }

    // ------------------------------------------------------- bad participants

    /// Validators with less than 75% together report things that never happened.
    function lie(uint8 mask, uint8 what, uint256 pick) public act {
        bytes32 v;
        bytes memory data;
        uint256 n = 1_000_000 + pick % 3;
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        if (what % 4 == 0) {
            SvmBridgeHub.ReturnFact[] memory r = new SvmBridgeHub.ReturnFact[](1);
            r[0] = SvmBridgeHub.ReturnFact(address(minter), n, uint32(pick % 3), mallory, mallory, 40 * ONE);
            data = abi.encodeCall(hub.confirmReturns, (r));
            v = keccak256(data);
        } else if (what % 4 == 1) {
            if (custody.lastId() == 0) return;
            n = 1 + pick % custody.lastId();
            if (deliveredBy[n] != address(0)) return;
            f[0] = SvmBridgeHub.CarriedFact(n, mallory);
            data = abi.encodeCall(hub.confirmDeliveries, (f));
            v = keccak256(abi.encode("lie w", n));
        } else if (what % 4 == 2) {
            n = _recent(pick);
            if (carriedBy[n] != address(0) || votes.action(n).carried) return;
            f[0] = SvmBridgeHub.CarriedFact(n, mallory);
            data = abi.encodeCall(hub.confirmActions, (f));
            v = keccak256(abi.encode("lie a", n));
        } else {
            bytes32 h = sets.pendingHash();
            if (h == 0 || minter.setHash() == h) return;
            data = abi.encodeCall(hub.confirmSetUpdate, (h, mallory));
            v = keccak256(abi.encode("lie s", h));
        }
        bytes32 active = sets.activeHash();
        for (uint256 i; i < vals.length; ++i) {
            address k = _member(i);
            if (!_in(mask, i) || k == address(0)) continue;
            if (_voted(v, active) + (isVoter[v][k] ? 0 : sets.weightIn(active, k)) >= NEED) continue;
            // The new set can confirm itself, so its liars must stay under 75% too.
            if (what % 4 == 3 && _voted(v, sets.pendingHash()) + sets.weightIn(sets.pendingHash(), k) >= NEED) continue;
            if (_call(Op.Lie, k, address(hub), 0, data)) _vote(v, k);
        }
        if (what % 4 == 0 && hub.returnState(address(minter), n).finalizedAt != 0) _fail(P.Threshold, 20);
        if (what % 4 == 1 && hub.withdrawal(n).delivered) _fail(P.Threshold, 21);
        if (what % 4 == 2 && votes.action(n).carried) _fail(P.Threshold, 22);
        if (what % 4 == 3 && sets.activeHash() != active) _fail(P.Threshold, 23);
    }

    /// A listed messenger sends BNB something signed by too few, with repeated, unsorted or changed signatures; or
    /// signed by all, but too old, from the future, or lifting a pause that isn't the latest.
    function rogueMessenger(uint8 mask, uint8 what, uint256 pick, uint8 trick) public act {
        trick %= 8;
        T.ValidatorSet memory set = _setOf(minter.setHash());
        bytes memory data;
        if (trick < 5 && what / 6 % 3 == 0) {
            T.Sig[] memory s = _forge(set, mask, NEED, _digest(T.hashDeliver(1_000_000, 0, mallory, ONE)), trick);
            if (s.length == 0) return;
            data = abi.encodeCall(minter.deliver, (1_000_000, 0, mallory, ONE, set, s));
        } else {
            data = _rogueAction(set, mask, what, pick, trick);
            if (data.length == 0) return;
        }
        (bool ok,) = _raw(_messenger(pick), address(minter), 0, 0, data);
        if (ok) _fail(P.Threshold, 30 + trick);
        ++done[uint8(Op.Rogue)];
    }

    function _rogueAction(T.ValidatorSet memory set, uint8 mask, uint8 what, uint256 pick, uint8 trick)
        private
        returns (bytes memory)
    {
        uint256 nonce = trick == 5 ? _bnow() + 1 hours + 1 + pick % 1e6 : trick == 6 ? _bnow() - 14 days - 1 - pick % 1e6 : clock;
        nonce = nonce * 2 ** 32 + 4e9 + pick % 300;
        uint8 kind = [T.PAUSE, T.SET_CAP, T.ADD_MESSENGER, T.REMOVE_MESSENGER, T.UNPAUSE, T.UPGRADE_REMOTE][what % 6];
        if (trick == 7) kind = T.UNPAUSE;
        address target = kind == T.ADD_MESSENGER
            ? mallory
            : kind == T.REMOVE_MESSENGER ? vals[0].op : kind == T.UPGRADE_REMOTE ? address(minter) : address(0);
        uint256 value = kind == T.SET_CAP ? 1 : 0;
        if (kind == T.UNPAUSE) value = trick == 7 && minter.lastPause() > 0 ? minter.lastPause() - 1 : minter.lastPause();
        if (kind == T.UPGRADE_REMOTE) value = uint160(_newCode(7));
        T.Sig[] memory s =
            _forge(set, trick > 4 ? 255 : mask, trick > 4 ? 10_001 : _need(kind), _digest(T.hashAction(nonce, kind, target, value)), trick);
        if (s.length == 0) return "";
        return _carryData(nonce, kind, target, value, set, s);
    }

    /// Signatures of members of `mask` that weigh less than `need` together, then tampered with.
    function _forge(T.ValidatorSet memory set, uint8 mask, uint256 need, bytes32 d, uint8 trick)
        private
        returns (T.Sig[] memory s)
    {
        s = new T.Sig[](set.signers.length * 2);
        uint256 n;
        uint256 weight;
        for (uint256 i; i < set.signers.length; ++i) {
            if (!_in(mask, i) || weight + set.weights[i] >= need || keyFor[set.signers[i]] == 0) continue;
            weight += set.weights[i];
            s[n] = _sig(set.signers[i], d);
            s[n++].index = uint16(i);
        }
        uint256 real = n;
        if (n == 0) {
            // nobody
        } else if (trick == 1) { // everyone again, same index
            for (uint256 i; i < real; ++i) {
                s[n++] = s[i];
            }
        } else if (trick == 2) { // each one twice in a row
            for (uint256 i = real; i > 0; --i) {
                (s[2 * i - 1], s[2 * i - 2]) = (s[i - 1], s[i - 1]);
            }
            n = 2 * real;
        } else if (trick == 3) { // under somebody else's index
            for (uint256 i; i < set.signers.length && n < s.length; ++i) {
                s[n++] = T.Sig(uint16(i), s[0].v, s[0].r, s[0].s);
            }
        } else if (trick == 4) { // a made-up set where they weigh everything
            set.weights[s[0].index] = 10_000;
        }
        assembly ("memory-safe") {
            mstore(s, n)
        }
    }

    /// One validator, whatever its weight, opens as many votes as it can. Only ten at once are allowed.
    function spamVotes(uint256 i) public act {
        address k = _member(i % vals.length);
        if (k == address(0)) return;
        uint256 n;
        for (uint256 j; j < 12; ++j) {
            (bool ok,) = _raw(
                k,
                address(votes),
                0,
                0,
                abi.encodeCall(votes.propose, (T.SET_MESSENGER_MIN_BALANCE, address(0), 1e30 + votes.count()))
            );
            if (ok) ++n;
        }
        if (n > 10) _fail(P.Threshold, 40);
        if (n > 0) ++done[uint8(Op.Spam)];
        _note(false);
    }

    /// Someone who is neither validator nor messenger tries every restricted function, with valid data.
    function stranger(uint256 what, uint256 pick) public act {
        T.ValidatorSet memory set = _setOf(minter.setHash());
        uint256 n = _recent(pick);
        address to = address(hub);
        bytes memory data;
        what %= 80;
        if (what < 20) {
            uint256 id = custody.lastId() == 0 ? 1 : 1 + pick % custody.lastId();
            SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
            f[0] = SvmBridgeHub.CarriedFact(id, mallory);
            SvmBridgeHub.ReturnFact[] memory r = new SvmBridgeHub.ReturnFact[](1);
            r[0] = SvmBridgeHub.ReturnFact(address(minter), 1, 0, bob, mallory, ONE);
            T.Sig memory s;
            if (what == 0) data = abi.encodeCall(hub.payOut, (address(minter), 1 + pick % (minter.returnCount() + 1)));
            else if (what == 1) data = abi.encodeCall(hub.start, ());
            else if (what == 2) data = abi.encodeCall(hub.applyVote, (_ready(pick, 0)));
            else if (what == 3) data = abi.encodeCall(hub.confirmReturns, (r));
            else if (what == 4) data = abi.encodeCall(hub.confirmDeliveries, (f));
            else if (what == 5) data = abi.encodeCall(hub.confirmActions, (f));
            else if (what == 6) data = abi.encodeCall(hub.confirmSetUpdate, (minter.setHash(), minter.setCarrier()));
            else if (what == 7) data = abi.encodeCall(hub.startSetUpdate, ());
            else if (what == 8) data = abi.encodeCall(hub.registerMessenger, ());
            else if (what == 9) data = abi.encodeCall(hub.leaveMessenger, ());
            else if (what == 10) data = abi.encodeCall(hub.dropMessenger, (vals[pick % vals.length].op));
            else if (what == 11) data = abi.encodeCall(hub.claimFees, (vals[pick % vals.length].op, 0));
            else if (what == 12) data = abi.encodeCall(hub.retire, ());
            else if (what == 13) data = abi.encodeCall(hub.describeRpc, ("evil", "https://evil.example"));
            else if (what == 14) data = abi.encodeCall(hub.signAction, (n, s));
            else if (what == 15) data = abi.encodeCall(hub.signSet, (sets.pendingHash(), s));
            else if (what == 16) data = abi.encodeCall(hub.claimFees, (treasuries[treasuries.length - 1], uint32(pick % 3)));
            else if (what == 17) (to, data) = (address(custody), abi.encodeCall(custody.claim, (mallory)));
            else if (what == 18) data = abi.encodeCall(SvmBridgeHub.init, (_emptyConfig()));
            else (to, data) = (address(votes), abi.encodeCall(votes.propose, (T.PAUSE, address(0), 0)));
        } else if (what < 32) {
            to = address(custody);
            if (what == 20) data = abi.encodeCall(custody.release, (0, mallory, 1));
            else if (what == 21) data = abi.encodeCall(custody.payFee, (uint32(pick % 3), mallory, 1));
            else if (what == 22) data = abi.encodeCall(custody.setCap, (0, 1));
            else if (what == 23) data = abi.encodeCall(custody.setDailyLimit, (0, 1));
            else if (what == 24) data = abi.encodeCall(custody.cancelRaises, ());
            else if (what == 25) data = abi.encodeCall(custody.setController, (mallory));
            else if (what == 26) data = abi.encodeCall(custody.addAsset, (99, mallory, true, 1, 1));
            else if (what == 27) data = abi.encodeCall(custody.lock, (1, alice, ONE, 0, 0));
            else if (what == 28) data = abi.encodeCall(custody.addFees, ());
            else if (what == 29) (to, data) = (address(vault), abi.encodeCall(vault.lock, (address(coins[2]), alice, 1e6)));
            else if (what == 30) (to, data) = (address(vault), abi.encodeCall(vault.release, (address(coins[2]), mallory, 1)));
            else (to, data) = (address(vault), abi.encodeCall(vault.createWrapped, (77, "Evil", "EVIL", 18)));
        } else if (what < 52) {
            to = address(tokens);
            uint32 a = uint32(pick % 3);
            if (what == 32) data = abi.encodeCall(tokens.setOpen, (a, false));
            else if (what == 33) data = abi.encodeCall(tokens.setMinAmount, (a, 0));
            else if (what == 34) data = abi.encodeCall(tokens.setMinUsd, (0));
            else if (what == 35) data = abi.encodeCall(tokens.setPriceFeed, (a, 0));
            else if (what == 36) data = abi.encodeCall(tokens.setPriceRate, (a, 1));
            else if (what == 37) data = abi.encodeCall(tokens.list, (uint32(pick % tokens.count())));
            else if (what == 38) data = abi.encodeCall(tokens.describe, (tokens.token(1).info));
            else if (what == 39) (to, data) = (address(sets), abi.encodeCall(sets.start, ()));
            else if (what == 40) (to, data) = (address(sets), abi.encodeCall(sets.propose, (mallory, 0, false)));
            else if (what == 41) (to, data) = (address(sets), abi.encodeCall(sets.activate, (sets.pendingHash())));
            else if (what == 42) (to, data) = (address(rpcs), abi.encodeCall(rpcs.setActive, (_rpc(pick), pick % 8 < 4)));
            else if (what == 43) (to, data) = (address(rpcs), abi.encodeCall(rpcs.describe, ("evil", "https://evil.example")));
            else if (what == 44) (to, data) = (address(votes), abi.encodeCall(votes.pass, (n)));
            else if (what == 45) (to, data) = (address(votes), abi.encodeCall(votes.take, (n)));
            else if (what == 46) (to, data) = (address(votes), abi.encodeCall(votes.carry, (n)));
            else if (what == 47) (to, data) = (address(votes), abi.encodeCall(votes.proposeMessenger, (6, mallory, vals[0].op)));
            else if (what == 48) (to, data) = (address(book), abi.encodeCall(book.deliveredBy, (mallory, 0, ONE, ONE)));
            else if (what == 49) (to, data) = (address(book), abi.encodeCall(book.take, (vals[pick % vals.length].op, 0)));
            else if (what == 50) (to, data) = (address(book), abi.encodeCall(book.setBridgeFee, (0)));
            else if (what == 51) (to, data) = (address(book), abi.encodeCall(book.setTreasury, (mallory)));
        } else if (what < 62) {
            // Replacing code, on any proxy; and a report without being a validator.
            if (what == 61) {
                (to, data) = (address(book), abi.encodeCall(book.reportFee, (1)));
            } else {
                to = _part(what % 9);
                data = abi.encodeWithSignature("upgradeCode(address)", _newCode(what % 9));
            }
        } else {
            to = address(minter);
            SvmBridgeVotes.Action memory a = votes.action(n);
            if (what == 62) data = abi.encodeCall(minter.applySetting, (_nonce(_ready(pick, 2))));
            else if (what == 63) data = abi.encodeCall(minter.applySet, ());
            else if (what == 64) data = abi.encodeCall(minter.applyUpgrade, ());
            else if (what == 65) {
                (to, data) = (assets[0].bnb, abi.encodeWithSignature("mint(address,uint256)", mallory, ONE));
            } else if (what == 66) {
                (to, data) = (assets[1].bnb, abi.encodeWithSignature("setMinter(address)", mallory));
            } else if (what == 67) {
                (to, data) = (assets[0].bnb, abi.encodeWithSignature("burn(address,uint256)", bob, 1));
            } else if (what < 74 && custody.lastId() != 0) {
                uint256 id = _transfer(pick, false);
                if (id == 0) return;
                SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
                data = abi.encodeCall(
                    minter.deliver, (id, w.asset, w.to, w.amount, set, _stored(set, hub.withdrawalDigest(id)))
                );
            } else if (what < 77 || sets.pendingHash() == 0) {
                n = _ready(pick, 1);
                a = votes.action(n);
                data = _carryData(_nonce(n), a.kind, a.target, a.value, set, _stored(set, hub.actionDigest(n)));
            } else {
                bytes32 h = sets.pendingHash();
                data = abi.encodeCall(minter.updateValidatorSet, (_setOf(h), set, _stored(set, hub.setDigest(h))));
            }
        }
        (bool ok,) = _raw(mallory, to, 0, 0, data);
        if (ok) _fail(P.Strangers, what);
    }

    function _emptyConfig() private pure returns (SvmBridgeHub.Config memory c) {}

    /// Anyone may call the step of the last upgrade again. It must change nothing.
    function repeatUpgradeStep(uint8 part) public act {
        bytes32 before = fingerprint(0);
        _raw(mallory, _part(part % 9), 0, 0, abi.encodeWithSignature("onUpgrade()"));
        if (fingerprint(0) != before) _fail(P.Upgrades, 14);
    }

    // --------------------------------------------------------------- liveness

    /// Tries a whole honest procedure from the current state: with everybody, or (`few`) with as few validators as
    /// still hold 75%. Normally undone afterwards, so the run goes on from where it was; with `keep` it stays, which
    /// also takes runs into states only honest work reaches.
    function live(uint8 what, uint256 pick, bool keep, bool few) public act {
        what %= 8;
        // Not too often paused for good, or nothing else happens.
        _live(what, pick, keep && (what != 0 || pick % 4 == 0), few);
    }

    // ------------------------------------------------------------- properties

    /// All of them in one, which makes a fuzzer several times faster where no failure is expected. The event `Broken`
    /// names the property.
    /// Not a view, so that the trace of a failure names the broken properties.
    function all_properties_hold() public returns (bool) {
        for (uint8 i; i <= uint8(P.Harness); ++i) {
            if (_is(P(i))) emit Broken(P(i), code[i]);
        }
        return broken == 0;
    }

    function echidna_wrapped_plus_transit_equals_locked() public view returns (bool) {
        return !_is(P.Accounting);
    }

    function echidna_balances_cover_locked_fees_unclaimed() public view returns (bool) {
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

    function echidna_minimum_holds() public view returns (bool) {
        return !_is(P.Minimum);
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

    function echidna_waits_hold() public view returns (bool) {
        return !_is(P.Timelocks);
    }

    function echidna_upgrades_wait_and_change_nothing_else() public view returns (bool) {
        return !_is(P.Upgrades);
    }

    function echidna_settings_change_only_by_vote() public view returns (bool) {
        return !_is(P.Settings);
    }

    function echidna_payouts_arrive_or_wait() public view returns (bool) {
        return !_is(P.Payouts);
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

    function echidna_live_hub_upgrade() public view returns (bool) {
        return !_is(P.LiveHubUpgrade);
    }

    function echidna_live_minter_upgrade() public view returns (bool) {
        return !_is(P.LiveMinterUpgrade);
    }

    function echidna_live_delivery() public view returns (bool) {
        return !_is(P.LiveDeliver);
    }

    function echidna_live_payout() public view returns (bool) {
        return !_is(P.LivePay);
    }

    function echidna_live_messenger() public view returns (bool) {
        return !_is(P.LiveMessenger);
    }

    function echidna_harness_is_sound() public view returns (bool) {
        return !_is(P.Harness);
    }
}
