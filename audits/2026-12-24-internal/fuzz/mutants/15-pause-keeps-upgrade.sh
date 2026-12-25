# A pause on BNB doesn't delete a waiting upgrade.
# Should break: upgrades_wait_and_change_nothing_else
sed -i '/BridgeTypes.PAUSE, address(0), 0, set/,/paused = true/{/delete nextUpgrade;/d}' BridgeMinter.sol
