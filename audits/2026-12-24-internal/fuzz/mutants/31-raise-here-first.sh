# Should break: waits_hold. For a rule that came with the fixes (L-20)
sed -i 's/if (raise \&\& !a.carried \&\& /if (false \&\& /' SvmBridgeVotes.sol
