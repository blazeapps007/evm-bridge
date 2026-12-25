# The validators' share of the bridge fee also goes to the messenger.
# Should break: fees_add_up
sed -i 's/bridgeFee - toTreasury - toValidators/bridgeFee - toTreasury/' SvmBridgeFees.sol
