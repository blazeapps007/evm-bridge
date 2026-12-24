// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {BaseTest, T} from "../Base.t.sol";

/// Second audit, area "oracle": what the oracle's findings need from the contracts.
contract OracleAuditTest is BaseTest {
    /// O-2: only the bridge key itself can hand in its pause signature, so it needs STEEM of its own. Its
    /// operator, or anyone else who still has STEEM, can't do it.
    function test_O2_nobodyElseCanHandInAPauseSignature() public {
        vm.prank(vals[0].signer);
        uint256 n = votes.propose(T.PAUSE, address(0), 0);
        T.Sig memory s = sign(vals[0].signer, hub.actionDigest(n));
        address op = vals[0].op;
        vm.expectRevert();
        vm.prank(op);
        hub.signAction(n, s);
        vm.expectRevert();
        vm.prank(address(0xBEEF));
        hub.signAction(n, s);
        vm.prank(vals[0].signer); // control
        hub.signAction(n, s);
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
