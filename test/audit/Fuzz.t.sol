// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// What stateful fuzzing (audits/2026-12-24-internal/fuzz) turned up, as short tests on the unchanged contracts.
/// All of it is minor: each test also shows the way out.
contract FuzzFindingsTest is BaseTest {
    address constant A0 = address(0);

    function signExternal(uint256 n, uint256 i) external {
        signOne(n, i);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    function applyV(uint256 n) internal {
        vm.prank(vals[0].signer);
        hub.applyVote(n);
    }

    /// FUZZ-3: an unpause may name a pause number that never existed, up to the present second. If 75% sign one, a pause
    /// proposed in that same second can't collect signatures. One second later pausing works again.
    function test_FUZZ3_oddUnpauseBlocksPausesOfThatSecond() public {
        vote(T.UNPAUSE, A0, T.nonceAt(block.timestamp, type(uint32).max), who(0, 1, 2));
        vm.prank(vals[3].signer);
        uint256 p = votes.propose(T.PAUSE, A0, 0);
        vm.expectRevert(SvmBridgeVotes.Expired.selector);
        this.signExternal(p, 0);
        vm.warp(block.timestamp + 1);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        assertTrue(hub.paused() && minter.paused());
    }

    /// FUZZ-1: SteemVM is running again, but nobody carried the unpause to BNB within 14 days. The same unpause can't
    /// be voted again, though SteemVM would still show the old one. Naming a later number works.
    function test_FUZZ1_unpauseNotCarriedInTime() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        applyV(u);
        vm.warp(block.timestamp + 14 days + 1);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(u);
        uint256 last = votes.pauseNonce();
        assertEq(last, minter.lastPause());
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.NotPaused.selector);
        votes.propose(T.UNPAUSE, A0, last);
        carry(vote(T.UNPAUSE, A0, last + 1, who(0, 1, 2)));
        assertFalse(hub.paused() || minter.paused());
    }

    /// FUZZ-1, with what the operator command can do: pause again, wait 48 hours, unpause again.
    function test_FUZZ1_pausingAgainAlsoWorks() public {
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        applyV(vote(T.UNPAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 14 days + 1);
        carry(vote(T.PAUSE, A0, 0, who(0, 1, 2)));
        vm.warp(block.timestamp + 48 hours);
        uint256 u = vote(T.UNPAUSE, A0, 0, who(0, 1, 2));
        applyV(u);
        carry(u);
        assertFalse(hub.paused() || minter.paused());
    }

    /// FUZZ-2: an upgrade voted after the pause on SteemVM but before that pause reached BNB is refused there for
    /// good, while SteemVM keeps the vote open for 21 days and takes no second one for the same code. A second copy of
    /// the code works at once.
    function test_FUZZ2_upgradeBetweenTheTwoPauses() public {
        uint256 p = vote(T.PAUSE, A0, 0, who(0, 1, 2));
        vm.warp(block.timestamp + 10);
        address code = address(new BridgeMinter());
        uint256 n = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2));
        vm.warp(block.timestamp + 30);
        carry(p);
        vm.expectRevert(BridgeMinter.Expired.selector);
        this.carryExternal(n);
        vm.warp(block.timestamp + 20 days);
        vm.prank(vals[0].signer);
        vm.expectRevert(SvmBridgeVotes.AlreadyDone.selector);
        votes.propose(T.UPGRADE_REMOTE, address(minter), uint160(code));
        address copy = address(new BridgeMinter());
        upgradeRemote(address(minter), copy, who(0, 1, 2));
        assertEq(BridgeProxy(payable(address(minter))).currentCode(), copy);
    }
}
