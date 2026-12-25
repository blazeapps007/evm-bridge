# BNB lets 7500 unpause at once, without the 48 hours or 9000.
# Should break: thresholds_hold
sed -i 's/block.timestamp >= pausedAt + unpauseDelay$/true/' BridgeMinter.sol
