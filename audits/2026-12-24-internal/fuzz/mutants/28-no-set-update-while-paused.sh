# Liveness: stolen keys can't be replaced while the bridge is paused.
# Should break: live_set_update
sed -i 's/function startSetUpdate() external live {/function startSetUpdate() external live notPaused {/' SvmBridgeHub.sol
