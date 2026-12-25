// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {IStaking} from "bridge/interfaces/IStaking.sol";

/// The cheatcodes Echidna (hevm), Medusa and Foundry have in common.
interface Cheats {
    function warp(uint256) external;
    function roll(uint256) external;
    function deal(address, uint256) external;
    function etch(address, bytes calldata) external;
    function prank(address) external;
    function addr(uint256) external returns (address);
    function sign(uint256, bytes32) external returns (uint8, bytes32, bytes32);
}

contract MockToken is ERC20 {
    uint8 immutable _d;
    bool public takesFee;

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 a) external {
        _mint(to, a);
    }

    function setFee(bool on) external {
        takesFee = on;
    }

    function _update(address from, address to, uint256 v) internal override {
        super._update(from, to, v);
        if (takesFee && from != address(0) && to != address(0)) super._update(to, address(0), v / 100 + 1);
    }
}

/// Stands in for SteemVM's price precompile (0x902). Unknown names give zeros.
contract MockPrices {
    mapping(bytes32 => uint256) internal rate;
    mapping(bytes32 => uint256) internal time;

    function set(string calldata pair, uint256 r, uint256 t) external {
        (rate[keccak256(bytes(pair))], time[keccak256(bytes(pair))]) = (r, t);
    }

    function getPrice(string calldata pair) external view returns (uint256, uint256, uint256) {
        return (rate[keccak256(bytes(pair))], 1, time[keccak256(bytes(pair))]);
    }
}

/// Stands in for cosmos/evm's staking precompile (same ABI, addresses as strings).
contract MockStaking {
    address[] public ops;
    mapping(address => uint256) public tokens;
    mapping(address => uint8) public status;
    mapping(address => bool) public jailed;
    mapping(address => int64) public unbondingHeight;
    mapping(address => string) internal text;

    function set(address op, uint256 t, uint8 s) external {
        if (status[op] == 0) {
            ops.push(op);
            text[op] = hexOf(op);
        }
        tokens[op] = t;
        status[op] = s;
        if (s == 3) jailed[op] = false;
        else unbondingHeight[op] = int64(int256(block.number));
    }

    function jail(address op) external {
        jailed[op] = true;
        status[op] = 2;
        unbondingHeight[op] = int64(int256(block.number));
    }

    function hexOf(address a) public pure returns (string memory) {
        bytes memory out = new bytes(42);
        out[0] = "0";
        out[1] = "x";
        bytes16 up = "0123456789ABCDEF";
        for (uint256 i; i < 40; ++i) {
            out[2 + i] = up[(uint160(a) >> (4 * (39 - i))) & 15];
        }
        return string(out);
    }

    function validator(address op) public view returns (IStaking.Validator memory v) {
        v.operatorAddress = text[op];
        v.jailed = jailed[op];
        v.status = status[op];
        v.tokens = tokens[op];
        v.unbondingHeight = unbondingHeight[op];
    }

    function validators(string memory, IStaking.PageRequest calldata)
        external
        view
        returns (IStaking.Validator[] memory out, IStaking.PageResponse memory page)
    {
        uint256 n;
        for (uint256 i; i < ops.length; ++i) {
            if (status[ops[i]] == 3) ++n;
        }
        out = new IStaking.Validator[](n);
        n = 0;
        for (uint256 i; i < ops.length; ++i) {
            if (status[ops[i]] == 3) out[n++] = validator(ops[i]);
        }
        page.total = uint64(n);
    }
}

// Recipients of a payout that behave badly, or nearly so.

contract Refuser {
    receive() external payable {
        revert("no");
    }
}

contract Burner {
    receive() external payable {
        while (true) {}
    }
}

/// Accepts, but needs about 90,000 of the 100,000 gas a payout gets, and refuses at once if it gets less. A caller that
/// sends too little gas must not be able to cause that refusal. (Without the early refusal nothing could go wrong: running
/// out of gas inside leaves the bridge too little to record anything.)
contract Hungry {
    receive() external payable {
        uint256 start = gasleft();
        require(start > 92_000, "too little gas");
        while (start - gasleft() < 90_000) {}
    }
}

/// Calls back into the bridge while it's being paid. None of these calls may work.
contract Reenterer {
    address internal hub;
    address internal custody;
    address internal minter;
    uint256 internal number;
    uint256 public hits;

    function arm(address hub_, address custody_, address minter_) external {
        (hub, custody, minter) = (hub_, custody_, minter_);
    }

    function aim(uint256 n) external {
        number = n;
    }

    receive() external payable {
        assembly ("memory-safe") {
            if tload(0) { stop() }
            tstore(0, 1)
        }
        _try(custody, 0, abi.encodeWithSignature("claim(address)", address(this)));
        _try(hub, 0, abi.encodeWithSignature("payOut(address,uint256)", minter, number));
        _try(hub, 0, abi.encodeWithSignature("claimFees(address,uint32)", address(this), 0));
        _try(hub, 1, abi.encodeWithSignature("bridgeOut(uint32,address,uint256,uint256)", 0, address(1), 1, 0));
        assembly ("memory-safe") {
            tstore(0, 0)
        }
    }

    function _try(address to, uint256 value, bytes memory data) private {
        (bool ok,) = to.call{value: value, gas: gasleft() / 4}(data);
        if (ok) ++hits;
    }
}
