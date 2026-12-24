#!/usr/bin/env python3
"""Prepares the copy of the repository in /w for mutate.py. Run once inside the container.
1. No via_ir and no optimizer. `newMinter` in test/Base.t.sol is split up, because it's "stack too deep" without via_ir.
2. /w keeps the tests as they are ("slow": a mutant is compiled into every test).
3. /f gets a faster copy: tests take types from frozen/ (the unchanged source) and deploy the mutated contracts from
   src/ through vm.getCode. So a mutant recompiles only what depends on it. Whatever survives there is run again in /w."""
import os, re, shutil
W = '/w/contracts/evm-bridge'; F = '/f/contracts/evm-bridge'
def close(b, i):
    d = 0
    for k in range(i, len(b)):
        d += (b[k] == '(') - (b[k] == ')')
        if d == 0: return k
def edit(p, f):
    s = open(p).read().replace('\r\n', '\n'); open(p, 'w').write(f(s))
def split(s):
    a = s.index('        address code = address(new BridgeMinter());\n        address vaultCode'); z = s.index('    /// @dev Raise, unpause, upgrade, set update.')
    return s[:a] + '''        _code = address(new BridgeMinter());
        bytes memory data = _early(from, set, hub_, custody_, chain, first, wait);
        v = _v;
        m = BridgeMinter(proxy(_code, address(0), address(0), data));
        assertEq(address(m), _at);
    }

    address private _code;
    address private _at;
    BridgeVault private _v;

    function _early(address from, T.ValidatorSet memory set, address hub_, address custody_, uint64 chain, T.Token[] memory first, uint256[4] memory wait) private returns (bytes memory) {
        address vaultCode = address(new BridgeVault());
        _at = vm.computeCreateAddress(from, vm.getNonce(from) + 1);
        _v = BridgeVault(proxy(vaultCode, _at, address(0), abi.encodeCall(BridgeVault.init, (_at))));
        return _data(set, hub_, custody_, chain, first, wait);
    }

    function _data(T.ValidatorSet memory set, address hub_, address custody_, uint64 chain, T.Token[] memory first, uint256[4] memory wait) private view returns (bytes memory) {
        return abi.encodeCall(BridgeMinter.init, (set, _v, hub_, custody_, chain, first, wait));
    }

''' + s[z:]
def conf(s):
    s = re.sub(r'(?m)^via_ir = true', 'via_ir = false', s)
    s = re.sub(r'(?m)^optimizer = true.*', 'optimizer = false\ncode_size_limit = 200000', s)
    s = re.sub(r'(?m)^extra_output.*\n', '', s)
    return s.replace('runs = 256', 'runs = 24').replace('runs = 32', 'runs = 3').replace('depth = 60', 'depth = 40')
MK = '''
    /// Deploys a contract from src/, not the copy the tests are compiled with.
    function mk(string memory n, bytes memory args) internal returns (address a) {
        bytes memory c = abi.encodePacked(vm.getCode(string.concat("src/", n, ".sol:", n)), args);
        assembly {
            a := create(0, add(c, 32), mload(c))
            if iszero(a) {
                returndatacopy(0, 0, returndatasize())
                revert(0, returndatasize())
            }
        }
    }
'''
def fast(s):
    s = re.sub(r'(\.\./)src/', r'\1frozen/', s)
    s = re.sub(r'new (SvmBridge\w+|BridgeMinter|BridgeVault)\(\)', r'\1(mk("\1", ""))', s)
    while (m := re.search(r'new (BridgeProxy|WrappedToken)\(', s)):
        z = close(s, m.end() - 1); wrap = 'BridgeProxy(payable(mk("BridgeProxy", abi.encode(%s))))' if m.group(1) == 'BridgeProxy' else 'WrappedToken(mk("WrappedToken", abi.encode(%s)))'
        s = s[:m.start()] + wrap % s[m.end():z] + s[z+1:]
    return re.sub(r'(contract \w+ is Test \{\n)', lambda m: m.group(1) + MK, s) if 'mk(' in s else s
def tests(d): return [os.path.join(r, f) for r, _, fs in os.walk(d + '/test') for f in fs]
if __name__ == '__main__':
    shutil.rmtree(W + '/out', ignore_errors=True); shutil.rmtree(W + '/cache', ignore_errors=True)
    os.remove(W + '/test/audit/Halmos.t.sol') # only for Halmos
    edit(W + '/foundry.toml', conf)
    if '_early(' not in open(W + '/test/Base.t.sol').read(): edit(W + '/test/Base.t.sol', split)
    shutil.rmtree('/f', ignore_errors=True); shutil.copytree('/w', '/f')
    shutil.copytree(F + '/src', F + '/frozen')
    for p in tests(F): edit(p, fast)
