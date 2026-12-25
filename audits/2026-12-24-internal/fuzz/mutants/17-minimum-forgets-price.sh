# The dollar minimum is worked out but not used.
# Should break: minimum_holds
sed -i '/if (worth > least) least = worth;/d' SvmBridgeTokens.sol
