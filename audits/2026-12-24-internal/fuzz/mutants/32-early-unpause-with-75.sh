# Should break: thresholds_hold. For a rule that came with the fixes (L-23)
sed -i 's/paused \&\& block.timestamp >= pausedAt + unpauseDelay$/block.timestamp >= pausedAt + unpauseDelay/' BridgeMinter.sol
