# Aderyn 0.6.8: verdicts

88 detectors, 20 kinds of results (5 "High", 15 "Low"). None is a problem. `aderyn.md` lists every place. Aderyn was retired by its makers in
November 2026; the last tag was built from the public source. Nothing below was missed by the Slither triage except where "new" is written.

| Id | Results | Verdict | Reason |
|---|---|---|---|
| H-1 encodePacked collision | 1 | False positive | SvmBridgeTokens 247 joins a fixed creation code with `abi.encode(...)`. That is exactly the CREATE2 formula; no two inputs give the same bytes |
| H-2 locks Ether | 3 | False positive | BridgeProxy hands all value to the code. SvmBridgeHub.requestWithdrawal passes `msg.value` to the custody. SvmBridgeCustody pays out in assembly (`_send`) |
| H-3 state change after external call | 27 | False positive | The calls go to the bridge's own contracts, the staking and price precompiles or a wrapped token made by the bridge, none of which calls back. Calls that can reach foreign code (home tokens, STEEM payouts) are made with `nonReentrant` and after the state changes |
| H-4 storage array passed as memory | 1 | False positive | SvmBridgeSets 104 only compares (`_differs` is a view) |
| H-5 unsafe cast | 2 | False positive | SvmBridgeCustody 201 and 217 cast a time (now plus a delay) to uint64 |
| L-1 SSTORE in a loop | 12 | Accepted | Gas only; the loops are bounded (see Slither) |
| L-2 ecrecover malleability | 1 | False positive | BridgeTypes.recover refuses high `s` in the line before, and address zero in the line after |
| L-3 empty block | 1 | Accepted | Upgradable.onUpgrade is a hook for later versions |
| L-4, L-5 literals | 9 + 14 | Accepted | Style |
| L-6 shadowing | 22 | False positive | New. Members of the `Snapshot` and `Config` structs with the same name as state variables. Members of a struct shadow nothing |
| L-7 nonReentrant is not first | 11 | False positive | New. The modifiers before it (`live`, `onlyMessenger`, `onlyController`) only read the contract's own state |
| L-8 PUSH0 | 16 | Accepted | New. `evm_version` is cancun; both chains run it, and the test network's deployments show it |
| L-9 revert in a loop | 12 | Accepted | Signature and set checks must stop everything. In confirmReturns/confirmDeliveries an unknown entry stops only that validator's own batch |
| L-10 state change without event | 9 | Accepted | New. SvmBridgeCustody.addFees, BridgeVault.lock/release and SvmBridgeVotes.pass/take/carry are called by the hub or minter, which emit the event. confirmSetUpdate: SvmBridgeSets emits SetActivated at the last confirmation. Describing an RPC address emits nothing, but it has no effect until a vote, which does |
| L-11 no zero check | 8 | Accepted | Set once in the proxy's constructor; SvmBridgeHub.init refuses parts that don't point at each other |
| L-12 unchecked return | 5 | Accepted | `_known` is called for its revert; `_sign` returns whether it was new; `_describe` and `_list` return ids that aren't needed |
| L-13 uninitialised local | 6 | False positive | Counters that start at zero |
| L-14 wide pragma | 13 | Accepted | foundry.toml fixes 0.8.28 |
| L-15 unused constant | 1 | False positive | PRICE_GAS is used in the price call (line 204) |
