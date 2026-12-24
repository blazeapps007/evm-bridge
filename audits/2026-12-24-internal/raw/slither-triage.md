| # | Detector | Impact | Where | Verdict | Reason |
|---|---|---|---|---|---|
| 0 | arbitrary-send-erc20 | High | BridgeVault.sol:40-45 BridgeVault.lock | False positive | `from` is always `msg.sender` of BridgeMinter.depositTokens; only the minter can call lock |
| 1 | arbitrary-send-erc20 | High | SvmBridgeCustody.sol:113-143 SvmBridgeCustody.lock | False positive | `from` is always `msg.sender` of SvmBridgeHub.bridgeOut; only the hub can call lock |
| 2 | incorrect-equality | Medium | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | False positive | "no stake" is meant exactly; stake comes from the staking precompile, not from a balance |
| 3 | incorrect-equality | Medium | SvmBridgeSets.sol:164-169 SvmBridgeSets.updateNeeded | False positive | compares a hash with zero |
| 4 | incorrect-equality | Medium | SvmBridgeVotes.sol:125-136 SvmBridgeVotes.pass | False positive | compares the kind of a vote |
| 5 | incorrect-equality | Medium | SvmBridgeFees.sol:195-214 SvmBridgeFees._middle | False positive | zero means "never reported" |
| 6 | incorrect-equality | Medium | SvmBridgeVotes.sol:125-136 SvmBridgeVotes.pass | False positive | compares the kind of a vote |
| 7 | reentrancy-no-eth | Medium | SvmBridgeHub.sol:357-370 SvmBridgeHub.confirmDeliveries | False positive | callees are the bridge's own sets and fee book, which call nothing else; `w.delivered` is written before the credit |
| 8 | reentrancy-no-eth | Medium | BridgeMinter.sol:600-614 BridgeMinter._addToken | False positive | callee is the bridge's own vault, which creates a token of fixed code; signatures and nonce are used up first, and addToken is nonReentrant |
| 9 | reentrancy-no-eth | Medium | SvmBridgeTokens.sol:273-297 SvmBridgeTokens._list | False positive | callee is the wrapped token created one line above; `listed` and `_pairs` stop a second listing |
| 10 | reentrancy-no-eth | Medium | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | False positive | `a.carried` is set in votes before tokens and custody are called; both call no foreign contract here |
| 11 | reentrancy-no-eth | Medium | SvmBridgeTokens.sol:90-112 SvmBridgeTokens.init | False positive | inside the proxy's constructor; callees are custody and new wrapped tokens |
| 12 | uninitialized-local | Medium | lib/Apportion.sol:44-44 weights.best | False positive | starts at zero on purpose |
| 13 | uninitialized-local | Medium | BridgeMinter.sol:687-687 _verify.weight | False positive | starts at zero on purpose |
| 14 | uninitialized-local | Medium | SvmBridgeFees.sol:198-198 _middle.n | False positive | starts at zero on purpose |
| 15 | uninitialized-local | Medium | SvmBridgeFees.sol:160-160 claimable.weight | False positive | starts at zero on purpose |
| 16 | uninitialized-local | Medium | SvmBridgeSets.sol:90-90 start.registered | False positive | starts at zero on purpose |
| 17 | uninitialized-local | Medium | lib/Apportion.sol:54-54 weights.donor | False positive | starts at zero on purpose |
| 18 | uninitialized-local | Medium | SvmBridgeSets.sol:89-89 start.total | False positive | starts at zero on purpose |
| 19 | uninitialized-local | Medium | SvmBridgeRpcs.sol:95-95 providersWithout.found | False positive | starts at zero on purpose |
| 20 | uninitialized-local | Medium | SvmBridgeFees.sol:209-209 _middle.below | False positive | starts at zero on purpose |
| 21 | uninitialized-local | Medium | SvmBridgeSets.sol:274-274 _parse.out | False positive | starts at zero on purpose |
| 22 | uninitialized-local | Medium | lib/Apportion.sol:28-28 weights.total | False positive | starts at zero on purpose |
| 23 | uninitialized-local | Medium | BridgeMinter.sol:705-705 _checkSet.prev | False positive | starts at zero on purpose |
| 24 | uninitialized-local | Medium | BridgeMinter.sol:688-688 _verify.next | False positive | starts at zero on purpose |
| 25 | uninitialized-local | Medium | BridgeMinter.sol:704-704 _checkSet.sum | False positive | starts at zero on purpose |
| 26 | unused-return | Medium | SvmBridgeVotes.sol:103-114 SvmBridgeVotes.propose | False positive | the set hash isn't needed there |
| 27 | unused-return | Medium | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | `nextKey` ignored: at most 500 bonded validators are read. Known from the first audit (I-3); SteemVM has 13 |
| 28 | unused-return | Medium | SvmBridgeTokens.sol:122-130 SvmBridgeTokens.describe | False positive | the set hash isn't needed there |
| 29 | unused-return | Medium | SvmBridgeHub.sol:525-528 SvmBridgeHub._isMember | False positive | the set hash isn't needed there |
| 30 | missing-zero-check | Low | SvmBridgeCustody.sol:80-80 init.gov_ | Accepted | deployment parameter; without it only the way out by chain upgrade is missing |
| 31 | missing-zero-check | Low | SvmBridgeTokens.sol:91-91 init.hub_ | Accepted | deployment parameter; hub.init checks tokens.hub() |
| 32 | missing-zero-check | Low | SvmBridgeCustody.sol:79-79 init.controller_ | Accepted | deployment parameter; hub.init checks custody.controller() |
| 33 | missing-zero-check | Low | SvmBridgeTokens.sol:94-94 init.remoteVault_ | Accepted | deployment parameter; a wrong one gives wrong predicted token addresses, visible at once |
| 34 | missing-zero-check | Low | SvmBridgeRpcs.sol:30-30 init.hub_ | Accepted | deployment parameter; hub.init checks rpcs.hub() |
| 35 | missing-zero-check | Low | BridgeProxy.sol:28-28 constructor.gov | Accepted | zero on purpose on BNB: mayUpgrade refuses the zero address |
| 36 | missing-zero-check | Low | SvmBridgeVotes.sol:81-81 init.hub_ | Accepted | deployment parameter; hub.init checks votes.hub() |
| 37 | missing-zero-check | Low | SvmBridgeCustody.sol:236-236 setController.next | Accepted | gov only (chain upgrade); zero would stop the hub until gov sets it again |
| 38 | missing-zero-check | Low | SvmBridgeSets.sol:56-56 init.hub_ | Accepted | deployment parameter; hub.init checks sets.hub() |
| 39 | calls-loop | Low | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | one staking call for each member of the active set |
| 40 | calls-loop | Low | BridgeMinter.sol:600-614 BridgeMinter._addToken | Accepted | deployment only: 3 tokens |
| 41 | calls-loop | Low | BridgeMinter.sol:537-565 BridgeMinter.snapshot | Accepted | view; at most 50 tokens (MAX_TOKENS) |
| 42 | calls-loop | Low | SvmBridgeHub.sol:531-533 SvmBridgeHub._count | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 43 | calls-loop | Low | SvmBridgeHub.sol:537-554 SvmBridgeHub._vote | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 44 | calls-loop | Low | BridgeMinter.sol:537-565 BridgeMinter.snapshot | Accepted | view; at most 50 tokens (MAX_TOKENS) |
| 45 | calls-loop | Low | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 46 | calls-loop | Low | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 47 | calls-loop | Low | SvmBridgeTokens.sol:90-112 SvmBridgeTokens.init | Accepted | deployment only |
| 48 | calls-loop | Low | SvmBridgeTokens.sol:273-297 SvmBridgeTokens._list | Accepted | one token per listing |
| 49 | calls-loop | Low | SvmBridgeTokens.sol:197-209 SvmBridgeTokens.priceNow | Accepted | view `listed()`: at most 50 tokens at 200,000 gas each. In a transfer it is one call |
| 50 | calls-loop | Low | SvmBridgeHub.sol:340-354 SvmBridgeHub.confirmReturns | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 51 | calls-loop | Low | SvmBridgeHub.sol:537-554 SvmBridgeHub._vote | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 52 | calls-loop | Low | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 53 | calls-loop | Low | SvmBridgeTokens.sol:257-271 SvmBridgeTokens._describe | Accepted | one call per description |
| 54 | calls-loop | Low | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | one staking call for each member of the active set |
| 55 | calls-loop | Low | SvmBridgeHub.sol:537-554 SvmBridgeHub._vote | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 56 | calls-loop | Low | SvmBridgeHub.sol:563-572 SvmBridgeHub._sign | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 57 | calls-loop | Low | SvmBridgeHub.sol:531-533 SvmBridgeHub._count | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 58 | calls-loop | Low | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | one staking call for each member of the active set |
| 59 | calls-loop | Low | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 60 | calls-loop | Low | BridgeMinter.sol:600-614 BridgeMinter._addToken | Accepted | one call per listing |
| 61 | calls-loop | Low | SvmBridgeHub.sol:357-370 SvmBridgeHub.confirmDeliveries | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 62 | calls-loop | Low | SvmBridgeHub.sol:531-533 SvmBridgeHub._count | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 63 | calls-loop | Low | SvmBridgeHub.sol:537-554 SvmBridgeHub._vote | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 64 | calls-loop | Low | SvmBridgeHub.sol:531-533 SvmBridgeHub._count | Accepted | the caller chooses the length of the batch; the callee is a contract of the bridge |
| 65 | calls-loop | Low | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | one staking call for each member of the active set |
| 66 | reentrancy-benign | Low | SvmBridgeHub.sol:204-219 SvmBridgeHub.bridgeOut | False positive | the id comes from the call itself, so the record can only be written after it; the hub is nonReentrant |
| 67 | reentrancy-benign | Low | BridgeMinter.sol:600-614 BridgeMinter._addToken | False positive | as 8 |
| 68 | reentrancy-benign | Low | SvmBridgeHub.sol:288-328 SvmBridgeHub.applyVote | False positive | votes.take marks the vote as used before anything else happens |
| 69 | reentrancy-benign | Low | SvmBridgeTokens.sol:273-297 SvmBridgeTokens._list | False positive | as 9 |
| 70 | reentrancy-events | Low | BridgeMinter.sol:382-388 BridgeMinter.applyUpgrade | False positive | only the order of events; callees are contracts of the bridge |
| 71 | reentrancy-events | Low | SvmBridgeHub.sol:373-389 SvmBridgeHub.confirmActions | False positive | only the order of events; callees are contracts of the bridge |
| 72 | reentrancy-events | Low | SvmBridgeHub.sol:576-583 SvmBridgeHub._startRemoval | False positive | only the order of events; callees are contracts of the bridge |
| 73 | reentrancy-events | Low | SvmBridgeHub.sol:420-432 SvmBridgeHub.registerMessenger | False positive | only the order of events; callees are contracts of the bridge |
| 74 | reentrancy-events | Low | BridgeMinter.sol:600-614 BridgeMinter._addToken | False positive | only the order of events; callees are contracts of the bridge |
| 75 | reentrancy-events | Low | SvmBridgeHub.sol:288-328 SvmBridgeHub.applyVote | False positive | only the order of events; callees are contracts of the bridge |
| 76 | reentrancy-events | Low | SvmBridgeTokens.sol:90-112 SvmBridgeTokens.init | False positive | only the order of events; callees are contracts of the bridge |
| 77 | reentrancy-events | Low | SvmBridgeHub.sol:357-370 SvmBridgeHub.confirmDeliveries | False positive | only the order of events; callees are contracts of the bridge |
| 78 | reentrancy-events | Low | BridgeMinter.sol:195-219 BridgeMinter.init | False positive | only the order of events; callees are contracts of the bridge |
| 79 | reentrancy-events | Low | SvmBridgeHub.sol:288-328 SvmBridgeHub.applyVote | False positive | only the order of events; callees are contracts of the bridge |
| 80 | reentrancy-events | Low | SvmBridgeHub.sol:271-285 SvmBridgeHub.signAction | False positive | only the order of events; callees are contracts of the bridge |
| 81 | reentrancy-events | Low | SvmBridgeTokens.sol:273-297 SvmBridgeTokens._list | False positive | only the order of events; callees are contracts of the bridge |
| 82 | timestamp | Low | SvmBridgeVotes.sol:200-204 SvmBridgeVotes.isOpen | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 83 | timestamp | Low | BridgeMinter.sol:453-473 BridgeMinter.unpause | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 84 | timestamp | Low | SvmBridgeHub.sol:288-328 SvmBridgeHub.applyVote | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 85 | timestamp | Low | SvmBridgeSets.sol:87-98 SvmBridgeSets.start | False positive | loop counter and stake, no time |
| 86 | timestamp | Low | SvmBridgeVotes.sol:223-232 SvmBridgeVotes._counts | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 87 | timestamp | Low | BridgeMinter.sol:537-565 BridgeMinter.snapshot | False positive | loop counter, no time |
| 88 | timestamp | Low | BridgeMinter.sol:391-398 BridgeMinter.applySetting | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 89 | timestamp | Low | SvmBridgeSets.sol:124-127 SvmBridgeSets.lastChange | False positive | takes the later of two stored times, no comparison with now |
| 90 | timestamp | Low | SvmBridgeVotes.sol:249-254 SvmBridgeVotes._spend | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 91 | timestamp | Low | SvmBridgeTokens.sol:197-209 SvmBridgeTokens.priceNow | Accepted | a price is used for a day; the proposer of a SteemVM block can move that by seconds |
| 92 | timestamp | Low | SvmBridgeVotes.sol:139-160 SvmBridgeVotes.take | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 93 | timestamp | Low | SvmBridgeVotes.sol:217-220 SvmBridgeVotes._late | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 94 | timestamp | Low | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | False positive | loop counter, no time |
| 95 | timestamp | Low | SvmBridgeCustody.sol:251-254 SvmBridgeCustody.dailyLimitOf | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 96 | timestamp | Low | SvmBridgeSets.sol:261-269 SvmBridgeSets._differs | False positive | loop counter and weights, no time |
| 97 | timestamp | Low | BridgeMinter.sol:654-677 BridgeMinter._action | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 98 | timestamp | Low | BridgeMinter.sol:363-379 BridgeMinter.queueUpgrade | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 99 | timestamp | Low | SvmBridgeVotes.sol:125-136 SvmBridgeVotes.pass | False positive | kind of a vote, no time |
| 100 | timestamp | Low | BridgeMinter.sol:300-306 BridgeMinter.applySet | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 101 | timestamp | Low | BridgeMinter.sol:332-357 BridgeMinter.queueSetting | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 102 | timestamp | Low | SvmBridgeVotes.sol:208-211 SvmBridgeVotes._action | False positive | vote number, no time |
| 103 | timestamp | Low | SvmBridgeFees.sol:195-214 SvmBridgeFees._middle | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 104 | timestamp | Low | SvmBridgeVotes.sol:263-311 SvmBridgeVotes._check | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 105 | timestamp | Low | SvmBridgeSets.sol:244-252 SvmBridgeSets._store | False positive | loop counter, no time |
| 106 | timestamp | Low | SvmBridgeSets.sol:164-169 SvmBridgeSets.updateNeeded | False positive | hash against zero, no time |
| 107 | timestamp | Low | SvmBridgeCustody.sol:246-249 SvmBridgeCustody.capOf | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 108 | timestamp | Low | SvmBridgeHub.sol:410-415 SvmBridgeHub.startSetUpdate | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 109 | timestamp | Low | SvmBridgeSets.sol:221-242 SvmBridgeSets._build | False positive | loop counter, no time |
| 110 | timestamp | Low | BridgeMinter.sol:382-388 BridgeMinter.applyUpgrade | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 111 | timestamp | Low | SvmBridgeVotes.sol:103-114 SvmBridgeVotes.propose | False positive | vote number; the time is in isOpen |
| 112 | timestamp | Low | SvmBridgeVotes.sol:193-197 SvmBridgeVotes.toSign | Accepted | a wait or lifetime of hours or days; a block proposer can move the time by seconds |
| 113 | timestamp | Low | SvmBridgeSets.sol:214-219 SvmBridgeSets._signerOf | False positive | addresses, no time |
| 114 | assembly | Informational | SvmBridgeSets.sol:173-207 SvmBridgeSets.stakesNow | Accepted | `mstore(array, n)` only shortens arrays that were allocated longer; checked by hand: n <= vals.length + current.length |
| 115 | assembly | Informational | SvmBridgeCustody.sol:281-285 SvmBridgeCustody._send | Accepted | a plain call that ignores the answer, so a long answer costs nothing; the result is checked by all three callers; Halmos: check_claim, check_payFee, check_releaseSteem |
| 116 | cyclomatic-complexity | Informational | lib/Apportion.sol:12-60 Apportion.weights | Accepted | style; covered by the vectors and the exhaustive tests of the first audit |
| 117 | cyclomatic-complexity | Informational | SvmBridgeVotes.sol:263-311 SvmBridgeVotes._check | Accepted | style: one branch per kind of vote |
| 118 | cyclomatic-complexity | Informational | SvmBridgeHub.sol:288-328 SvmBridgeHub.applyVote | Accepted | style: one branch per kind of vote |
| 119 | low-level-calls | Informational | BridgeProxy.sol:47-51 BridgeProxy.acceptsCode | False positive | on purpose: `next` may be anything, and the length and value of the answer are checked. An answer that is too long only costs the caller gas |
| 120 | low-level-calls | Informational | SvmBridgeTokens.sol:197-209 SvmBridgeTokens.priceNow | False positive | on purpose: the price may be missing. Gas is capped, and result, length and age are checked |
| 121 | missing-inheritance | Informational | SvmBridgeSets.sol:12-285 SvmBridgeSets | Accepted | style: IActiveWeight is a small view of SvmBridgeSets |
| 122 | too-many-digits | Informational | SvmBridgeTokens.sol:244-249 SvmBridgeTokens.wrappedAt | False positive | compiler-made creation code |
| 123 | cache-array-length | Optimization | SvmBridgeCustody.sol:226-226 cancelRaises.i < _assets.length | Accepted | gas only; at most 50 assets |
