// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// What a delivery costs on BNB. The oracles' estimate (oracle/go/evmbridge/fees.go) uses the same numbers and has
/// to stay a little above it. Run with --isolate, which counts whole transactions.
abstract contract DeliveryGas is BaseTest {
    uint256 internal constant BASE = 200_000;
    uint256 internal constant PER_KEY = 500;
    uint256 internal constant PER_SIGNATURE = 5_000;

    function count() internal pure virtual returns (uint256);

    function stakeTable() internal pure override returns (uint256[] memory s) {
        s = new uint256[](count());
        for (uint256 i; i < s.length; ++i) {
            s[i] = i < 3 ? 2600 * ONE : 2200 * ONE / (s.length - 3);
        }
    }

    function send(uint256[] memory signers, string memory to) private {
        uint256 id = outSteem(alice, makeAddr(to), 10 * ONE, ONE);
        signWithdrawal(id, signers);
        deliver(id);
        uint256 gas = vm.lastCallGas().gasTotalUsed;
        uint256 estimate = BASE + PER_KEY * count() + PER_SIGNATURE * signers.length;
        emit log_named_uint(string.concat(vm.toString(signers.length), " signatures"), gas);
        emit log_named_uint("  estimate", estimate);
        if (id > 1) assertLt(gas, estimate); // the very first one also opens the counters
    }

    /// forge-config: default.isolate = true
    function test_deliveryGas() public {
        send(who(0, 1, 2), "first");
        send(who(0, 1, 2), "second");
        uint256[] memory all = new uint256[](count());
        for (uint256 i; i < all.length; ++i) {
            all[i] = i;
        }
        send(all, "third");
        vm.warp(block.timestamp + 3 hours);
        send(who(0, 1, 2), "fourth"); // the first in its hour costs more
    }
}

contract DeliveryGas5 is DeliveryGas {
    function count() internal pure override returns (uint256) {
        return 5;
    }
}

contract DeliveryGas13 is DeliveryGas {
    function count() internal pure override returns (uint256) {
        return 13;
    }
}

contract DeliveryGas50 is DeliveryGas {
    function count() internal pure override returns (uint256) {
        return 50;
    }
}
