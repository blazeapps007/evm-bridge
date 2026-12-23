# Rewards are credited to relayers without taking them from the pool.
# Should break: fees_add_up
sed -i '/^        rewardPool -= amount;/d' SvmBridgeHub.sol
