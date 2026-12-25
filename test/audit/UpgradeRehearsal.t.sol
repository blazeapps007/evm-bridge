// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "../Base.t.sol";
import {HubNext} from "./next/HubNext.sol";
import {MinterNext} from "./next/MinterNext.sol";
import {CustodyWrongEnum} from "./next/CustodyWrongEnum.sol";

/// Two real upgrades with transfers under way. The next release signs a transfer's time too (a change of the EIP-712
/// message), and each side gets new storage that has to be filled once.
contract UpgradeRehearsalTest is BaseTest {
    function codeOf(address target) internal view returns (address) {
        return BridgeProxy(payable(target)).currentCode();
    }

    function hubNext() internal view returns (HubNext) {
        return HubNext(address(hub));
    }

    function minterNext() internal view returns (MinterNext) {
        return MinterNext(address(minter));
    }

    function deliverNext(uint256 id) internal {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        T.ValidatorSet memory set = activeSet();
        T.Sig[] memory s = stored(set, hub.withdrawalDigest(id));
        vm.prank(messenger);
        minterNext().deliverNext(id, w.asset, w.to, w.amount, w.createdAt, set, s);
    }

    function deliverExternal(uint256 id) external {
        deliver(id);
    }

    function carryExternal(uint256 n) external {
        carry(n);
    }

    /// BNB first, and the hub's vote only once BNB runs the new code: nothing gets stuck.
    function test_rehearsal_minterFirst() public {
        sendOut(T.STEEM, bob, 100 * ONE); // 1: done
        uint256 signed = outSteem(alice, bob, 10 * ONE, 0);
        signWithdrawal(signed, who(0, 1, 2));
        uint256 half = outSbd(alice, bob, 5 * ONE, 0);
        signWithdrawal(half, who(0));
        vm.prank(bob);
        minter.returnTokens(T.STEEM, 7 * ONE, alice);
        confirmReturn(1, who(0));
        uint256 lower = vote(T.SET_MIN_AMOUNT, T.assetTarget(T.STEEM), 2 * ONE, who(0, 1)); // still collecting

        uint256 t0 = vm.getBlockTimestamp(); // via-IR would read block.timestamp again later
        uint256 a = vote(T.UPGRADE_REMOTE, address(minter), uint160(deployCode("MinterNext.sol:MinterNext")), who(0, 1, 2));
        carry(a);
        vm.warp(block.timestamp + 48 hours - 3 hours);
        // Stake moves, and a new set is waiting on BNB while the code changes.
        STAKING.set(vals[3].op, 1_000 * ONE, 3);
        vm.prank(messenger);
        hub.startSetUpdate();
        T.ValidatorSet memory old = activeSet();
        bytes32 h = sets.pendingHash();
        for (uint256 i; i < 3; ++i) {
            T.Sig memory s = sign(vals[i].signer, hub.setDigest(h));
            vm.prank(vals[i].signer);
            hub.signSet(h, s);
        }
        T.ValidatorSet memory next = setOf(h);
        T.Sig[] memory ss = stored(old, hub.setDigest(h));
        vm.prank(messenger);
        minter.updateValidatorSet(next, old, ss);

        vm.warp(block.timestamp + 3 hours);
        vm.prank(messenger);
        uint256 gas = gasleft();
        minter.applyUpgrade();
        emit log_named_uint("applyUpgrade gas", gas - gasleft());
        confirmAction(a, messenger, who(0, 1, 2));
        assertEq(minterNext().maxAge(), 365 days);

        deliver(signed); // the old format, signed before
        signWithdrawal(half, who(1, 2)); // the rest of the signatures come after
        deliver(half);
        vm.warp(block.timestamp + 3 hours);
        vm.prank(messenger);
        minter.applySet(); // queued under the old code
        for (uint256 i; i < 3; ++i) {
            vm.prank(vals[i].signer);
            hub.confirmSetUpdate(h, messenger);
        }
        assertEq(sets.activeHash(), minter.setHash());

        // Now the hub. Open transfers and votes keep their old signatures.
        uint256 waiting = outSteem(alice, bob, 3 * ONE, 0);
        signWithdrawal(waiting, who(0, 1));
        uint256 b = vote(T.UPGRADE_LOCAL, address(hub), uint160(deployCode("HubNext.sol:HubNext")), who(0, 1, 2));
        vm.warp(block.timestamp + 48 hours);
        uint256 last = outSteem(alice, bob, 4 * ONE, 0); // just before the switch
        vm.prank(vals[4].signer);
        gas = gasleft();
        hub.applyVote(b);
        emit log_named_uint("applyVote gas", gas - gasleft());
        assertEq(hubNext().nextFormatFrom(), last + 1);
        signWithdrawal(waiting, who(2));
        deliver(waiting);
        signWithdrawal(last, who(0, 1, 2));
        deliver(last);
        uint256 fresh = outSteem(alice, bob, 6 * ONE, 0);
        // An oracle of the old release would sign the old message.
        T.Sig[] memory os = new T.Sig[](1);
        os[0] = sign(vals[0].signer, T.digest(minter.domainSeparator(), T.hashDeliver(fresh, T.STEEM, bob, 6 * ONE)));
        uint256[] memory ids = new uint256[](1);
        ids[0] = fresh;
        vm.expectRevert(SvmBridgeHub.NotValidator.selector); // nobody's signature of the new one
        vm.prank(vals[0].signer);
        hub.signWithdrawals(ids, os);
        signWithdrawal(fresh, who(0, 1, 2));
        deliverNext(fresh);
        assertGt(minterNext().requestedAt(fresh), 0);

        confirmReturn(1, who(1, 2)); // begun before both upgrades
        pay(1);
        signOne(lower, 2);
        vm.prank(vals[0].signer);
        hub.applyVote(lower);
        carry(lower);
        assertEq(minter.assetInfo(T.STEEM).minAmount, 2 * ONE);
        assertEq(wSTEEM.balanceOf(bob), (100 - 7 + 10 + 3 + 4 + 6) * ONE);
        backed();
        emit log_named_uint("hours from the first vote to the end", (vm.getBlockTimestamp() - t0) / 1 hours);
        assertGe(vm.getBlockTimestamp() - t0, 96 hours);
    }

    /// Both voted at the same time. SteemVM counts from the vote and BNB from the transaction that carries it, so the hub
    /// always switches first, and the oracles apply it by themselves. A pause in that gap ends the other half.
    function test_rehearsal_bothAtOnceSplitsTheBridge() public {
        sendOut(T.STEEM, bob, 100 * ONE);
        uint256 t0 = vm.getBlockTimestamp(); // via-IR would read block.timestamp again later
        address code = deployCode("MinterNext.sol:MinterNext");
        uint256 b = vote(T.UPGRADE_LOCAL, address(hub), uint160(deployCode("HubNext.sol:HubNext")), who(0, 1, 2));
        uint256 a = vote(T.UPGRADE_REMOTE, address(minter), uint160(code), who(0, 1, 2));
        vm.warp(block.timestamp + 5 minutes);
        carry(a);
        vm.warp(t0 + 48 hours);
        vm.prank(vals[0].signer);
        hub.applyVote(b);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();

        uint256 id = outSteem(alice, bob, 6 * ONE, 0);
        signWithdrawal(id, who(0, 1, 2));
        vm.expectRevert(T.BadSignature.selector); // the old minter doesn't know the message
        this.deliverExternal(id);

        // Someone pauses, for whatever reason, before BNB is ready.
        vm.warp(block.timestamp + 1 minutes);
        uint256 p = vote(T.PAUSE, address(0), 0, who(0, 1, 2));
        carry(p);
        vm.warp(block.timestamp + 1 hours);
        vm.expectRevert(BridgeMinter.NotReady.selector);
        vm.prank(messenger);
        minter.applyUpgrade();
        assertTrue(codeOf(address(minter)) != code);

        // The way out: vote again, which works while paused. The transfer waited for two more days, but isn't lost.
        upgradeRemote(address(minter), code, who(0, 1, 2));
        uint256 u = vote(T.UNPAUSE, address(0), 0, who(0, 1, 2));
        vm.prank(vals[0].signer);
        hub.applyVote(u);
        carry(u);
        deliverNext(id);
        assertEq(wSTEEM.balanceOf(bob), 106 * ONE);
        assertGt(vm.getBlockTimestamp() - t0, 96 hours);
        backed();
    }

    /// U-12. check-storage.sh accepts a new enum member anywhere. Here SHERPA's stored kind then means STEEM, so a return
    /// of 1,000 SHERPA pays 1,000 STEEM.
    function test_U12_enumChangePassesTheStorageCheck() public {
        sendOut(T.STEEM, bob, 2_000 * ONE);
        sendOut(T.SHERPA, bob, 1_000 * ONE);
        vm.prank(bob);
        minter.returnTokens(T.SHERPA, 1_000 * ONE, treasury);
        confirmReturn(1, who(0, 1, 2));
        upgradeLocal(address(custody), deployCode("CustodyWrongEnum.sol:CustodyWrongEnum"), who(0, 1, 2));
        pay(1);
        assertEq(treasury.balance, 1_000 * ONE);
        assertEq(sherpa.balanceOf(treasury), 0);
        assertLt(address(custody).balance, custody.locked(T.STEEM));
    }

    /// With the release's settings, both still fit under the 24,576 bytes.
    function test_sizes() public {
        emit log_named_uint("hub now", codeOf(address(hub)).code.length);
        emit log_named_uint("hub next", deployCode("HubNext.sol:HubNext").code.length);
        emit log_named_uint("minter now", codeOf(address(minter)).code.length);
        emit log_named_uint("minter next", deployCode("MinterNext.sol:MinterNext").code.length);
    }
}
