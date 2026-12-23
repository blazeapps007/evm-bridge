# The minter counts one signer's weight as often as its signature is repeated.
# Should break: thresholds_hold
sed -i 's/sig.index < next || //' BridgeMinter.sol
