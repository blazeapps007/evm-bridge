# On SteemVM a pause doesn't end an upgrade proposed before it.
# Should break: upgrades_wait_and_change_nothing_else
sed -i 's/bool ends = a.kind == BridgeTypes.UPGRADE_LOCAL || /bool ends = /' SvmBridgeVotes.sol
