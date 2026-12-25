# Should break: fees_add_up. For a rule that came with the fixes (L-19)
sed -i '/if (hourFee != 0 \&\& middle > 2 \* hourFee)/d' SvmBridgeFees.sol
