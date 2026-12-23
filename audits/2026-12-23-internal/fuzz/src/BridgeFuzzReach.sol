// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {World} from "./World.sol";
import {BridgeFuzzKnown} from "./BridgeFuzzKnown.sol";

/// Shows how deep a fuzzer gets: each "never" is a claim that a step never succeeds, so all of them must be
/// broken. (USDT is listed and two relayers join while the harness is built; those are not counted.)
contract BridgeFuzzReach is BridgeFuzzKnown {
    uint256[49] private atStart;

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

    function echidna_never_CarryS() public view returns (bool) {
        return _never(Op.CarryS);
    }

    function echidna_never_SetActive() public view returns (bool) {
        return _never(Op.SetActive);
    }

    function echidna_never_Claim() public view returns (bool) {
        return _never(Op.Claim);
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

    function echidna_never_TokenListed() public view returns (bool) {
        return _never(Op.TokenListed);
    }

    function echidna_never_Migrated() public view returns (bool) {
        return _never(Op.Migrated);
    }

    function echidna_never_RelayerRemoved() public view returns (bool) {
        return _never(Op.RelayerRemoved);
    }

    function echidna_never_RaiseApplied() public view returns (bool) {
        return _never(Op.RaiseApplied);
    }

    function echidna_never_LiveUnpauseOk() public view returns (bool) {
        return _never(Op.LiveUnpauseOk);
    }

    function echidna_never_LiveSetOk() public view returns (bool) {
        return _never(Op.LiveSetOk);
    }

    function echidna_never_LiveDeliverOk() public view returns (bool) {
        return _never(Op.LiveDeliverOk);
    }

    function echidna_never_LivePayOk() public view returns (bool) {
        return _never(Op.LivePayOk);
    }

    function echidna_never_LiveMigrateOk() public view returns (bool) {
        return _never(Op.LiveMigrateOk);
    }

    function echidna_never_120_successful_steps() public view returns (bool) {
        uint256 n;
        for (uint256 i; i < done.length; ++i) {
            n += done[i] - atStart[i];
        }
        return n < 120;
    }
}
