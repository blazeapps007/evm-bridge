# Liveness: a set needs 75% again, so a quarter that is gone locks the bridge.
# Should break: live_set_update
sed -i 's/SLOW_SET_THRESHOLD = 6_667/SLOW_SET_THRESHOLD = 7_500/' lib/BridgeTypes.sol
