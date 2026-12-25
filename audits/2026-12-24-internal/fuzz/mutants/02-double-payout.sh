# SvmBridgeHub.payOut doesn't remember that a return was paid.
# Should break: nothing_delivered_or_paid_twice
sed -i '/^        r.paid = true;/d' SvmBridgeHub.sol
