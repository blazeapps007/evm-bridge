// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {Names} from "./Names.sol";

/// Random runs in Foundry that count which steps really succeed and which properties break, to judge the
/// harness itself: RUNS=100 STEPS=150 SEED=1 forge test --match-test test_stats -vv
contract StatsTest is Test {
    uint8 constant OPS = 76;
    uint8 constant PROPS = 24;
    uint256 constant ACTIONS = 59;

    struct Totals {
        uint256[] total;
        uint256[] reached; // in how many runs
        uint256[] fails;
        uint256[] reverts;
        uint256[] longest;
    }

    function test_stats() public {
        BridgeFuzz f = new BridgeFuzz();
        Totals memory t = Totals(
            new uint256[](OPS), new uint256[](OPS), new uint256[](PROPS), new uint256[](ACTIONS), new uint256[](16)
        );
        uint256 runs = vm.envOr("RUNS", uint256(20));
        uint256 start = vm.snapshotState();
        for (uint256 r; r < runs; ++r) {
            _run(f, t, r);
            for (uint256 k; k < OPS; ++k) {
                uint256 n = f.done(k);
                t.total[k] += n;
                if (n > 0) ++t.reached[k];
            }
            for (uint256 k; k < 16; ++k) {
                if (f.longest(k) > t.longest[k]) t.longest[k] = f.longest(k);
            }
            vm.revertToState(start);
        }
        for (uint256 k; k < OPS; ++k) {
            console.log(Names.ops()[k], t.total[k], t.reached[k]);
        }
        for (uint256 k; k < 16; ++k) {
            console.log("longest wait in hours", k, t.longest[k] / 3600);
        }
        for (uint256 k; k < PROPS; ++k) {
            if (t.fails[k] != 0) console.log("PROPERTY BROKEN / runs", Names.props()[k], t.fails[k]);
        }
        for (uint256 k; k < ACTIONS; ++k) {
            if (t.reverts[k] != 0) console.log("action reverted / times", k, t.reverts[k]);
        }
    }

    function _run(BridgeFuzz f, Totals memory t, uint256 r) private {
        uint256 seed = uint256(keccak256(abi.encode(vm.envOr("SEED", uint256(1)), r)));
        uint256 steps = vm.envOr("STEPS", uint256(150));
        uint256 old;
        for (uint256 i; i < steps; ++i) {
            (bool ok, uint256 which) = step(f, uint256(keccak256(abi.encode(seed, i))));
            if (!ok) ++t.reverts[which];
            uint256 b = f.broken() & ~old;
            if (b == 0) continue;
            old |= b;
            for (uint8 p; p < PROPS; ++p) {
                if (b >> p & 1 == 0) continue;
                ++t.fails[p];
                console.log(string.concat("run / after steps / ", Names.props()[p], " code"), r, i + 1, f.code(p));
                console.log("   action", which);
            }
        }
    }

    function step(BridgeFuzz f, uint256 x) internal returns (bool ok, uint256 which) {
        which = x % ACTIONS;
        bytes4[52] memory s = [
            f.out.selector, f.back.selector, f.signWithdrawal.selector, f.deliver.selector, f.confirmDelivery.selector,
            f.wholeTransfer.selector, f.confirmReturn.selector, f.payOut.selector, f.wholeReturn.selector, f.claim.selector,
            f.raiseFee.selector, f.report.selector, f.takeFees.selector, f.setPayee.selector, f.newTreasury.selector,
            f.setPrice.selector, f.propose.selector, f.vote.selector, f.applyVote.selector, f.carry.selector,
            f.applySetting.selector, f.applyUpgrade.selector, f.confirmAction.selector, f.wholeVote.selector,
            f.describeToken.selector, f.stake.selector, f.newValidator.selector, f.rotateKey.selector,
            f.startSetUpdate.selector, f.signSet.selector, f.carrySet.selector, f.applySet.selector, f.confirmSet.selector,
            f.wholeSetUpdate.selector, f.joinMessenger.selector, f.leaveMessenger.selector, f.time.selector, f.tax.selector,
            f.lie.selector, f.rogueMessenger.selector, f.spamVotes.selector, f.stranger.selector, f.repeatUpgradeStep.selector,
            // the deep ones more often
            f.wholeVote.selector, f.wholeUpgrade.selector, f.wholeTransfer.selector, f.wholeReturn.selector,
            f.wholeSetUpdate.selector, f.time.selector, f.wholeRaise.selector, f.stingyPayout.selector, f.hastyUnpause.selector
        ];
        uint256[5] memory a;
        for (uint256 i; i < 5; ++i) {
            a[i] = uint256(keccak256(abi.encode(x, i)));
        }
        bytes4 sel = which < 52 ? s[which] : f.live.selector;
        // Small types must be clean, or the call reverts before it starts.
        ok = _call(f, sel, a);
    }

    function _call(BridgeFuzz f, bytes4 sel, uint256[5] memory a) private returns (bool ok) {
        uint256 most = uint8(a[4]) | uint8(a[4] >> 8); // most validators take part
        // Which arguments are small, by position: 1 = uint8, 2 = bool.
        uint8[5] memory t;
        if (sel == f.out.selector || sel == f.wholeTransfer.selector || sel == f.back.selector || sel == f.wholeReturn.selector) t[0] = 1;
        if (sel == f.back.selector) t[2] = 1;
        if (sel == f.wholeReturn.selector) (t[2], t[3], t[4]) = (1, 1, 3);
        if (sel == f.wholeTransfer.selector || sel == f.propose.selector) t[3] = 3;
        if (sel == f.signWithdrawal.selector || sel == f.confirmDelivery.selector || sel == f.confirmReturn.selector
            || sel == f.vote.selector || sel == f.confirmAction.selector) t[1] = 3;
        if (sel == f.payOut.selector || sel == f.setPayee.selector || sel == f.applyVote.selector) t[1] = 1;
        if (sel == f.claim.selector) (t[0], t[1]) = (1, 1);
        if (sel == f.report.selector || sel == f.signSet.selector || sel == f.confirmSet.selector) t[0] = 3;
        if (sel == f.takeFees.selector) (t[1], t[2]) = (1, 1);
        if (sel == f.setPrice.selector) (t[0], t[3]) = (1, 1);
        if (sel == f.propose.selector || sel == f.wholeVote.selector || sel == f.describeToken.selector) t[0] = 1;
        if (sel == f.wholeVote.selector) t[4] = 1;
        if (sel == f.stake.selector || sel == f.leaveMessenger.selector) t[2] = 1;
        if (sel == f.newValidator.selector || sel == f.joinMessenger.selector) t[1] = 2;
        if (sel == f.wholeSetUpdate.selector || sel == f.wholeUpgrade.selector) t[3] = 1;
        if (sel == f.wholeRaise.selector) (t[0], t[3]) = (1, 1);
        if (sel == f.stingyPayout.selector) t[2] = 1;
        if (sel == f.time.selector) t[1] = 1;
        if (sel == f.tax.selector) (t[0], t[1]) = (1, 2);
        if (sel == f.lie.selector) (t[0], t[1]) = (1, 1);
        if (sel == f.rogueMessenger.selector) (t[0], t[1], t[3]) = (1, 1, 1);
        if (sel == f.repeatUpgradeStep.selector) t[0] = 1;
        if (sel == f.live.selector) (t[0], t[2], t[3]) = (1, 2, 2);
        for (uint256 i; i < 5; ++i) {
            if (t[i] == 1) a[i] = uint8(a[i]);
            else if (t[i] == 2) a[i] = a[i] % 2;
            else if (t[i] == 3) a[i] = most;
        }
        (ok,) = address(f).call(abi.encodePacked(sel, abi.encode(a)));
    }
}
