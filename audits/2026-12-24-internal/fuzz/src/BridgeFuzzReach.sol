// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BridgeFuzz} from "./BridgeFuzz.sol";

/// Shows how deep a fuzzer gets: each "never" is a claim that a step never succeeds, so all of them must be
/// broken. What the constructor does (two messengers join, USDT is listed) isn't counted.
contract BridgeFuzzReach is BridgeFuzz {
    uint256[OPS] private atStart;

    constructor() {
        atStart = done;
    }

    function _never(Op what) private view returns (bool) {
        return done[uint8(what)] == atStart[uint8(what)];
    }

    function echidna_never_Out() public view returns (bool) {
        return _never(Op.Out);
    }

    function echidna_never_Back() public view returns (bool) {
        return _never(Op.Back);
    }

    function echidna_never_Deliver() public view returns (bool) {
        return _never(Op.Deliver);
    }

    function echidna_never_ConfirmW() public view returns (bool) {
        return _never(Op.ConfirmW);
    }

    function echidna_never_ConfirmR() public view returns (bool) {
        return _never(Op.ConfirmR);
    }

    function echidna_never_Pay() public view returns (bool) {
        return _never(Op.Pay);
    }

    function echidna_never_Parked() public view returns (bool) {
        return _never(Op.Parked);
    }

    function echidna_never_Claim() public view returns (bool) {
        return _never(Op.Claim);
    }

    function echidna_never_Passed() public view returns (bool) {
        return _never(Op.Passed);
    }

    function echidna_never_Apply() public view returns (bool) {
        return _never(Op.Apply);
    }

    function echidna_never_Carry() public view returns (bool) {
        return _never(Op.Carry);
    }

    function echidna_never_Finish() public view returns (bool) {
        return _never(Op.Finish);
    }

    function echidna_never_ConfirmA() public view returns (bool) {
        return _never(Op.ConfirmA);
    }

    function echidna_never_StartSet() public view returns (bool) {
        return _never(Op.StartSet);
    }

    function echidna_never_CarryS() public view returns (bool) {
        return _never(Op.CarryS);
    }

    function echidna_never_ApplyS() public view returns (bool) {
        return _never(Op.ApplyS);
    }

    function echidna_never_ConfirmS() public view returns (bool) {
        return _never(Op.ConfirmS);
    }

    function echidna_never_SetActive() public view returns (bool) {
        return _never(Op.SetActive);
    }

    function echidna_never_SetCancelled() public view returns (bool) {
        return _never(Op.SetCancelled);
    }

    function echidna_never_Leave() public view returns (bool) {
        return _never(Op.Leave);
    }

    function echidna_never_Drop() public view returns (bool) {
        return _never(Op.Drop);
    }

    function echidna_never_MessengerAdded() public view returns (bool) {
        return _never(Op.MessengerAdded);
    }

    function echidna_never_MessengerRemoved() public view returns (bool) {
        return _never(Op.MessengerRemoved);
    }

    function echidna_never_FeesMessenger() public view returns (bool) {
        return _never(Op.FeesMessenger);
    }

    function echidna_never_FeesValidator() public view returns (bool) {
        return _never(Op.FeesValidator);
    }

    function echidna_never_FeesTreasury() public view returns (bool) {
        return _never(Op.FeesTreasury);
    }

    function echidna_never_RaiseFee() public view returns (bool) {
        return _never(Op.RaiseFee);
    }

    function echidna_never_Report() public view returns (bool) {
        return _never(Op.Report);
    }

    function echidna_never_FeeMoved() public view returns (bool) {
        return _never(Op.FeeMoved);
    }

    function echidna_never_Payee() public view returns (bool) {
        return _never(Op.Payee);
    }

    function echidna_never_Treasury() public view returns (bool) {
        return _never(Op.Treasury);
    }

    function echidna_never_Jail() public view returns (bool) {
        return _never(Op.Jail);
    }

    function echidna_never_Describe() public view returns (bool) {
        return _never(Op.Describe);
    }

    function echidna_never_TokenListed() public view returns (bool) {
        return _never(Op.TokenListed);
    }

    function echidna_never_HubPaused() public view returns (bool) {
        return _never(Op.HubPaused);
    }

    function echidna_never_HubUnpaused() public view returns (bool) {
        return _never(Op.HubUnpaused);
    }

    function echidna_never_BnbPaused() public view returns (bool) {
        return _never(Op.BnbPaused);
    }

    function echidna_never_BnbUnpaused() public view returns (bool) {
        return _never(Op.BnbUnpaused);
    }

    function echidna_never_UpLocal() public view returns (bool) {
        return _never(Op.UpLocal);
    }

    function echidna_never_UpLocalCancel() public view returns (bool) {
        return _never(Op.UpLocalCancel);
    }

    function echidna_never_UpQueued() public view returns (bool) {
        return _never(Op.UpQueued);
    }

    function echidna_never_UpRemote() public view returns (bool) {
        return _never(Op.UpRemote);
    }

    function echidna_never_UpKilled() public view returns (bool) {
        return _never(Op.UpKilled);
    }

    function echidna_never_LimitSet() public view returns (bool) {
        return _never(Op.LimitSet);
    }

    function echidna_never_LimitGone() public view returns (bool) {
        return _never(Op.LimitGone);
    }

    function echidna_never_RaiseApplied() public view returns (bool) {
        return _never(Op.RaiseApplied);
    }

    function echidna_never_SettingSvm() public view returns (bool) {
        return _never(Op.SettingSvm);
    }

    function echidna_never_MinimumBites() public view returns (bool) {
        return _never(Op.MinimumBites);
    }

    function echidna_never_Live100() public view returns (bool) {
        return _never(Op.Live100);
    }

    function echidna_never_Live101() public view returns (bool) {
        return _never(Op.Live101);
    }

    function echidna_never_Live102() public view returns (bool) {
        return _never(Op.Live102);
    }

    function echidna_never_Live103() public view returns (bool) {
        return _never(Op.Live103);
    }

    function echidna_never_Live104() public view returns (bool) {
        return _never(Op.Live104);
    }

    function echidna_never_Live105() public view returns (bool) {
        return _never(Op.Live105);
    }

    function echidna_never_Live106() public view returns (bool) {
        return _never(Op.Live106);
    }

    function echidna_never_Live107() public view returns (bool) {
        return _never(Op.Live107);
    }

    function echidna_never_Live75a() public view returns (bool) {
        return _never(Op.Live75a);
    }

    function echidna_never_Live75b() public view returns (bool) {
        return _never(Op.Live75b);
    }

    function echidna_never_Live75c() public view returns (bool) {
        return _never(Op.Live75c);
    }

    function echidna_never_Live75d() public view returns (bool) {
        return _never(Op.Live75d);
    }

    function echidna_never_Live75e() public view returns (bool) {
        return _never(Op.Live75e);
    }

    function echidna_never_Live75f() public view returns (bool) {
        return _never(Op.Live75f);
    }

    function echidna_never_Live75g() public view returns (bool) {
        return _never(Op.Live75g);
    }

    function echidna_never_Live75h() public view returns (bool) {
        return _never(Op.Live75h);
    }

    /// One sequence with 120 successful steps.
    function echidna_never_120_steps() public view returns (bool) {
        uint256 n;
        for (uint256 i; i < OPS; ++i) {
            n += done[i] - atStart[i];
        }
        return n < 120;
    }
}
