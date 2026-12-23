# Custody doesn't burn a wrapped token that leaves SteemVM.
# Should break: wrapped_plus_transit_equals_locked
sed -i '/WrappedToken(tokenOf\[asset\]).burn(from, amount);/d' SvmBridgeCustody.sol
