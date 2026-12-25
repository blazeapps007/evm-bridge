# BNB takes a validator set however old it is.
# Should break: waits_hold
sed -i '/_checkAge(next.nonce, ACTION_LIFETIME);/d' BridgeMinter.sol
