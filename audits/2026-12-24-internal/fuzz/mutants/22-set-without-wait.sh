# BNB takes a new validator set at once, without the 6 hours.
# Should break: waits_hold
sed -i 's/uint64 readyAt = uint64(block.timestamp + wait)/uint64 readyAt = uint64(block.timestamp)/' BridgeMinter.sol
