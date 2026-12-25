# A pause on BNB doesn't delete a waiting validator set.
# Should break: waits_hold
sed -i '/BridgeTypes.PAUSE, address(0), 0, set/,/paused = true/{/delete nextSet;/d}' BridgeMinter.sol
