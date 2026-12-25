# A pause on BNB doesn't delete a waiting validator set that fewer than 90% signed.
# Should break: waits_hold
sed -i '/if (nextSet.level < 3) delete nextSet;/d' BridgeMinter.sol
