// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {BridgeFuzzKnown} from "../src/BridgeFuzzKnown.sol";

/// Random runs in Foundry that count which steps really succeed and which properties break, to judge the
/// harness itself: RUNS=100 STEPS=150 SEED=1 KNOWN=true forge test --match-test test_stats -vv
contract StatsTest is Test {
    uint8 constant OPS = 49;
    uint8 constant PROPS = 21;

    function test_stats() public {
        BridgeFuzz f = vm.envOr("KNOWN", false) ? BridgeFuzz(new BridgeFuzzKnown()) : new BridgeFuzz();
        uint256 runs = vm.envOr("RUNS", uint256(20));
        uint256 steps = vm.envOr("STEPS", uint256(150));
        uint256 seed0 = vm.envOr("SEED", uint256(1));
        uint256[] memory total = new uint256[](OPS);
        uint256[] memory reached = new uint256[](OPS); // in how many runs
        uint256[] memory fails = new uint256[](PROPS);
        uint256[] memory reverts = new uint256[](40);
        uint256 start = vm.snapshotState();
        for (uint256 r; r < runs; ++r) {
            uint256 seed = uint256(keccak256(abi.encode(seed0, r)));
            uint256 old;
            for (uint256 i; i < steps; ++i) {
                (bool ok, uint256 which) = step(f, uint256(keccak256(abi.encode(seed, i))));
                if (!ok) ++reverts[which];
                uint256 b = f.broken() & ~old;
                if (b == 0) continue;
                old |= b;
                for (uint8 p; p < PROPS; ++p) {
                    if (b >> p & 1 == 0) continue;
                    ++fails[p];
                    console.log("run / property / code", r, p, f.code(p));
                    console.log("   after steps, action", i + 1, which);
                }
            }
            for (uint256 k; k < OPS; ++k) {
                uint256 n = f.done(k);
                total[k] += n;
                if (n > 0) ++reached[k];
            }
            vm.revertToState(start);
        }
        for (uint256 k; k < OPS; ++k) {
            console.log("op / total / runs that did it", k, total[k], reached[k]);
        }
        for (uint256 k; k < PROPS; ++k) {
            if (fails[k] != 0) console.log("PROPERTY BROKEN / runs", k, fails[k]);
        }
        for (uint256 k; k < 40; ++k) {
            if (reverts[k] != 0) console.log("action reverted / times", k, reverts[k]);
        }
    }

    function step(BridgeFuzz f, uint256 x) internal returns (bool ok, uint256 which) {
        which = x % 40;
        uint256 a = uint256(keccak256(abi.encode(x, 1)));
        uint256 b = uint256(keccak256(abi.encode(x, 2)));
        uint256 c = uint256(keccak256(abi.encode(x, 3)));
        uint8 m = uint8(b >> 128) | uint8(a >> 128); // most validators take part
        bytes memory d;
        if (which == 0) d = abi.encodeCall(f.out, (uint8(a), b, c));
        else if (which == 1) d = abi.encodeCall(f.back, (uint8(a), b, c));
        else if (which == 2) d = abi.encodeCall(f.signWithdrawal, (a, m));
        else if (which == 3) d = abi.encodeCall(f.deliver, (a, b, c));
        else if (which == 4) d = abi.encodeCall(f.confirmDelivery, (a, m));
        else if (which == 5) d = abi.encodeCall(f.wholeTransfer, (uint8(a), b, c, m));
        else if (which == 6) d = abi.encodeCall(f.confirmReturn, (a, c, m));
        else if (which == 7) d = abi.encodeCall(f.payOut, (a, b, uint8(c)));
        else if (which == 8) d = abi.encodeCall(f.raiseFee, (a, b));
        else if (which == 9) d = abi.encodeCall(f.fund, (a));
        else if (which == 10) d = abi.encodeCall(f.claim, (a));
        else if (which == 11) d = abi.encodeCall(f.propose, (uint8(a), b, c, m));
        else if (which == 12) d = abi.encodeCall(f.vote, (a, m));
        else if (which == 13) d = abi.encodeCall(f.applyVote, (a, uint8(b)));
        else if (which == 14) d = abi.encodeCall(f.carry, (a, b, c));
        else if (which == 15) d = abi.encodeCall(f.applySetting, (a, b, c));
        else if (which == 16) d = abi.encodeCall(f.confirmAction, (a, m));
        else if (which == 17) d = abi.encodeCall(f.wholeVote, (uint8(a), b, c, a >> 9, uint8(c >> 128)));
        else if (which == 18) d = abi.encodeCall(f.describeToken, (uint8(a)));
        else if (which == 19) d = abi.encodeCall(f.deployReplacement, ());
        else if (which == 20) d = abi.encodeCall(f.stake, (a, b, uint8(c)));
        else if (which == 21) d = abi.encodeCall(f.newValidator, (a, b % 3 != 0));
        else if (which == 22) d = abi.encodeCall(f.rotateKey, (a));
        else if (which == 23) d = abi.encodeCall(f.startSetUpdate, (a));
        else if (which == 24) d = abi.encodeCall(f.signSet, (m));
        else if (which == 25) d = abi.encodeCall(f.carrySet, (a, b));
        else if (which == 26) d = abi.encodeCall(f.confirmSet, (m));
        else if (which == 27) d = abi.encodeCall(f.wholeSetUpdate, (a, b, c, uint8(c >> 128)));
        else if (which == 28) d = abi.encodeCall(f.joinRelayer, (a, b % 2 == 0));
        else if (which == 29) d = abi.encodeCall(f.leaveRelayer, (a, b, uint8(c)));
        else if (which == 30) d = abi.encodeCall(f.time, (a, uint8(b)));
        else if (which == 31) d = abi.encodeCall(f.lie, (uint8(a), uint8(b), c));
        else if (which == 32) d = abi.encodeCall(f.rogueRelayer, (uint8(a), uint8(b), c, uint8(c >> 128)));
        else if (which == 33) d = abi.encodeCall(f.spamVotes, (a, b));
        else if (which == 34) d = abi.encodeCall(f.stranger, (a, b));
        else if (which < 37) d = abi.encodeCall(f.wholeReturn, (uint8(a), b, c, m));
        else d = abi.encodeCall(f.live, (uint8(a), b, c % 2 == 0));
        (ok,) = address(f).call(d);
    }
}
