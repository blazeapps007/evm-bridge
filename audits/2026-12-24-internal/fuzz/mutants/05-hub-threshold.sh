# The hub accepts 7000 instead of 7500 for confirmations and votes.
# Should break: thresholds_hold
sed -i 's/THRESHOLD = 7_500/THRESHOLD = 7_000/' lib/BridgeTypes.sol
