# Liveness: the hub gives a new validator set a nonce the minter won't take.
# Should break: live_set_update
sed -i 's/_store(_sets\[activeHash\].nonce + 1, ops, stakes)/_store(_sets[activeHash].nonce + 2, ops, stakes)/' SvmBridgeSets.sol
