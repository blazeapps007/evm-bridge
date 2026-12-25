# Liveness: a payout is refused 24 hours after the return is final.
# Should break: live_payout
sed -i 's/^        if (r.paid) revert AlreadyDone();/&\n        if (block.timestamp > r.finalizedAt + 24 hours) revert TooEarly();/' SvmBridgeHub.sol
