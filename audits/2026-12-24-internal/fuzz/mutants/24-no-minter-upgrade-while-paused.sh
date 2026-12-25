# Liveness: BNB's contracts can't be repaired while paused.
# Should break: live_minter_upgrade
sed -i 's/^        if (target != address(this) \&\& target != address(vault)) revert BadTarget();/        if (paused) revert IsPaused();\n&/' BridgeMinter.sol
