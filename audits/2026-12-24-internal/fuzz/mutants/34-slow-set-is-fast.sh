# A set that only two thirds signed waits 6 hours instead of 28 days.
# Should break: waits_hold
sed -i '/if (level == 1 && wait < BridgeTypes.slowSetWait())/d' BridgeMinter.sol
