# Should break: live_hub_upgrade
sed -i 's/if (raise \&\& IHubState(hub).paused()) revert IsPaused();/if ((raise || kind == BridgeTypes.UPGRADE_LOCAL) \&\& IHubState(hub).paused()) revert IsPaused();/' SvmBridgeVotes.sol
