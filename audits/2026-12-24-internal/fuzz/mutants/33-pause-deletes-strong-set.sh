# A pause also deletes a set that 90% signed, so a thief can keep out the owners' new keys.
# Should break: waits_hold
sed -i 's/if (nextSet.level < 3) delete nextSet;/delete nextSet;/' BridgeMinter.sol
