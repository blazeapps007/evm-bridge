// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {BridgeTypes as T} from "bridge/lib/BridgeTypes.sol";
import {SvmBridgeCustody} from "bridge/SvmBridgeCustody.sol";
import {SvmBridgeHub} from "bridge/SvmBridgeHub.sol";
import {SvmBridgeSets} from "bridge/SvmBridgeSets.sol";
import {SvmBridgeTokens} from "bridge/SvmBridgeTokens.sol";
import {SvmBridgeVotes} from "bridge/SvmBridgeVotes.sol";
import {BridgeMinter} from "bridge/BridgeMinter.sol";
import {World} from "./World.sol";
import {MockToken, Reenterer} from "./Mocks.sol";

/// One function per real-world step. Every step that succeeds is checked against the rules, and moves the model on.
contract Steps is World {
    // -------------------------------------------------- transfers

    function _isBnbPart(address to) private view returns (bool) {
        if (to == address(0) || to == address(minter) || to == address(vault)) return true;
        for (uint256 i; i < assets.length; ++i) {
            if (to == assets[i].bnb) return true;
        }
        return false;
    }

    function _out(uint32 id, uint256 amount, uint256 fee, address to) internal returns (bool) {
        uint256 least = book.messengerFee();
        bool ok = _call(
            Op.Out, alice, address(hub), id == 0 ? amount + fee : fee, abi.encodeCall(hub.bridgeOut, (id, to, amount, fee))
        );
        if (!ok) {
            if (why == SvmBridgeTokens.TooSmall.selector) ++done[uint8(Op.MinimumBites)];
            return false;
        }
        if (hubPaused) _fail(P.PauseHolds, 1);
        if (fee < least) _fail(P.Fees, 10);
        if (amount < svmRules[id].min) _fail(P.Minimum, 1);
        if (_tooSmall(id, amount)) _fail(P.Minimum, 2);
        if (_isBnbPart(to)) _fail(P.Accounting, 102);
        Asset memory a = _asset(id);
        if (a.local && !svmRules[id].open) _fail(P.Settings, 10);
        if (amount > custody.dailyLimitOf(id)) _fail(P.Limits, 7);
        uint256 cut = amount * feeBps / 10_000;
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(custody.lastId());
        if (w.amount != amount - cut || w.bridgeFee != cut || w.fee != fee) _fail(P.Fees, 11);
        if (w.asset != id || w.to != to || w.delivered) _fail(P.Accounting, 100);
        openOut[id] += w.amount;
        openFees[id] += cut;
        openFees[0] += fee;
        netSvm[id][clock / 3600] -= int256(w.amount);
        if (a.local && custody.locked(id) > custody.capOf(id)) _fail(P.Limits, 1);
        return true;
    }

    function _back(uint32 id, uint256 amount, address to) internal returns (bool ok) {
        Asset memory a = _asset(id);
        ok = a.local
            ? _call(Op.Back, bob, address(minter), 0, abi.encodeCall(minter.returnTokens, (id, amount, to)))
            : _call(Op.Back, alice, address(minter), 0, abi.encodeCall(minter.depositTokens, (id, amount, to)));
        if (!ok) return false;
        if (bnbPaused) _fail(P.PauseHolds, 2);
        if (amount == 0 || amount < bnbRules[id].min) _fail(P.Minimum, 3);
        if (amount > bnbRules[id].daily) _fail(P.Limits, 8);
        if (!a.local && !bnbRules[id].open) _fail(P.Settings, 11);
        if (to == address(0) || to == address(hub) || to == address(custody) || to == address(minter)) {
            _fail(P.Accounting, 103);
        }
        unpaid[id] += amount;
        netBnb[id][_bnow() / 3600] -= int256(amount);
        if (!a.local && vault.locked(a.bnb) > bnbRules[id].cap) _fail(P.Limits, 2);
    }

    function _signW(uint256 id, uint256 i) internal returns (bool any) {
        uint256[] memory ids = new uint256[](1);
        ids[0] = id;
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        bytes32 d = _digest(_deliverHash(id, w));
        T.Sig[] memory s = new T.Sig[](1);
        for (uint256 j; j < vals[i].keys.length; ++j) {
            address k = vals[i].keys[j];
            if (!sets.canSign(k)) continue;
            s[0] = _sig(k, d);
            if (_call(Op.SignW, k, address(hub), 0, abi.encodeCall(hub.signWithdrawals, (ids, s)))) any = true;
        }
    }

    function _deliverHash(uint256 id, SvmBridgeHub.Withdrawal memory w) internal pure returns (bytes32) {
        return keccak256(
            abi.encode(keccak256("Deliver(uint256 id,uint32 asset,address to,uint256 amount)"), id, w.asset, w.to, w.amount)
        );
    }

    function _deliver(uint256 id, address by, T.ValidatorSet memory set, T.Sig[] memory s) internal returns (bool) {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        uint256 had = ERC20(_asset(w.asset).bnb).balanceOf(w.to);
        if (!_call(Op.Deliver, by, address(minter), 0, _deliverData(id, w, set, s))) return false;
        if (!minter.isMessenger(by)) _fail(P.Strangers, 100);
        if (_weight(set, s, _digest(_deliverHash(id, w))) < NEED || T.setHash(set) != minter.setHash()) {
            _fail(P.Threshold, 1);
        }
        _delivered(id, by, w, had);
        return true;
    }

    function _deliverData(uint256 id, SvmBridgeHub.Withdrawal memory w, T.ValidatorSet memory set, T.Sig[] memory s)
        private
        view
        returns (bytes memory)
    {
        return abi.encodeCall(minter.deliver, (id, w.asset, w.to, w.amount, set, s));
    }

    function _delivered(uint256 id, address by, SvmBridgeHub.Withdrawal memory w, uint256 had) private {
        if (bnbPaused) _fail(P.PauseHolds, 3);
        if (deliveredBy[id] != address(0)) _fail(P.Once, 1);
        else openOut[w.asset] -= w.amount;
        deliveredBy[id] = by;
        ERC20 token = ERC20(_asset(w.asset).bnb);
        if (token.balanceOf(w.to) - had != w.amount && !_taxed(address(token))) _fail(P.Payouts, 10);
        netBnb[w.asset][_bnow() / 3600] += int256(w.amount);
        if (_sum(netBnb[w.asset], _bnow()) > int256(bnbRules[w.asset].daily)) _fail(P.Limits, 3);
        if (_asset(w.asset).local && token.totalSupply() > bnbRules[w.asset].cap) _fail(P.Limits, 4);
    }

    function _taxed(address token) internal view returns (bool) {
        for (uint256 i; i < 6; ++i) {
            if (address(coins[i]) == token) return coins[i].takesFee();
        }
        return false;
    }

    function _confirmW(uint256 id, uint256 i) internal returns (bool ok) {
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(id, deliveredBy[id]);
        address k = _member(i);
        if (k == address(0) || f[0].messenger == address(0)) return false;
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        uint256[4] memory b = _books(w.asset, f[0].messenger);
        ok = _call(Op.ConfirmW, k, address(hub), 0, abi.encodeCall(hub.confirmDeliveries, (f)));
        if (!ok || w.delivered) return ok;
        bytes32 v = keccak256(abi.encode("w", id));
        _vote(v, k);
        if (!hub.withdrawal(id).delivered) return ok;
        if (_voted(v, sets.activeHash()) < NEED) _fail(P.Threshold, 2);
        openFees[w.asset] -= w.bridgeFee;
        openFees[0] -= w.fee;
        // 25% treasury, 25% validators, the rest and all of the messenger fee to the messenger.
        uint256[4] memory c = _books(w.asset, f[0].messenger);
        uint256 q = w.bridgeFee / 4;
        uint256 rest = w.bridgeFee - 2 * q + (w.asset == 0 ? w.fee : 0);
        if (c[0] - b[0] != q || c[1] - b[1] != q || c[2] - b[2] != rest) _fail(P.Fees, 12);
        if (w.asset != 0 && c[3] - b[3] != w.fee) _fail(P.Fees, 13);
    }

    function _books(uint32 id, address messenger) private view returns (uint256[4] memory) {
        return [
            book.owed(treasuries[treasuries.length - 1], id),
            book.validatorPool(id),
            book.owed(messenger, id),
            book.owed(messenger, 0)
        ];
    }

    function _returnOf(uint256 n) internal view returns (BridgeMinter.Return memory) {
        return minter.returnsFrom(n, 1)[0];
    }

    function _confirmR(uint256 n, uint256 i) internal returns (bool ok) {
        address k = _member(i);
        if (k == address(0)) return false;
        bool before = hub.returnState(address(minter), n).finalizedAt != 0;
        BridgeMinter.Return memory r = _returnOf(n);
        SvmBridgeHub.ReturnFact[] memory f = new SvmBridgeHub.ReturnFact[](1);
        f[0] = SvmBridgeHub.ReturnFact(address(minter), n, r.asset, r.sender, r.to, r.amount);
        ok = _call(Op.ConfirmR, k, address(hub), 0, abi.encodeCall(hub.confirmReturns, (f)));
        if (!ok || before) return ok;
        bytes32 v = keccak256(abi.encode("r", n));
        _vote(v, k);
        if (hub.returnState(address(minter), n).finalizedAt != 0 && _voted(v, sets.activeHash()) < NEED) {
            _fail(P.Threshold, 3);
        }
    }

    function _isMember(address who) internal view returns (bool) {
        return sets.weightIn(sets.activeHash(), who) != 0;
    }

    function _balance(address token, address who) private view returns (uint256) {
        return token == address(0) ? who.balance : ERC20(token).balanceOf(who);
    }

    function _tokenOf(uint32 id) private view returns (address) {
        return id == 0 ? address(0) : custody.tokenOf(id);
    }

    function _pay(uint256 n, address caller, uint256 gasLimit) internal returns (bool) {
        BridgeMinter.Return memory r = _returnOf(n);
        uint256 had = _balance(_tokenOf(r.asset), r.to);
        uint256 kept = custody.unclaimed(r.to);
        if (r.to == actors[2]) Reenterer(payable(r.to)).aim(n);
        bool isFinal = hub.returnState(address(minter), n).finalizedAt != 0;
        if (!_payCall(n, caller, gasLimit)) return false;
        if (!isFinal) _fail(P.Threshold, 10);
        if (caller != r.to && !_isMember(caller)) _fail(P.Strangers, 101);
        kept = custody.unclaimed(r.to) - kept;
        had = _balance(_tokenOf(r.asset), r.to) - had;
        if (had + kept != r.amount && (r.asset == 0 || !_taxed(_tokenOf(r.asset)))) _fail(P.Payouts, 12);
        _paid(n, r, kept);
        return true;
    }

    function _payCall(uint256 n, address caller, uint256 gasLimit) private returns (bool) {
        bytes memory data = abi.encodeCall(hub.payOut, (address(minter), n));
        return _callGas(Op.Pay, caller, address(hub), 0, gasLimit, data);
    }

    function _paid(uint256 n, BridgeMinter.Return memory r, uint256 kept) private {
        if (hubPaused) _fail(P.PauseHolds, 4);
        if (paid[n]) _fail(P.Once, 2);
        else unpaid[r.asset] -= r.amount;
        paid[n] = true;
        netSvm[r.asset][clock / 3600] += int256(r.amount);
        if (_sum(netSvm[r.asset], clock) > int256(custody.dailyLimitOf(r.asset))) _fail(P.Limits, 5);
        if (!_asset(r.asset).local) {
            if (ERC20(custody.tokenOf(r.asset)).totalSupply() > custody.capOf(r.asset)) _fail(P.Limits, 6);
        }
        if (kept == 0) return;
        ++done[uint8(Op.Parked)];
        parked[r.to] += kept;
        allParked += kept;
        if (r.to == alice || r.to == actors[3]) _fail(P.Payouts, 11); // they accept money
    }

    /// A recipient fetches what a payout couldn't deliver, for itself or another address.
    function _fetch(address who, address to) internal returns (bool ok) {
        uint256 want = parked[who];
        uint256 had = to.balance;
        ok = _callGas(Op.Claim, who, address(custody), 0, 2_000_000, abi.encodeCall(custody.claim, (to)));
        if (!ok) return false;
        if (want == 0 || to.balance - had != want) _fail(P.Payouts, 13);
        parked[who] = 0;
        allParked -= want;
    }

    /// Pays an account's fees out. Only the account, its payee or a validator may start that.
    function _takeFees(address account, uint32 id, address caller) internal returns (bool) {
        address payee = book.payeeOf(account);
        if (id != 0 && _tokenOf(id) == address(0)) return false;
        uint256 had = _balance(_tokenOf(id), payee);
        uint256 before = custody.fees(id);
        uint256 most = _claimable(account, id);
        bytes memory data = abi.encodeCall(hub.claimFees, (account, id));
        if (!_call(_kindOf(account), caller, address(hub), 0, data)) return false;
        if (hubPaused) _fail(P.PauseHolds, 10);
        if (caller != account && caller != payee && !_isMember(caller) && sets.operatorOf(caller) != account) {
            _fail(P.Strangers, 102);
        }
        had = _balance(_tokenOf(id), payee) - had;
        if (had == 0 || had > most) _fail(P.Fees, 14);
        if (before - custody.fees(id) != had && (id == 0 || !_taxed(_tokenOf(id)))) _fail(P.Fees, 15);
        return true;
    }

    function _claimable(address account, uint32 id) internal view returns (uint256) {
        uint32[] memory ids = new uint32[](1);
        ids[0] = id;
        return book.claimable(account, ids)[0];
    }

    function _kindOf(address account) private view returns (Op what) {
        what = minter.isMessenger(account) ? Op.FeesMessenger : Op.FeesValidator;
        for (uint256 i; i < treasuries.length; ++i) {
            if (account == treasuries[i]) what = Op.FeesTreasury;
        }
    }

    /// The fee must be the weighted middle of reports made in the last day by members of the active set.
    function _report(uint256 i, uint256 fee) internal returns (bool ok) {
        address k = _member(i);
        if (k == address(0)) return false;
        uint256 old = book.messengerFee();
        ok = _call(Op.Report, k, address(book), 0, abi.encodeCall(book.reportFee, (fee)));
        if (!ok) return false;
        (reportOf[k], reportAt[k]) = (fee, clock);
        uint256 now_ = book.messengerFee();
        if (now_ != old) ++done[uint8(Op.FeeMoved)];
        T.ValidatorSet memory s = _setOf(sets.activeHash());
        uint256 below;
        uint256 upTo;
        uint256 total;
        for (uint256 j; j < s.signers.length; ++j) {
            uint256 at = reportAt[s.signers[j]];
            if (at == 0 || clock - at > 1 days) continue;
            total += s.weights[j];
            if (reportOf[s.signers[j]] < now_) below += s.weights[j];
            if (reportOf[s.signers[j]] <= now_) upTo += s.weights[j];
        }
        // It may at most double in an hour, and then stays below the middle.
        bool held = now_ == 2 * book.hourFee();
        if (total < NEED_PAUSE ? now_ != old : (2 * below > total || (2 * upTo < total && !held))) _fail(P.Fees, 16);
        if (clock >= hourAt + 1 hours) (hourAt, hourFrom) = (clock, old);
        if (now_ > 2 * hourFrom && now_ != old) _fail(P.Fees, 17);
    }

    // -------------------------------------------------- votes

    /// Which votes are about the same thing: only the newest one in effect counts.
    function _subject(uint8 kind, address target, uint256 value) internal pure returns (bytes32) {
        if (kind == T.REMOVE_MESSENGER) kind = T.ADD_MESSENGER;
        if (kind == T.REMOVE_RPC) kind = T.ADD_RPC;
        return keccak256(abi.encode(kind, target, kind == T.ADD_RPC ? value : 0));
    }

    function _actionHash(uint256 n, SvmBridgeVotes.Action memory a) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("Action(uint256 nonce,uint8 kind,address target,uint256 value)"), _nonce(n), a.kind, a.target, a.value
            )
        );
    }

    function _open(uint8 kind, address target, uint256 value, uint256 i) internal returns (uint256) {
        address k = _member(i);
        why = 0;
        if (k == address(0)) return 0;
        if (!_call(Op.Propose, k, address(votes), 0, abi.encodeCall(votes.propose, (kind, target, value)))) return 0;
        return votes.count();
    }

    function _signA(uint256 n, uint256 i) internal returns (bool ok) {
        address k = _member(i);
        if (k == address(0)) return false;
        SvmBridgeVotes.Action memory a = votes.action(n);
        bytes32 d = _digest(_actionHash(n, a));
        ok = _call(Op.SignA, k, address(hub), 0, abi.encodeCall(hub.signAction, (n, _sig(k, d))));
        if (!ok) return false;
        _vote(d, k);
        if (a.passedAt != 0 || votes.action(n).passedAt == 0) return ok;
        ++done[uint8(Op.Passed)];
        if (_voted(d, sets.activeHash()) < (a.kind == T.PAUSE ? NEED_PAUSE : NEED)) _fail(P.Threshold, 4);
        if (clock > a.createdAt + (a.kind == T.PAUSE ? 1 days : 7 days)) _fail(P.Timelocks, 15);
        if (a.kind == T.PAUSE) {
            ++done[uint8(Op.HubPaused)];
            (hubPaused, hubPausedAt) = (true, clock);
            hubPauseNonce = _nonce(n);
            ++hubPauses;
        }
    }

    /// A raise of a cap or daily limit on SteemVM, seen from now.
    function _isRaise(SvmBridgeVotes.Action memory a) internal view returns (bool) {
        uint32 id = uint32(uint160(a.target));
        return (a.kind == T.SET_CAP && a.value > custody.capOf(id))
            || (a.kind == T.SET_DAILY_LIMIT && a.value > custody.dailyLimitOf(id));
    }

    function _applyV(uint256 n, address caller) internal returns (bool ok) {
        SvmBridgeVotes.Action memory a = votes.action(n);
        bool raise = _isRaise(a);
        address old;
        bytes32 before;
        if (a.kind == T.UPGRADE_LOCAL) (old, before) = (_codeOf(a.target), fingerprint(n));
        ok = _call(Op.Apply, caller, address(hub), 0, abi.encodeCall(hub.applyVote, (n)));
        if (!ok) return false;
        if (!_isMember(caller) && !minter.isMessenger(caller)) _fail(P.Strangers, 103);
        if (a.passedAt == 0 || a.applied) _fail(P.Threshold, 5);
        if (clock > a.createdAt + 21 days) _fail(P.Timelocks, 16);
        if (raise && (hubPaused || hubPauses != seen[n].hubPauses)) _fail(P.Timelocks, 9);
        // BNB takes a raise first, unless the token is a wrapped one here.
        bool wrapped = custody.kindOf(uint32(uint160(a.target))) == SvmBridgeCustody.AssetKind.Wrapped;
        if (raise && !wrapped && carriedBy[n] == address(0)) _fail(P.Timelocks, 19);
        bytes32 g = _subject(a.kind, a.target, a.value);
        if (a.kind != T.UNPAUSE) {
            if (n < latestSvm[g]) _fail(P.Settings, 3);
            latestSvm[g] = n;
        }
        uint32 id = uint32(uint160(a.target));
        if (a.kind == T.UNPAUSE) {
            if (hubPaused) {
                ++done[uint8(Op.HubUnpaused)];
                if (a.value < hubPauseNonce) _fail(P.PauseHolds, 5);
                if (clock < hubPausedAt + WAIT && _voted(_digest(_actionHash(n, a)), sets.activeHash()) < NEED_FAST) {
                    _fail(P.PauseHolds, 6);
                }
            }
            hubPaused = false;
        } else if (a.kind == T.SET_CAP || a.kind == T.SET_DAILY_LIMIT) {
            g = keccak256(abi.encode(a.kind, id));
            (svmRaiseAt[g], svmRaiseTo[g], svmRaisePauses[g]) = (clock, a.value, hubPauses);
            ++done[uint8(Op.LimitSet)];
        } else if (a.kind == T.UPGRADE_LOCAL) {
            _upgraded(n, a, old, before);
        } else {
            ++done[uint8(Op.SettingSvm)];
            if (a.kind == T.SET_BRIDGE_FEE || a.kind == T.SET_MESSENGER_MIN_BALANCE || a.kind == T.ADD_RPC) {
                if (clock < a.passedAt + WAIT) _fail(P.Timelocks, 1);
            }
            if (a.kind == T.SET_MIN_AMOUNT) svmRules[id].min = a.value;
            else if (a.kind == T.SET_TOKEN_OPEN) svmRules[id].open = a.value == 1;
            else if (a.kind == T.SET_MIN_USD) minUsd = a.value;
            else if (a.kind == T.SET_PRICE_FEED) feedOf[id] = bytes32(a.value);
            else if (a.kind == T.SET_PRICE_RATE) rateOf[id] = a.value;
            else if (a.kind == T.SET_BRIDGE_FEE) feeBps = a.value;
            else if (a.kind == T.SET_MESSENGER_MIN_BALANCE) minBalance = a.value;
            else if (a.kind == T.ADD_RPC) ++rpcCount;
            else if (a.kind == T.REMOVE_RPC) --rpcCount;
            else _fail(P.Settings, 4);
        }
    }

    function _upgraded(uint256 n, SvmBridgeVotes.Action memory a, address old, bytes32 before) private {
        address next = address(uint160(a.value));
        if (next == old) {
            ++done[uint8(Op.UpLocalCancel)];
        } else {
            ++done[uint8(Op.UpLocal)];
            if (clock < a.passedAt + WAIT) _fail(P.Upgrades, 1);
            if (hubPauses != seen[n].hubPauses) _fail(P.Upgrades, 2); // a pause since the proposal ends it
        }
        if (_codeOf(a.target) != next) _fail(P.Upgrades, 4);
        if (fingerprint(n) != before) _fail(P.Upgrades, 5);
    }

    function _need(uint8 kind) internal view returns (uint256) {
        if (kind == T.PAUSE) return NEED_PAUSE;
        return kind == T.UNPAUSE && (!bnbPaused || _bnow() < bnbPausedAt + WAIT) ? NEED_FAST : NEED;
    }

    function _carryData(uint256 nonce, uint8 kind, address target, uint256 value, T.ValidatorSet memory set, T.Sig[] memory s)
        internal
        view
        returns (bytes memory)
    {
        if (kind == T.PAUSE) return abi.encodeCall(minter.pause, (nonce, set, s));
        if (kind == T.UNPAUSE) return abi.encodeCall(minter.unpause, (nonce, value, set, s));
        if (kind == T.UPGRADE_REMOTE) {
            return abi.encodeCall(minter.queueUpgrade, (nonce, target, address(uint160(value)), set, s));
        }
        if (kind == T.ADD_MESSENGER) return abi.encodeCall(minter.addMessenger, (nonce, target, set, s));
        if (kind == T.REMOVE_MESSENGER) return abi.encodeCall(minter.removeMessenger, (nonce, target, set, s));
        if (kind == T.ADD_TOKEN) {
            uint32 id = uint32(uint160(target));
            return abi.encodeCall(minter.addToken, (nonce, id, tokens.token(id).info, set, s));
        }
        return abi.encodeCall(minter.queueSetting, (nonce, kind, target, value, set, s));
    }

    function _carry(uint256 n, address by) internal returns (bool ok) {
        SvmBridgeVotes.Action memory a = votes.action(n);
        bytes32 d = _digest(_actionHash(n, a));
        T.ValidatorSet memory set = _setOf(minter.setHash());
        T.Sig[] memory s = _stored(set, d);
        bool allowed = minter.isMessenger(by)
            || (a.target == by && (a.kind == T.ADD_MESSENGER || a.kind == T.REMOVE_MESSENGER))
            || (a.kind == T.PAUSE && sets.weightIn(minter.setHash(), by) != 0);
        ok = _call(Op.Carry, by, address(minter), 0, _carryData(_nonce(n), a.kind, a.target, a.value, set, s));
        if (!ok) return false;
        if (!allowed) _fail(P.Strangers, 104);
        if (_weight(set, s, d) < _need(a.kind)) _fail(P.Threshold, 6);
        if (_bnow() > a.createdAt + (a.kind == T.PAUSE ? 2 days : 14 days)) _fail(P.Timelocks, 17);
        if (carriedBy[n] != address(0)) _fail(P.Once, 3);
        carriedBy[n] = by;
        bytes32 g = _subject(a.kind, a.target, 0);
        if (n < latestBnb[g]) _fail(P.Settings, 5);
        latestBnb[g] = n;
        _carried(n, a, by);
    }

    /// A pause on BNB ends what was proposed before it. The two clocks differ a little, so only by more than that.
    function _beforePause(uint256 n) private view returns (bool) {
        return bnbPauses != seen[n].bnbPauses && seen[n].at + 2 * MAX_SKEW < bnbPausedReal;
    }

    function _carried(uint256 n, SvmBridgeVotes.Action memory a, address) private {
        uint32 id = uint32(uint160(a.target));
        if (a.kind == T.PAUSE) {
            ++done[uint8(Op.BnbPaused)];
            (bnbPaused, bnbPausedAt, bnbPausedReal, bnbPauseNonce) = (true, _bnow(), clock, _nonce(n));
            ++bnbPauses;
            if (upWaits.number != 0) ++done[uint8(Op.UpKilled)];
            bool stays = setWaits.level == 3; // 90% signed it
            if (setWaits.set != 0 && !stays) ++done[uint8(Op.SetCancelled)];
            delete upWaits;
            if (!stays) delete setWaits;
            (uint256 up, uint256 next) = _waiting();
            if (up != 0) _fail(P.Upgrades, 6);
            if ((next != 0) != stays) _fail(P.Timelocks, 18);
        } else if (a.kind == T.UNPAUSE) {
            ++done[uint8(Op.BnbUnpaused)];
            // With 90% also ahead of the pause it lifts, which then no longer counts.
            if (a.value < bnbPauseNonce) _fail(P.PauseHolds, 11);
            bnbPaused = false;
        } else if (a.kind == T.SET_CAP || a.kind == T.SET_DAILY_LIMIT) {
            Rules storage r = bnbRules[id];
            if (a.value > (a.kind == T.SET_CAP ? r.cap : r.daily)) {
                if (bnbPaused || _beforePause(n)) _fail(P.Timelocks, 11);
                (seen[n].queuedAt, seen[n].queuedPauses) = (uint64(_bnow()), uint64(bnbPauses));
            } else if (a.kind == T.SET_CAP) {
                r.cap = a.value;
            } else {
                r.daily = a.value;
            }
        } else if (a.kind == T.SET_MIN_AMOUNT) {
            bnbRules[id].min = a.value;
        } else if (a.kind == T.SET_TOKEN_OPEN) {
            bnbRules[id].open = a.value == 1;
        } else if (a.kind == T.ADD_TOKEN) {
            if (bnbPaused) _fail(P.PauseHolds, 7);
            _track(id);
        } else if (a.kind == T.UPGRADE_REMOTE) {
            address next = address(uint160(a.value));
            if (_beforePause(n)) _fail(P.Upgrades, 7);
            delete upWaits;
            (uint256 up,) = _waiting();
            if (next == _codeOf(a.target)) {
                ++done[uint8(Op.UpLocalCancel)];
                if (up != 0) _fail(P.Upgrades, 8);
            } else {
                ++done[uint8(Op.UpQueued)];
                upWaits = Waiting(n, 0, a.target, next, _bnow(), bnbPauses, 0);
            }
        } else if (a.kind == T.ADD_MESSENGER) {
            if (!minter.isMessenger(a.target)) _fail(P.Settings, 6);
            ++done[uint8(Op.MessengerAdded)];
        } else if (a.kind == T.REMOVE_MESSENGER) {
            if (minter.isMessenger(a.target)) _fail(P.Settings, 7);
            ++done[uint8(Op.MessengerRemoved)];
        } else {
            _fail(P.Settings, 8);
        }
    }

    /// When the upgrade and the set that wait on BNB are ready; 0 = none.
    function _waiting() internal view returns (uint256 up, uint256 next) {
        (,, uint64 u,) = minter.nextUpgrade();
        (,, uint64 s,,) = minter.nextSet();
        return (u, s);
    }

    function _finish(uint256 n, address by) internal returns (bool ok) {
        SvmBridgeVotes.Action memory a = votes.action(n);
        ok = _call(Op.Finish, by, address(minter), 0, abi.encodeCall(minter.applySetting, (_nonce(n))));
        if (!ok) return false;
        ++done[uint8(Op.RaiseApplied)];
        if (a.value == NONE) ++done[uint8(Op.LimitGone)];
        if (!minter.isMessenger(by)) _fail(P.Strangers, 105);
        if (seen[n].queuedAt == 0 || _bnow() < seen[n].queuedAt + WAIT) _fail(P.Timelocks, 3);
        if (bnbPaused || seen[n].queuedPauses != bnbPauses) _fail(P.Timelocks, 4);
        if (n < latestBnb[_subject(a.kind, a.target, 0)]) _fail(P.Settings, 9);
        seen[n].queuedAt = 0;
        if (a.kind == T.SET_CAP) bnbRules[uint32(uint160(a.target))].cap = a.value;
        else bnbRules[uint32(uint160(a.target))].daily = a.value;
    }

    function _applyUp(address by) internal returns (bool ok) {
        bytes32 before = upWaits.number == 0 ? bytes32(0) : fingerprint(0);
        ok = _call(Op.UpRemote, by, address(minter), 0, abi.encodeCall(minter.applyUpgrade, ()));
        if (!ok) return false;
        if (!minter.isMessenger(by)) _fail(P.Strangers, 106);
        if (upWaits.number == 0) {
            _fail(P.Upgrades, 9);
            return ok;
        }
        if (_bnow() < upWaits.at + WAIT) _fail(P.Upgrades, 10);
        if (upWaits.pauses != bnbPauses) _fail(P.Upgrades, 11);
        if (_codeOf(upWaits.target) != upWaits.next) _fail(P.Upgrades, 12);
        if (fingerprint(0) != before) _fail(P.Upgrades, 13);
        delete upWaits;
    }

    function _confirmA(uint256 n, uint256 i) internal returns (bool ok) {
        address k = _member(i);
        if (carriedBy[n] == address(0) || k == address(0)) return false;
        SvmBridgeVotes.Action memory a = votes.action(n);
        SvmBridgeHub.CarriedFact[] memory f = new SvmBridgeHub.CarriedFact[](1);
        f[0] = SvmBridgeHub.CarriedFact(n, carriedBy[n]);
        ok = _call(Op.ConfirmA, k, address(hub), 0, abi.encodeCall(hub.confirmActions, (f)));
        if (!ok || a.carried) return ok;
        bytes32 v = keccak256(abi.encode("a", n));
        _vote(v, k);
        if (!votes.action(n).carried) return ok;
        if (_voted(v, sets.activeHash()) < NEED) _fail(P.Threshold, 7);
        bytes32 g = _subject(a.kind, a.target, a.value);
        if (n > latestSvm[g]) latestSvm[g] = n;
        if (a.kind != T.ADD_TOKEN) return ok;
        ++done[uint8(Op.TokenListed)];
        uint32 id = uint32(uint160(a.target));
        SvmBridgeTokens.Row memory r = tokens.token(id);
        svmRules[id] = Rules(r.info.cap, r.info.dailyLimit, r.info.minAmount, true);
        rateOf[id] = ONE;
        for (uint256 x; x < assets.length; ++x) {
            if (assets[x].id != id) continue;
            assets[x].svm = r.svmToken;
            if (r.remoteToken != assets[x].bnb) _fail(P.Accounting, 101);
        }
    }

    // -------------------------------------------------- validator sets

    function _startSet(address caller) internal returns (bool) {
        return _call(Op.StartSet, caller, address(hub), 0, abi.encodeCall(hub.startSetUpdate, ()));
    }

    function _setHashOf(bytes32 h) private view returns (bytes32) {
        T.ValidatorSet memory s = _setOf(h);
        return keccak256(
            abi.encode(
                keccak256("UpdateValidatorSet(uint64 nonce,address[] signers,uint16[] weights)"),
                s.nonce,
                keccak256(abi.encodePacked(s.signers)),
                keccak256(abi.encodePacked(s.weights))
            )
        );
    }

    function _signS(uint256 i) internal returns (bool any) {
        bytes32 h = sets.pendingHash();
        if (h == 0) return false;
        bytes32 d = _digest(_setHashOf(h));
        for (uint256 j; j < vals[i].keys.length; ++j) {
            address k = vals[i].keys[j];
            if (!sets.canSign(k)) continue;
            if (_call(Op.SignS, k, address(hub), 0, abi.encodeCall(hub.signSet, (h, _sig(k, d))))) any = true;
        }
    }

    function _carryS(bytes32 h, address by) internal returns (bool ok) {
        T.ValidatorSet memory next = _setOf(h);
        T.ValidatorSet memory cur = _setOf(minter.setHash());
        bytes32 d = _digest(_setHashOf(h));
        T.Sig[] memory s = _stored(cur, d);
        ok = _call(Op.CarryS, by, address(minter), 0, abi.encodeCall(minter.updateValidatorSet, (next, cur, s)));
        if (!ok) return false;
        if (!minter.isMessenger(by)) _fail(P.Strangers, 107);
        uint256 w = _weight(cur, s, d);
        if (w < 6_667) _fail(P.Threshold, 8);
        uint8 level = w >= 9_000 ? 3 : w >= NEED ? 2 : 1;
        uint256 at = _bnow() + (level == 1 ? T.slowSetWait() : SET_WAIT);
        // Only one with more weight takes the place of the one that waits, or with 90% one made later.
        if (setWaits.set != 0) {
            bool newer = level == 3 && next.nonce > sets.nonceOf(setWaits.set);
            if (level <= setWaits.level && !newer) _fail(P.SetsInStep, 2);
            if (h == setWaits.set && setWaits.at < at) at = setWaits.at;
        }
        if (_bnow() > (next.nonce >> 32) + 14 days) _fail(P.Timelocks, 19);
        setWaits = Waiting(0, h, address(0), address(0), at, bnbPauses, level);
        (, uint256 ready) = _waiting();
        if (ready != at) _fail(P.Timelocks, 20);
    }

    function _applyS(address by) internal returns (bool ok) {
        ok = _call(Op.ApplyS, by, address(minter), 0, abi.encodeCall(minter.applySet, ()));
        if (!ok) return false;
        if (!minter.isMessenger(by)) _fail(P.Strangers, 108);
        if (setWaits.set == 0 || minter.setHash() != setWaits.set) _fail(P.SetsInStep, 3);
        if (_bnow() < setWaits.at) _fail(P.Timelocks, 13);
        if (setWaits.level < 3 && setWaits.pauses != bnbPauses) _fail(P.Timelocks, 14);
        delete setWaits;
    }

    /// Oracles confirm the set BNB holds.
    function _confirmS(uint256 i) internal returns (bool ok) {
        bytes32 h = minter.setHash();
        bytes32 active = sets.activeHash();
        if (h == active) return false;
        address k = _memberOf(i, active);
        if (k == address(0)) k = _memberOf(i, h);
        return _confirmSBy(k, h, active);
    }

    function _confirmSBy(address k, bytes32 h, bytes32 active) internal returns (bool ok) {
        if (k == address(0) || h == active) return false;
        ok = _call(Op.ConfirmS, k, address(hub), 0, abi.encodeCall(hub.confirmSetUpdate, (h, minter.setCarrier())));
        if (!ok) return false;
        bytes32 v = keccak256(abi.encode("s", h, minter.setCarrier()));
        _vote(v, k);
        if (sets.activeHash() == active) return ok;
        ++done[uint8(Op.SetActive)];
        if (_voted(v, active) < NEED && _voted(v, h) < NEED) _fail(P.Threshold, 9);
    }

    // -------------------------------------------------- messengers, tokens

    function _infoOf(address op) internal view returns (SvmBridgeHub.MessengerInfo memory info) {
        (address[] memory list, SvmBridgeHub.MessengerInfo[] memory infos) = hub.messengers();
        for (uint256 i; i < list.length; ++i) {
            if (list[i] == op) return infos[i];
        }
    }

    /// Validator i joins, everyone approves, and it carries its own approval.
    function _join(uint256 i) internal override returns (bool) {
        address k = _member(i);
        if (k == address(0)) return false;
        if (!_call(Op.Join, k, address(hub), 0, abi.encodeCall(hub.registerMessenger, ()))) return false;
        uint256 n = _infoOf(vals[i].op).openVote;
        if (n == 0) return false;
        for (uint256 j; j < vals.length; ++j) {
            _signA(n, j);
        }
        if (!_carry(n, vals[i].op)) return false;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n, j);
        }
        return minter.isMessenger(vals[i].op);
    }

    function _firstOpening() internal override returns (bool) {
        uint256 n = _open(T.UNPAUSE, address(0), 0, 0);
        for (uint256 j; n != 0 && j < vals.length; ++j) {
            _signA(n, j);
        }
        return n != 0 && _applyV(n, _member(0)) && !hub.paused();
    }

    function _describe(uint256 c, bool unlimited) internal returns (bool ok) {
        address k;
        for (uint256 i; k == address(0) && i < vals.length; ++i) {
            k = _member(i);
        }
        MockToken t = coins[c];
        uint256 unit = 10 ** t.decimals();
        T.Token memory d = T.Token(
            c == 2 || c == 4 ? REMOTE : LOCAL,
            address(t),
            t.decimals(),
            t.name(),
            t.symbol(),
            unlimited ? NONE : 20_000 * unit,
            unlimited ? NONE : 5_000 * unit,
            unit
        );
        ok = _call(Op.Describe, k, address(tokens), 0, abi.encodeCall(tokens.describe, (d)));
    }

    function _listCoin(uint256 c) internal override returns (bool) {
        if (!_describe(c, false)) return false;
        uint32 id = uint32(tokens.count() - 1);
        uint256 n = _open(T.ADD_TOKEN, address(uint160(id)), uint256(T.tokenHash(tokens.token(id).info)), 0);
        if (n == 0) return false;
        for (uint256 j; j < vals.length; ++j) {
            _signA(n, j);
        }
        if (!_carry(n, vals[0].op)) return false;
        for (uint256 j; j < vals.length; ++j) {
            _confirmA(n, j);
        }
        return tokens.isListed(id);
    }

    // -------------------------------------------------- what an upgrade must not change

    /// Everything anyone can read, in one hash: settings, lists, records, balances, on both sides. `vote` is the one
    /// being applied, which is marked as such. The upgrade waiting on BNB is left out: applying it empties it.
    function fingerprint(uint256 vote) public view returns (bytes32 h) {
        h = keccak256(abi.encode(_printHub(vote), _printFunds(), _printSets(), _printBnb()));
    }

    function _printHub(uint256 vote) private view returns (bytes32 h) {
        h = keccak256(
            abi.encode(
                hub.custody(), hub.sets(), hub.rpcs(), hub.tokens(), hub.feeBook(), hub.votes(), hub.gov(), hub.remoteChainId()
            )
        );
        h = keccak256(
            abi.encode(
                h, hub.unpauseDelay(), hub.setInterval(), hub.minter(), hub.paused(), hub.retired(), hub.pausedAt(), hub.messengerMinBalance()
            )
        );
        {
            (address[] memory list, SvmBridgeHub.MessengerInfo[] memory infos) = hub.messengers();
            h = keccak256(abi.encode(h, list, infos));
        }
        uint256 last = custody.lastId();
        for (uint256 i = last < 20 ? 1 : last - 19; i <= last; ++i) {
            (address[] memory who, T.Sig[] memory sigs, uint64 at) = hub.signaturesOf(hub.withdrawalDigest(i));
            h = keccak256(abi.encode(h, hub.withdrawal(i), who, sigs, at));
        }
        last = minter.returnCount();
        for (uint256 i = last < 20 ? 1 : last - 19; i <= last; ++i) {
            h = keccak256(abi.encode(h, hub.returnState(address(minter), i)));
        }
        h = keccak256(
            abi.encode(h, votes.hub(), votes.custody(), votes.sets(), votes.rpcs(), votes.tokens(), votes.raiseDelay(), votes.upgradeDelay())
        );
        last = votes.count();
        h = keccak256(abi.encode(h, votes.pauseNonce(), votes.lifted(), last));
        for (uint256 i = last < 30 ? 1 : last - 29; i <= last; ++i) {
            SvmBridgeVotes.Action memory a = votes.action(i);
            if (i == vote) a.applied = true;
            h = keccak256(abi.encode(h, a, votes.nonceOf(i)));
        }
        h = keccak256(abi.encode(h, rpcs.hub(), rpcs.list()));
    }

    function _printFunds() private view returns (bytes32 h) {
        h = keccak256(
            abi.encode(custody.gov(), custody.raiseDelay(), custody.controller(), custody.lastId(), custody.assets(), address(custody).balance)
        );
        for (uint256 i; i < 4; ++i) {
            h = keccak256(abi.encode(h, custody.unclaimed(actors[i])));
        }
        h = keccak256(
            abi.encode(h, tokens.hub(), tokens.custody(), tokens.remoteChainId(), tokens.remoteVault(), tokens.minUsd(), tokens.count())
        );
        h = keccak256(abi.encode(h, tokens.listed(), book.hub(), book.treasury(), book.bridgeFeeBps(), book.messengerFee()));
        for (uint256 i; i < vals.length; ++i) {
            address k = vals[i].keys[vals[i].keys.length - 1];
            (uint128 fee, uint64 at) = book.reports(k);
            h = keccak256(abi.encode(h, book.payeeOf(vals[i].op), fee, at));
        }
        uint256 n = tokens.count();
        for (uint32 a; a < n; ++a) {
            (bytes32 feed, uint256 rate) = tokens.priceRule(a);
            h = keccak256(abi.encode(h, tokens.token(a), feed, rate, tokens.wrappedAt(a), tokens.minimumOf(a)));
            h = keccak256(
                abi.encode(
                    h, custody.kindOf(a), custody.tokenOf(a), custody.locked(a), custody.fees(a), custody.limits(a), custody.netReleased(a)
                )
            );
            h = keccak256(abi.encode(h, custody.capOf(a), custody.dailyLimitOf(a), book.validatorPool(a)));
            address t = custody.tokenOf(a);
            if (t != address(0)) {
                h = keccak256(
                    abi.encode(h, ERC20(t).totalSupply(), ERC20(t).balanceOf(address(custody)), ERC20(t).balanceOf(alice))
                );
            }
            for (uint256 i; i < vals.length; ++i) {
                h = keccak256(abi.encode(h, book.owed(vals[i].op, a)));
            }
            h = keccak256(abi.encode(h, book.owed(treasuries[treasuries.length - 1], a)));
        }
    }

    function _printSets() private view returns (bytes32 h) {
        h = keccak256(
            abi.encode(
                sets.hub(), sets.jailGraceBlocks(), sets.domainSeparator(), sets.activeHash(), sets.pendingHash(), sets.activatedAt()
            )
        );
        h = keccak256(abi.encode(h, sets.getSet(sets.activeHash()), sets.getSet(sets.pendingHash())));
        for (uint256 i; i < vals.length; ++i) {
            address op = vals[i].op;
            address k = sets.keyOf(op);
            h = keccak256(
                abi.encode(h, k, sets.operatorOfKey(k), sets.keyNonce(op), sets.weightIn(sets.activeHash(), k), book.payeeOf(op))
            );
        }
    }

    function _printBnb() private view returns (bytes32 h) {
        h = keccak256(
            abi.encode(
                minter.vault(), minter.svmHub(), minter.svmCustody(), minter.svmChainId(), minter.raiseDelay(), minter.unpauseDelay(),
                minter.upgradeDelay(), minter.setDelay(), minter.domainSeparator(), vault.controller()
            )
        );
        uint256 n = votes.count();
        uint256 from = n < 30 ? 0 : n - 30;
        uint256[] memory nonces = new uint256[](n - from);
        for (uint256 i; i < nonces.length; ++i) {
            nonces[i] = _nonce(from + i + 1);
            (uint8 kind, address target, uint64 at, uint64 ready, uint256 value) = minter.queued(nonces[i]);
            h = keccak256(abi.encode(h, kind, target, at, ready, value));
        }
        n = minter.returnCount();
        uint256 d = minter.deliveryCount();
        BridgeMinter.Snapshot memory s = minter.snapshot(n < 20 ? 1 : n - 19, d < 20 ? 0 : d - 20, 20, nonces);
        delete s.nextUpgrade;
        h = keccak256(abi.encode(h, s, n, d, minter.lifted(), minter.messengers(), minter.assetIds()));
        for (uint256 i; i < assets.length; ++i) {
            ERC20 t = ERC20(assets[i].bnb);
            h = keccak256(abi.encode(h, minter.assetInfo(assets[i].id), minter.netMinted(assets[i].id), vault.locked(address(t))));
            h = keccak256(abi.encode(h, t.totalSupply(), t.balanceOf(bob), t.balanceOf(alice), t.balanceOf(address(vault))));
        }
    }
}
