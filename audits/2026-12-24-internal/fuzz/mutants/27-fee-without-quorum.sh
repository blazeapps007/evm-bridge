# Should break: fees_add_up
sed -i '/if (total < REPORT_QUORUM) return;/d' SvmBridgeFees.sol
