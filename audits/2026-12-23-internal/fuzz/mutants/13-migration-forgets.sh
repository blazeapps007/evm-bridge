# The replacement minter doesn't look at what the old one delivered.
# Should break: nothing_delivered_or_paid_twice
sed -i 's/ || (previous != address(0) \&\& BridgeMinter(previous).delivered(id))//' BridgeMinter.sol
