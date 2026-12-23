# A pause on SteemVM doesn't cancel limit raises that are waiting.
# Should break: raises_wait_48_hours
sed -i '/custody.cancelRaises();/d' SvmBridgeHub.sol
