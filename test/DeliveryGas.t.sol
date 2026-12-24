// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import "./Base.t.sol";

/// What a delivery costs on BNB. The oracles' estimate (oracle/go/evmbridge/fees.go) uses the same numbers,
/// which were checked against real deliveries on a test network.
abstract contract DeliveryGas is BaseTest {
    uint256 internal constant BASE = 265_000;
    uint256 internal constant PER_KEY = 1_000;
    uint256 internal constant PER_SIGNATURE = 6_200;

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
        // Without this, storage that an earlier call in this test read would look cheap.
        vm.cool(address(minter));
        vm.cool(address(wSTEEM));
        deliver(id);
        uint256 gas = vm.lastCallGas().gasTotalUsed + intrinsic(id);
        uint256 estimate = BASE + PER_KEY * count() + PER_SIGNATURE * signers.length;
        emit log_named_uint(string.concat(vm.toString(signers.length), " signatures"), gas);
        emit log_named_uint("  estimate", estimate);
        // The 10% on top has to cover the dearest case, the first transfer in its hour. The very first of all also
        // opens the counters and may cost more.
        if (id > 1) assertLt(gas, estimate * 110 / 100);
    }

    /// What a transaction costs before the contract runs; the simulator leaves it out.
    function intrinsic(uint256 id) private view returns (uint256 gas) {
        SvmBridgeHub.Withdrawal memory w = hub.withdrawal(id);
        T.ValidatorSet memory set = activeSet();
        bytes memory data =
            abi.encodeCall(minter.deliver, (id, w.asset, w.to, w.amount, set, stored(set, hub.withdrawalDigest(id))));
        gas = 21_000;
        for (uint256 i; i < data.length; ++i) {
            gas += data[i] == 0 ? 4 : 16;
        }
    }

    /// forge-config: default.isolate = true
    function test_deliveryGas() public {
        send(who(0, 1, 2), "first");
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
