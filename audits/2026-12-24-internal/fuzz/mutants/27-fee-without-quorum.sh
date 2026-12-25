# The messenger fee moves although too few validators reported.
# Should break: fees_add_up
sed -i 's/total >= REPORT_QUORUM \&\& //' SvmBridgeFees.sol
