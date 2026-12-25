# A pause on SteemVM doesn't cancel limit raises that are waiting.
# Should break: waits_hold
sed -i '/custody.cancelRaises();/d' SvmBridgeHub.sol
