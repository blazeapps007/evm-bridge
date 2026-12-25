# BridgeMinter.deliver no longer checks whether an id was delivered.
# Should break: nothing_delivered_or_paid_twice
sed -i '/if (delivered(id)) revert AlreadyDelivered/d' BridgeMinter.sol
