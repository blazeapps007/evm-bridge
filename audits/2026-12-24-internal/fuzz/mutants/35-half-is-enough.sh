# Half of the weight can replace the validator set.
# Should break: thresholds_hold
sed -i 's/SLOW_SET_THRESHOLD = 6_667/SLOW_SET_THRESHOLD = 5_000/' lib/BridgeTypes.sol
