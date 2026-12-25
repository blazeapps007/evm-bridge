# Custody no longer checks that enough gas is left for a payout, so a caller can make a good one fail.
# Should break: payouts_arrive_or_wait
sed -i '/revert NotEnoughGas();/d' SvmBridgeCustody.sol
