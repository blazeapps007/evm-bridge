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

    constructor(string memory n, string memory s, uint8 d) ERC20(n, s) {
        _d = d;
    }

    function decimals() public view override returns (uint8) {
        return _d;
    }

    function mint(address to, uint256 a) external {
        _mint(to, a);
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
