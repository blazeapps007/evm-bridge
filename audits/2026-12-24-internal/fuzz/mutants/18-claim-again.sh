# A recipient can claim the same STEEM again.
# Should break: payouts_arrive_or_wait, balances_cover_locked_fees_unclaimed
sed -i '/unclaimed\[msg.sender\] = 0;/d' SvmBridgeCustody.sol
