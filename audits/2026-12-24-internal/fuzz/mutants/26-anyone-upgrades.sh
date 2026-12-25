# Anyone can replace the code behind a proxy.
# Should break: strangers_change_nothing
sed -i '/if (!mayUpgrade(msg.sender)) revert NotUpgrader();/d' BridgeProxy.sol
