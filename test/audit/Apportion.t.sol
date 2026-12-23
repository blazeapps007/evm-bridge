// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test} from "forge-std/Test.sol";
import {Apportion} from "../../src/lib/Apportion.sol";

/// Exhaustive small cases and wide fuzzing for the parts a solver can't finish (division by a symbolic total).
contract ApportionAuditTest is Test {
    function run(uint256[] memory s) internal pure returns (uint16[] memory w) {
        address[] memory a = new address[](s.length);
        for (uint256 i; i < a.length; ++i) {
            a[i] = address(uint160(i + 1));
        }
        w = Apportion.weights(a, s);
    }

    /// Sum 10000, each at least 1, and each within 1 of its exact share unless a minimum had to be paid for.
    function check(uint256[] memory s) internal pure returns (bool ordered) {
        uint256 n = s.length;
        uint256[] memory keep = new uint256[](n);
        uint256 total;
        for (uint256 i; i < n; ++i) {
            total += keep[i] = s[i];
        }
        uint16[] memory w = run(s);
        uint256 sum;
        uint256 raised;
        for (uint256 i; i < n; ++i) {
            require(w[i] >= 1, "zero weight");
            sum += w[i];
            if (keep[i] * 10_000 < total) ++raised;
        }
        require(sum == 10_000, "sum");
        ordered = true;
        for (uint256 i; i < n; ++i) {
            uint256 low = keep[i] * 10_000 / total;
            require(w[i] <= low + 1 && w[i] + raised >= low, "far from the exact share");
            for (uint256 k; k < n; ++k) {
                if (keep[i] > keep[k] && w[i] < w[k]) ordered = false;
            }
        }
    }

    function test_exhaustive2() public {
        vm.pauseGasMetering();
        uint256[] memory s = new uint256[](2);
        for (uint256 a = 1; a <= 300; ++a) {
            for (uint256 b = 1; b <= 300; ++b) {
                uint256 free;
                assembly {
                    free := mload(0x40)
                }
                (s[0], s[1]) = (a, b);
                require(check(s), "order");
                assembly {
                    mstore(0x40, free)
                }
            }
        }
    }

    function test_exhaustive3() public {
        vm.pauseGasMetering();
        uint256[] memory s = new uint256[](3);
        uint256[14] memory big = [uint256(1), 2, 3, 4, 5, 7, 11, 19, 37, 9_999, 10_000, 10_001, 29_999, 1e24];
        for (uint256 a = 1; a <= 32 + 14; ++a) {
            for (uint256 b = 1; b <= 32 + 14; ++b) {
                for (uint256 c = 1; c <= 32 + 14; ++c) {
                    uint256 free;
                    assembly {
                        free := mload(0x40)
                    }
                    s[0] = a <= 32 ? a : big[a - 33];
                    s[1] = b <= 32 ? b : big[b - 33];
                    s[2] = c <= 32 ? c : big[c - 33];
                    check(s);
                    assembly {
                        mstore(0x40, free)
                    }
                }
            }
        }
    }

    /// Up to 150 validators, stakes spread over 27 orders of magnitude, so many land on the minimum.
    function testFuzz_many(uint256 seed, uint8 count) public pure {
        uint256[] memory s = new uint256[](1 + count % 150);
        for (uint256 i; i < s.length; ++i) {
            uint256 r = uint256(keccak256(abi.encode(seed, i)));
            s[i] = 1 + (r >> 8) % (10 ** (1 + (r % 27)));
        }
        check(s);
    }

    /// Note only: with minimum weights to pay for, the order of near-equal large stakes can flip by one point. The Go code
    /// does the same, so both sides agree.
    function test_note_orderCanFlipByOne() public pure {
        uint256[] memory s = new uint256[](5);
        (s[0], s[1], s[2], s[3], s[4]) = (1_000_001, 1_000_000, 1, 1, 1);
        uint256[] memory k = new uint256[](5);
        for (uint256 i; i < 5; ++i) {
            k[i] = s[i];
        }
        uint16[] memory w = run(k);
        assertEq(uint256(w[0]) + w[1] + w[2] + w[3] + w[4], 10_000);
        assertLt(w[0], w[1]);
    }
}
