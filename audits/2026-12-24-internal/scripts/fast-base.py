"""Without the optimizer and via_ir, test/Base.t.sol has one function with too many local variables. This moves two of them to
storage in the copy. No contract and no test logic changes."""
import sys
p=sys.argv[1]; s=open(p).read()
a='        address code = address(new BridgeMinter());\n        address vaultCode = address(new BridgeVault());\n'
assert a in s
s=s.replace(a,'        _mc = address(new BridgeMinter());\n        _vc = address(new BridgeVault());\n')
i=s.index('_vc = address'); s=s[:i]+s[i:].replace('proxy(vaultCode,','proxy(_vc,',1).replace('                code,\n','                _mc,\n',1)
s=s.replace('    /// @dev `from` must be the account that creates','    address _mc;\n    address _vc;\n\n    /// @dev `from` must be the account that creates',1)
open(p,'w').write(s)
