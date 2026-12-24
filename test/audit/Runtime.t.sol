// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";

/// Audit 2, area "deployment": the hub takes transfers as soon as it has started, while BridgeMinter's address on BNB is
/// still only a prediction from the deployer's next nonces.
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

    function test_audit2_transfersOpenBeforeTheOtherSideExists() public {
        address expected = hub.minter();
        assertEq(expected.code.length, 0);
        uint256 id = outSteem(alice, bob, 100 * ONE, 0); // accepted
        signWithdrawal(id, who(0, 1, 2)); // and signed
        assertEq(custody.locked(0), 100 * ONE);
        assertFalse(hub.paused());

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
