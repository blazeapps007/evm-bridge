# BNB runs new code at once, without the 48 hours.
# Should break: upgrades_wait_and_change_nothing_else
sed -i 's/uint64 readyAt = uint64(block.timestamp + upgradeDelay);/uint64 readyAt = uint64(block.timestamp);/' BridgeMinter.sol
