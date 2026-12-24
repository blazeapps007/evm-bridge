// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Upgradable} from "./Upgradable.sol";

/// @title The shared list of BNB RPC addresses every oracle reads, grouped by provider.
/// Created by the hub, which alone can switch an entry on or off (a 75% vote). Holds no funds.
contract SvmBridgeRpcs is Upgradable {
    uint256 public constant MIN_PROVIDERS = 3;

    struct Rpc {
        string provider;
        string url;
        bool active;
    }

    // Storage: add new variables at the end only.
    address public hub;
    bytes32[] internal _active;
    mapping(bytes32 id => Rpc) internal _rpcs;

    error OnlyHub();
    error BadRpc();

    modifier onlyHub() {
        if (msg.sender != hub) revert OnlyHub();
        _;
    }

    function init(address hub_, Rpc[] calldata initial) external initializer {
        hub = hub_;
        for (uint256 i; i < initial.length; ++i) {
            bytes32 id = _store(initial[i].provider, initial[i].url);
            if (_rpcs[id].active) revert BadRpc();
            _rpcs[id].active = true;
            _active.push(id);
        }
        if (providersWithout(0) < MIN_PROVIDERS) revert BadRpc();
    }

    function bridgePart() external pure override returns (bytes32) {
        return "rpcs";
    }

    /// @notice Records an address so validators can vote on its id. Oracles ignore it until they do.
    function describe(string calldata provider, string calldata url) external onlyHub returns (bytes32) {
        return _store(provider, url);
    }

    function setActive(bytes32 id, bool active) external onlyHub {
        if (!canSet(id, active)) revert BadRpc();
        _rpcs[id].active = active;
        if (active) {
            _active.push(id);
            return;
        }
        uint256 last = _active.length - 1;
        for (uint256 i; i < last; ++i) {
            if (_active[i] == id) {
                _active[i] = _active[last];
                break;
            }
        }
        _active.pop();
    }

    /// @notice Whether the change is possible: the entry exists, isn't already in that state, and at least
    /// three different providers remain.
    function canSet(bytes32 id, bool active) public view returns (bool) {
        Rpc storage r = _rpcs[id];
        if (bytes(r.url).length == 0 || r.active == active) return false;
        return active || providersWithout(id) >= MIN_PROVIDERS;
    }

    /// @notice The addresses in use. Ones that were only recorded aren't here, so nobody can fill the list.
    function list() external view returns (Rpc[] memory out) {
        out = new Rpc[](_active.length);
        for (uint256 i; i < out.length; ++i) {
            out[i] = _rpcs[_active[i]];
        }
    }

    /// @notice One entry, in use or not. Its id is keccak256(abi.encode(provider, url)).
    function get(bytes32 id) external view returns (Rpc memory) {
        return _rpcs[id];
    }

    /// @notice Number of different active providers, leaving out one entry.
    function providersWithout(bytes32 id) public view returns (uint256 count) {
        uint256 n = _active.length;
        bytes32[] memory seen = new bytes32[](n);
        for (uint256 i; i < n; ++i) {
            if (_active[i] == id) continue;
            bytes32 p = keccak256(bytes(_rpcs[_active[i]].provider));
            bool found;
            for (uint256 k; k < count && !found; ++k) {
                found = seen[k] == p;
            }
            if (!found) seen[count++] = p;
        }
    }

    function _store(string memory provider, string memory url) private returns (bytes32 id) {
        bytes memory u = bytes(url);
        if (bytes(provider).length == 0 || bytes(provider).length > 32 || u.length < 12 || u.length > 128) {
            revert BadRpc();
        }
        if (bytes8(u) != "https://") revert BadRpc();
        id = keccak256(abi.encode(provider, url));
        if (bytes(_rpcs[id].url).length == 0) {
            _rpcs[id] = Rpc(provider, url, false);
        }
    }
}
