# Anyone can send a payout.
# Should break: strangers_change_nothing
sed -i '/msg.sender != r.to/d' SvmBridgeHub.sol
