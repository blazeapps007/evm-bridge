// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

contract LeadAudit is BaseTest {
    /// A passed but unapplied unpause vote, overtaken by a second pause, blocks every later unpause vote.
    function test_lead_hubCanNeverUnpause() public {
        uint256 p1 = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        carry(p1);
        vm.warp(block.timestamp + 1 hours);
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2)); // passes, must wait 48 h
        vm.warp(block.timestamp + 1 hours);
        uint256 p2 = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        carry(p2); // reaches BNB before the unpause, so that nonce is stale there
        vm.warp(block.timestamp + 30 days);
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeHub.Expired.selector);
        hub.applyVote(u);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(u));
        vm.prank(relayer);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        minter.unpause(u, set, s);
        // all validators together can't create a new unpause vote, now or in a year
        for (uint256 k; k < 2; ++k) {
            uint256 n = hub.actionCount() + 1;
            bytes32 d = T.digest(T.minterDomain(REMOTE, address(minter)), T.hashAction(n, T.UNPAUSE, address(0), 0));
            for (uint256 i; i < vals.length; ++i) {
                T.Sig memory g = sign(vals[i].signer, d);
                vm.prank(vals[i].signer);
                vm.expectRevert(SvmBridgeHub.AlreadyDone.selector);
                hub.signAction(n, T.UNPAUSE, address(0), 0, g);
            }
            vm.warp(block.timestamp + 365 days);
        }
        assertTrue(hub.paused());
    }

    /// One validator with 1 of 10000 weight uses up the nonces: nothing voted later can reach BNB.
    function test_lead_oneValidatorDisablesBnbActions() public {
        for (uint256 i; i < 257; ++i) {
            voteOne(hub.actionCount() + 1, T.SET_MIN_AMOUNT, T.assetTarget(0), 1000 + i, 4);
        }
        (, uint16 w) = sets.activeWeight(vals[4].signer);
        assertEq(w, 1);
        uint256 p = vote(T.PAUSE, address(0), 0, all());
        assertTrue(hub.paused());
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(p));
        vm.prank(relayer);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        minter.pause(p, set, s);
        // after a week the junk votes expire, so no nonce the minter would accept can be signed on the hub
        vm.warp(block.timestamp + 8 days);
        assertFalse(minter.paused());
        assertGt(hub.actionCount() + 1, minter.highestNonce() + 256);
        T.Sig memory g = sign(vals[0].signer, hub.actionDigest(100));
        SvmBridgeHub.Action memory a = hub.action(100);
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeHub.Expired.selector);
        hub.signAction(100, a.kind, a.target, a.value, g);
    }

    /// Moving to a new minter lifts a pause on BNB and forgets the 24-hour net flow.
    function test_lead_migrationLosesPauseAndDailyWindow() public {
        uint256 id = sendOut(T.STEEM, bob, 5_000 * ONE);
        assertTrue(minter.delivered(id));
        vm.chainId(REMOTE);
        T.ValidatorSet memory none;
        BridgeMinter next = new BridgeMinter(none, address(hub), address(custody), LOCAL, address(minter), new T.Token[](0), [uint256(48 hours), 48 hours, 0]);
        vm.chainId(LOCAL);
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        carry(p);
        uint256 m = vote(T.MIGRATE, address(next), 0, who(0, 1, 2));
        carry(m);
        vm.warp(block.timestamp + 7 days);
        vm.prank(relayer);
        minter.applySetting(m);
        emit log_named_uint("old paused", minter.paused() ? 1 : 0);
        emit log_named_uint("new paused", next.paused() ? 1 : 0);
        assertTrue(minter.paused());
        assertFalse(next.paused());
        assertEq(next.netMinted(T.STEEM), 0);
    }

    /// A stray pause vote makes the next pause fail on BNB, but a further pause vote made by hand gets through.
    function test_lead_strayPauseCanBeRepairedByVotingAgain() public {
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        uint256 stray = vote(T.PAUSE, address(0), 0, who(4));
        uint256 u = vote(T.UNPAUSE, address(0), 0, all());
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        carry(u);
        voteOpen(stray, who(0, 1, 2));
        assertTrue(hub.paused());
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.actionDigest(stray));
        vm.prank(relayer);
        vm.expectRevert(BridgeMinter.StaleNonce.selector);
        minter.pause(stray, set, s);
        assertFalse(minter.paused());
        carry(vote(T.PAUSE, address(0), 0, who(0, 1, 2)));
        assertTrue(minter.paused());
    }
}
