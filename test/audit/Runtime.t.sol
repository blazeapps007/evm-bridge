// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Audit 2, area "deployment": the hub took transfers as soon as it had started, while BridgeMinter's address on BNB was
/// still only a prediction from the deployer's next nonces. It starts paused now, until validators open it by vote.
contract RuntimeTest is BaseTest {
    function setUp() public override {
        vm.chainId(LOCAL);
        vm.warp(1_800_000_000);
        vm.roll(700_000);
        vm.etch(address(STAKING), type(MockStaking).runtimeCode);
        uint256[] memory s = stakeTable();
        for (uint256 i; i < s.length; ++i) {
            addValidator(string.concat("val", vm.toString(i)), s[i]);
        }
        deployAll();
        for (uint256 i; i < vals.length; ++i) {
            registerKey(i);
        }
        vm.prank(vals[0].signer);
        hub.start();
        vm.deal(alice, 1_000 * ONE);
    }

    /// L-35. 75% of the weight 48 hours after the deployment, or 90% at once.
    function test_L35_transfersOpenByVoteOnly() public {
        address expected = hub.minter();
        assertEq(expected.code.length, 0);
        vm.expectRevert(SvmBridgeHub.IsPaused.selector);
        vm.prank(alice);
        hub.bridgeOut{value: 100 * ONE}(T.STEEM, bob, 100 * ONE, 0);
        assertTrue(hub.paused());
        assertEq(votes.pauseNonce(), 0);

        uint256 snap = vm.snapshotState();
        uint256 n = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.expectRevert(SvmBridgeHub.TooEarly.selector);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        vm.warp(block.timestamp + 48 hours);
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertFalse(hub.paused());
        outSteem(alice, bob, 100 * ONE, 0);
        vm.revertToState(snap);

        n = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertFalse(hub.paused());
        // Nothing is left of it: the first real pause and its end work as always.
        vm.warp(block.timestamp + 1);
        vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        assertTrue(hub.paused());
        n = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2, 3));
        vm.prank(vals[0].signer);
        hub.applyVote(n);
        assertFalse(hub.paused());
    }

    /// Why that matters: the address BridgeMinter was expected at can become unreachable.
    function test_expectedAddressCanBeLost() public {
        address expected = hub.minter();
        // One more transaction from the deployer on BNB, and nothing can ever be created at the expected address.
        address d = bscDeployer();
        uint64 n = vm.getNonce(d);
        assertEq(vm.computeCreateAddress(d, n + 3), expected);
        vm.setNonce(d, n + 1); // the real chain: any transfer or failed transaction
        vm.chainId(REMOTE);
        vm.startPrank(d);
        BridgeMinter code = new BridgeMinter();
        BridgeVault vaultCode = new BridgeVault();
        vm.stopPrank();
        assertTrue(address(code) != expected && address(vaultCode) != expected);
        assertEq(vm.computeCreateAddress(d, vm.getNonce(d)), expected); // where the vault's proxy would land instead
        assertTrue(vm.computeCreateAddress(d, vm.getNonce(d) + 1) != expected); // BridgeMinter's proxy
        assertEq(expected.code.length, 0);
    }
}
