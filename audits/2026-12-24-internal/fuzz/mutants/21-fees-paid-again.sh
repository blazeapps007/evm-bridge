# Fees that were paid out stay owed.
# Should break: fees_add_up
sed -i '/owed\[account\]\[asset\] = 0;/d' SvmBridgeFees.sol
