# Any later set takes the place of the one that waits, whatever its weight.
# Should break: sets_in_step
sed -i 's/if (level <= old.level \&\& (level < 3 || next.nonce <= old.nonce)) revert AlreadyQueued();//' BridgeMinter.sol
