// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BaseTest, T} from "../Base.t.sol";
import {SvmBridgeHub} from "../../src/SvmBridgeHub.sol";

/// Second audit, area "oracle": what the oracle's findings need from the contracts.
contract OracleAuditTest is BaseTest {
    /// O-2 (M-21): only the bridge key itself could hand in its pause signature, so it needed STEEM of its own. Now anyone
    /// can, for example its operator.
    function test_O2_anyoneCanHandInAPauseSignature() public {
        vm.prank(vals[0].signer);
        uint256 n = votes.propose(T.PAUSE, address(0), 0);
        bytes32 d = hub.actionDigest(n);
        for (uint256 i; i < 3; ++i) {
            T.Sig memory s = sign(vals[i].signer, d);
            vm.prank(i == 0 ? vals[0].op : address(0xBEEF));
            hub.signAction(n, s);
        }
        assertTrue(hub.paused());
        // It gives nobody else a say.
        T.Sig memory own = sign(vals[3].op, d);
        vm.expectRevert(SvmBridgeHub.NotValidator.selector);
        vm.prank(vals[3].op);
        hub.signAction(n, own);
    }

    /// Handing in part of somebody's batch first doesn't make the batch fail.
    function test_M21_batchSurvivesACopy() public {
        uint256[] memory ids = new uint256[](3);
        T.Sig[] memory s = new T.Sig[](3);
        for (uint256 i; i < 3; ++i) {
            ids[i] = outSteem(alice, bob, 2 ether, 0);
            s[i] = sign(vals[0].signer, hub.withdrawalDigest(ids[i]));
        }
        uint256[] memory one = new uint256[](1);
        T.Sig[] memory copy = new T.Sig[](1);
        (one[0], copy[0]) = (ids[1], s[1]);
        vm.prank(address(0xBEEF));
        hub.signWithdrawals(one, copy);
        vm.prank(vals[0].signer);
        hub.signWithdrawals(ids, s);
        for (uint256 i; i < 3; ++i) {
            (address[] memory by,,) = hub.signaturesOf(hub.withdrawalDigest(ids[i]));
            assertEq(by.length, 1);
            assertEq(by[0], vals[0].signer);
        }
    }

    /// O-2: a bridge key can spend its STEEM like any other account.
    function test_O2_theHolderOfABridgeKeyCanEmptyIt() public {
        address key = vals[0].signer;
        vm.deal(key, 1 ether);
        vm.prank(key);
        (bool ok,) = address(0xBAD).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(key.balance, 0);
    }

    /// O-7: BNB accepts a return to any address except zero and the bridge's own, a module account too.
    function test_O7_aReturnToAModuleAccountIsAccepted() public {
        address feeCollector = 0xf1829676DB577682E944fc3493d451B67Ff3E29F; // sha256("fee_collector")[:20]
        address user = makeAddr("user");
        uint256 id = sendOut(T.SBD, user, 20 ether);
        assertGt(id, 0);
        vm.prank(user);
        minter.returnTokens(T.SBD, 0.1 ether, feeCollector);
    }

    /// O-9: any validator can record text with terminal control codes.
    function test_O9_controlCodesAreAccepted() public {
        vm.prank(vals[0].signer);
        hub.describeRpc("x", "https://evil.example/\r\x1b[2K   1  set-min-usd $5");
    }
}
