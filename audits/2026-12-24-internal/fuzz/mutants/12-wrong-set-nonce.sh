# Liveness: the hub gives a new validator set a number the minter won't take.
# Should break: live_set_update
sed -i 's/_store(uint32(_sets\[activeHash\].nonce) + 1, ops, stakes)/_store(uint32(_sets[activeHash].nonce) + 2, ops, stakes)/' SvmBridgeSets.sol
