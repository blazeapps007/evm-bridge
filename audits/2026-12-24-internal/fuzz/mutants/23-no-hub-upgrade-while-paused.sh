# Liveness: SteemVM's contracts can't be repaired while paused.
# Should break: live_hub_upgrade
sed -i 's/if (_isRaise(kind, target, value) \&\&/if ((_isRaise(kind, target, value) || kind == BridgeTypes.UPGRADE_LOCAL) \&\&/' SvmBridgeVotes.sol
