| ID | Detector | Where | Verdict | Reason |
|---|---|---|---|---|
| 0 | arbitrary-send-erc20 | SvmBridgeCustody.sol#L101-L126 | False positive | `from` is `msg.sender` of SvmBridgeHub.bridgeOut; only the controller can call lock |
| 1 | arbitrary-send-erc20 | BridgeVault.sol#L37-L42 | False positive | `from` is `msg.sender` of BridgeMinter.returnTokens; only the controller can call lock |
| 2 | arbitrary-send-eth | SvmBridgeCustody.sol#L245-L248 | Accepted | only release and payFee reach it, both controller only; release is bounded by balance and daily limit, payFee by `fees` |
| 3 | incorrect-equality | SvmBridgeSets.sol#L158-L163 | False positive | compares a hash and an enum with zero, no balance |
| 4 | incorrect-equality | SvmBridgeHub.sol#L442-L447 | False positive | compares a relayer status, no balance |
| 5 | incorrect-equality | SvmBridgeSets.sol#L167-L196 | False positive | zero stake or zero key check, no balance |
| 6 | reentrancy-no-eth | BridgeMinter.sol#L555-L569 | False positive | external call is the vault or token the bridge itself created, or a listed token's decimals(); constructor or 75% vote only |
| 7 | reentrancy-no-eth | SvmBridgeTokens.sol#L200-L223 | False positive | calls custody and the wrapped token created here; listing is guarded by its caller, a validator vote |
| 8 | reentrancy-no-eth | SvmBridgeHub.sol#L402-L423 | False positive | calls custody and tokens, both fixed bridge contracts that call nothing outside; validators only |
| 9 | uninitialized-local | lib/Apportion.sol#L44 | False positive | starts at zero on purpose |
| 10 | uninitialized-local | BridgeMinter.sol#L636 | False positive | starts at zero on purpose |
| 11 | uninitialized-local | SvmBridgeSets.sol#L84 | False positive | starts at zero on purpose |
| 12 | uninitialized-local | lib/Apportion.sol#L54 | False positive | starts at zero on purpose |
| 13 | uninitialized-local | SvmBridgeSets.sol#L83 | False positive | starts at zero on purpose |
| 14 | uninitialized-local | SvmBridgeRpcs.sol#L67 | False positive | starts at zero on purpose |
| 15 | uninitialized-local | SvmBridgeSets.sol#L263 | False positive | starts at zero on purpose |
| 16 | uninitialized-local | lib/Apportion.sol#L28 | False positive | starts at zero on purpose |
| 17 | uninitialized-local | BridgeMinter.sol#L654 | False positive | starts at zero on purpose |
| 18 | uninitialized-local | BridgeMinter.sol#L637 | False positive | starts at zero on purpose |
| 19 | uninitialized-local | BridgeMinter.sol#L653 | False positive | starts at zero on purpose |
| 20 | unused-return | SvmBridgeTokens.sol#L95-L103 | False positive | the missing values aren't needed there |
| 21 | unused-return | SvmBridgeHub.sol#L577-L580 | False positive | the missing values aren't needed there |
| 22 | unused-return | SvmBridgeSets.sol#L167-L196 | Accepted | `nextKey` ignored: only the first 500 bonded validators are read. SteemVM has far fewer (I-3) |
| 23 | missing-zero-check | BridgeMinter.sol#L167 | Accepted | deployment parameter; a zero start validator set or home chain address is visible at once and nothing is locked yet |
| 24 | missing-zero-check | SvmBridgeCustody.sol#L73 | Accepted | deployment parameter |
| 25 | missing-zero-check | SvmBridgeCustody.sol#L72 | Accepted | deployment parameter |
| 26 | missing-zero-check | SvmBridgeTokens.sol#L71 | Accepted | deployment parameter |
| 27 | missing-zero-check | BridgeMinter.sol#L168 | Accepted | deployment parameter |
| 28 | missing-zero-check | SvmBridgeCustody.sol#L201 | Accepted | setController can only be called by governance; zero would stop the hub until governance sets it again |
| 29 | missing-zero-check | SvmBridgeTokens.sol#L68 | Accepted | deployment parameter |
| 30 | calls-loop | BridgeMinter.sol#L555-L569 | Accepted | constructor |
| 31 | calls-loop | SvmBridgeTokens.sol#L184-L198 | Accepted | constructor |
| 32 | calls-loop | SvmBridgeHub.sol#L583-L585 | Accepted | batch sized by the caller, callee is a bridge contract |
| 33 | calls-loop | SvmBridgeSets.sol#L167-L196 | Accepted | one staking call for each member, at most 500 |
| 34 | calls-loop | SvmBridgeHub.sol#L583-L585 | Accepted | batch sized by the caller, callee is a bridge contract |
| 35 | calls-loop | SvmBridgeHub.sol#L402-L423 | Accepted | batch sized by the caller, callee is a bridge contract |
| 36 | calls-loop | SvmBridgeHub.sol#L583-L585 | Accepted | batch sized by the caller, callee is a bridge contract |
| 37 | calls-loop | SvmBridgeHub.sol#L589-L606 | Accepted | batch sized by the caller, callee is a bridge contract |
| 38 | calls-loop | SvmBridgeSets.sol#L167-L196 | Accepted | one staking call for each member, at most 500 |
| 39 | calls-loop | BridgeMinter.sol#L199-L213 | Accepted | one call for each listed token; list grows by 75% vote |
| 40 | calls-loop | BridgeMinter.sol#L352-L372 | Accepted | one call for each listed wrapped token in a migration; list grows by 75% vote |
| 41 | calls-loop | BridgeMinter.sol#L494-L520 | Accepted | view |
| 42 | calls-loop | SvmBridgeHub.sol#L368-L382 | Accepted | batch sized by the caller, callee is a bridge contract |
| 43 | calls-loop | SvmBridgeSets.sol#L167-L196 | Accepted | one staking call for each member, at most 500 |
| 44 | calls-loop | BridgeMinter.sol#L555-L569 | Accepted | constructor |
| 45 | calls-loop | SvmBridgeHub.sol#L589-L606 | Accepted | batch sized by the caller, callee is a bridge contract |
| 46 | calls-loop | SvmBridgeHub.sol#L615-L624 | Accepted | batch sized by the caller, callee is a bridge contract |
| 47 | calls-loop | SvmBridgeTokens.sol#L67-L89 | Accepted | constructor |
| 48 | calls-loop | BridgeMinter.sol#L494-L520 | Accepted | view |
| 49 | calls-loop | SvmBridgeSets.sol#L167-L196 | Accepted | one staking call for each member, at most 500 |
| 50 | calls-loop | SvmBridgeHub.sol#L589-L606 | Accepted | batch sized by the caller, callee is a bridge contract |
| 51 | calls-loop | SvmBridgeHub.sol#L589-L606 | Accepted | batch sized by the caller, callee is a bridge contract |
| 52 | calls-loop | SvmBridgeHub.sol#L583-L585 | Accepted | batch sized by the caller, callee is a bridge contract |
| 53 | calls-loop | SvmBridgeHub.sol#L402-L423 | Accepted | batch sized by the caller, callee is a bridge contract |
| 54 | calls-loop | SvmBridgeTokens.sol#L200-L223 | Accepted | batch sized by the caller, callee is a bridge contract |
| 55 | reentrancy-benign | SvmBridgeHub.sol#L427-L436 | False positive | reward comes after the state change that matters (`voted`, `applied`), callee is SvmBridgeSets |
| 56 | reentrancy-benign | SvmBridgeHub.sol#L213-L226 | Accepted | the token's transferFrom runs before the withdrawal is written; nonReentrant; the id comes from the counter after the call |
| 57 | reentrancy-benign | SvmBridgeHub.sol#L402-L423 | False positive | callees are bridge contracts |
| 58 | reentrancy-benign | BridgeMinter.sol#L555-L569 | False positive | callees are the vault and the token |
| 59 | reentrancy-benign | SvmBridgeTokens.sol#L200-L223 | False positive | callees are custody and the new wrapped token |
| 60 | reentrancy-events | BridgeMinter.sol#L352-L372 | False positive | only the order of events; callees are bridge contracts |
| 61 | reentrancy-events | SvmBridgeHub.sol#L314-L356 | False positive | only the order of events; callees are bridge contracts |
| 62 | reentrancy-events | SvmBridgeTokens.sol#L200-L223 | False positive | only the order of events; callees are bridge contracts |
| 63 | reentrancy-events | SvmBridgeHub.sol#L402-L423 | False positive | only the order of events; callees are bridge contracts |
| 64 | reentrancy-events | SvmBridgeHub.sol#L285-L311 | False positive | only the order of events; callees are bridge contracts |
| 65 | reentrancy-events | SvmBridgeHub.sol#L250-L255 | False positive | only the order of events; callees are bridge contracts |
| 66 | reentrancy-events | BridgeMinter.sol#L555-L569 | False positive | only the order of events; callees are bridge contracts |
| 67 | timestamp | SvmBridgeSets.sol#L167-L196 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 68 | timestamp | SvmBridgeSets.sol#L118-L121 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 69 | timestamp | SvmBridgeHub.sol#L453-L467 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 70 | timestamp | SvmBridgeSets.sol#L203-L208 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 71 | timestamp | SvmBridgeHub.sol#L661-L665 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 72 | timestamp | SvmBridgeHub.sol#L628-L651 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 73 | timestamp | SvmBridgeHub.sol#L572-L575 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 74 | timestamp | SvmBridgeHub.sol#L285-L311 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 75 | timestamp | SvmBridgeSets.sol#L233-L241 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 76 | timestamp | BridgeMinter.sol#L352-L372 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 77 | timestamp | SvmBridgeHub.sol#L442-L447 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 78 | timestamp | SvmBridgeCustody.sol#L211-L214 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 79 | timestamp | BridgeMinter.sol#L416-L434 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 80 | timestamp | SvmBridgeSets.sol#L81-L92 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 81 | timestamp | SvmBridgeHub.sol#L669-L676 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 82 | timestamp | SvmBridgeSets.sol#L158-L163 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 83 | timestamp | SvmBridgeCustody.sol#L216-L219 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 84 | timestamp | SvmBridgeHub.sol#L314-L356 | Accepted | block time against a wait of hours or days; a proposer can move it by seconds |
| 85 | timestamp | SvmBridgeSets.sol#L250-L258 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 86 | timestamp | SvmBridgeSets.sol#L210-L231 | False positive | flagged because the value comes from a call that also reads the time; no time comparison of its own |
| 87 | assembly | SvmBridgeSets.sol#L167-L196 | Accepted | `mstore(array, n)` only shortens arrays that were allocated longer; checked by hand |
| 88 | costly-loop | SvmBridgeHub.sol#L687-L691 | Accepted | rewardPool is written once for each paid relayer in the batch |
| 89 | costly-loop | SvmBridgeHub.sol#L402-L423 | Accepted | counter written in a loop the caller sizes |
| 90 | cyclomatic-complexity | SvmBridgeHub.sol#L314-L356 | Accepted | style: a list of action kinds |
| 91 | cyclomatic-complexity | SvmBridgeHub.sol#L628-L651 | Accepted | style: a list of action kinds |
| 92 | cyclomatic-complexity | lib/Apportion.sol#L12-L60 | Accepted | style; checked by exhaustive and fuzz tests instead |
| 93 | low-level-calls | SvmBridgeCustody.sol#L245-L248 | Accepted | plain transfer of native STEEM; the result is checked, reentrancy guard on every path |
| 94 | missing-inheritance | SvmBridgeSets.sol#L11-L274 | Accepted | style |
| 95 | too-many-digits | SvmBridgeTokens.sol#L171-L176 | Accepted | style: bytecode constants |
| 96 | cache-array-length | SvmBridgeCustody.sol#L191 | Accepted | gas only; the list grows by validator vote |
