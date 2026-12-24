# Mythril: verdicts

Run on the runtime code of the real build (0.8.28, via_ir, optimizer runs 1, cancun): BridgeProxy, BridgeVault, SvmBridgeFees, SvmBridgeRpcs, WrappedToken
and SvmBridgeCustody, two transactions deep, 300 seconds each. Every run used all its time, so this is a partial search. The hub, BridgeMinter,
SvmBridgeTokens, SvmBridgeSets and SvmBridgeVotes were not run (7.9 to 22 KB, too large for that time). Without chain data, Mythril
takes all storage and the proxy's immutables as unknown or zero. 95 results, none a problem; `mythril-map.txt` gives the source line of each.

| Kind | Results | Verdict | Reason |
|---|---|---|---|
| Integer arithmetic | 64 | False positive | `calldatasize - 4`, which the compiler writes at the start of every function |
| Integer arithmetic | 10 | False positive | `msg.sender != hub` and the like: the optimizer compares two addresses by subtracting them |
| Integer arithmetic | 7 | False positive | The selector comparison in BridgeProxy, rounding a string length up to 32 (SvmBridgeRpcs), and OpenZeppelin's unchecked sums in ERC20 and Nonces, each checked just before or bounded by the total supply |
| Delegatecall to user-supplied address | 1 | False positive | BridgeProxy runs the code in its ERC-1967 slot. Only `upgradeCode` writes it (proof: `check_strangersCantChangeTheCode_*`) |
| External call to user-supplied address | 3 | Accepted | BridgeVault.lock/release: the token of a listed asset, controller only. SvmBridgeCustody.claim: the caller names where its own money goes |
| Multiple calls in one transaction | 1 | Accepted | BridgeVault.lock reads its balance before and after |
| State access after external call | 3 | False positive | The reentrancy lock being released |
| Transaction order dependence, unprotected Ether withdrawal | 2 | False positive | SvmBridgeCustody.claim pays only `unclaimed[msg.sender]`, set to zero before the call (proofs: `check_claim`, `check_refusedThenClaimed`, `check_claimCantBeReentered`) |
| Predictable environment variable | 4 | Accepted | Waits of hours or days compared with `block.timestamp`, and the permit deadline |
