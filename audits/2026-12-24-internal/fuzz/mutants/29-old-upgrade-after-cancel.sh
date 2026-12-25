# On SteemVM the vote for the code in use doesn't stop an older upgrade.
# Should break: settings_change_only_by_vote
sed -i 's/return number >= _latest\[_group(a.kind, a.target, a.value)\];/return a.kind == BridgeTypes.UPGRADE_LOCAL || number >= _latest[_group(a.kind, a.target, a.value)];/' SvmBridgeVotes.sol
