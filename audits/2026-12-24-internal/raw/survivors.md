# Changes the first pass did not notice

Made by `scripts/survivors.py`.

| No. | Where | Code | Changed to | Verdict |
|---|---|---|---|---|
| 17 | BridgeMinter.sol:343 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 27 | BridgeMinter.sol:372 | `<=` | `<` | missing test, now there: `test_upgradeFromTheSecondOfThePause` |
| 40 | BridgeMinter.sol:442 | `<=` | `<` | missing test, now there: `test_pauseThatWasLiftedBeforeItArrived` |
| 51 | BridgeMinter.sol:574 | `>=` | `>` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 52 | BridgeMinter.sol:575 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 68 | BridgeMinter.sol:618 | `>=` | `>` | missing test, now there: `test_tokenLimitOnBNB` |
| 126 | BridgeMinter.sol:618 | `\|\|` | `&&` | missing test, now there: `test_newTokenLimitsOneByOne` |
| 127 | BridgeMinter.sol:618 | `\|\|` | `&&` | missing test, now there: `test_newTokenLimitsOneByOne` |
| 191 | BridgeMinter.sol:442 | `if (nonce <= lifted) revert StaleNonce();` | (taken out) | missing test, now there: `test_pauseThatWasLiftedBeforeItArrived` |
| 208 | BridgeMinter.sol:618 | `if (_assetIds.length >= BridgeTypes.MAX_TOKENS \|\| a.cap > BridgeTypes.MAX_AMOU` | (taken out) | missing test, now there: `test_newTokenLimitsOneByOne` |
| 210 | BridgeMinter.sol:622 | `!a.home` | `true` | equivalent: marks address zero as known; STEEM, the only token with it, can't be listed twice |
| 213 | BridgeMinter.sol:629 | `_messengerIndex[messenger] == 0` | `true` | missing test, now there: `test_messengerListedOnce` |
| 220 | BridgeMinter.sol:649 | `kind == BridgeTypes.REMOVE_MESSENGER` | `false` | missing test, now there: `test_oldApprovalAfterARemoval` |
| 237 | BridgeMinter.sol:266 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 241 | BridgeMinter.sol:315 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 266 | BridgeMinter.sol:303 | `delete nextSet;` | (taken out) | missing test, now there: `test_twoSetsInARow` |
| 276 | BridgeMinter.sol:385 | `delete nextUpgrade;` | (taken out) | missing test, now there: `test_upgradeAppliedOnce` |
| 295 | BridgeMinter.sol:471 | `lifted = pauseNonce;` | (taken out) | missing test, now there: `test_pauseThatWasLiftedBeforeItArrived` |
| 304 | BridgeMinter.sol:546 | `s.nextSet = nextSet;` | (taken out) | missing test, now there: `test_snapshotShowsTheWaitingSet` |
| 306 | BridgeMinter.sol:548 | `s.pausedAt = pausedAt;` | (taken out) | missing test, now there: `test_snapshotShowsTheLastPause` |
| 307 | BridgeMinter.sol:549 | `s.lastPause = lastPause();` | (taken out) | missing test, now there: `test_snapshotShowsTheLastPause` |
| 344 | BridgeMinter.sol:641 | `1` | `(1 + 1)` | missing test, now there: `test_reopenOnBNB` |
| 357 | BridgeProxy.sol:38 | `if (!acceptsCode(next)) revert BadCode();` | (taken out) | missing test, now there: `test_proxyRefusesOtherCode` |
| 358 | BridgeProxy.sol:48 | `next.code.length == 0` | `false` | second protection: an address without code can't answer with 32 bytes |
| 375 | BridgeVault.sol:30 | `if (controller_ == address(0)) revert BadController();` | (taken out) | missing test, now there: `test_firstSettings` |
| 379 | BridgeVault.sol:40 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 381 | BridgeVault.sol:47 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 408 | SvmBridgeCustody.sol:155 | `<` | `<=` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 429 | SvmBridgeCustody.sol:271 | `\|\|` | `&&` | missing test, now there: `test_firstSettings` |
| 438 | SvmBridgeCustody.sol:155 | `+` | `-` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 439 | SvmBridgeCustody.sol:155 | `/` | `*` | missing test, now there: `test_payoutFitsTheOraclesGas` |
| 440 | SvmBridgeCustody.sol:155 | `+` | `-` | missing test, now there: `test_H1_payerCantMakeTheRecipientGiveUp` |
| 452 | SvmBridgeCustody.sol:125 | `kind != AssetKind.Wrapped` | `true` | missing test, now there: `test_wrappedTokensAreNeverLocked` |
| 460 | SvmBridgeCustody.sol:140 | `bridgeFee != 0` | `true` | equivalent: an event or a mint of zero more |
| 466 | SvmBridgeCustody.sol:155 | `if (gasleft() < PAYOUT_GAS + PAYOUT_GAS / 32 + 60_000) revert NotEnoughGas();` | (taken out) | missing test, now there: `test_H1_payerCantMakeTheRecipientGiveUp` |
| 491 | SvmBridgeCustody.sol:171 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 538 | SvmBridgeCustody.sol:37 | `100_000` | `(100_000) + 1` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 539 | SvmBridgeCustody.sol:37 | `100_000` | `(100_000) - 1` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 540 | SvmBridgeCustody.sol:155 | `32` | `(32 + 1)` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 541 | SvmBridgeCustody.sol:155 | `60_000` | `(60_000 + 1)` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 545 | SvmBridgeFees.sol:63 | `>` | `>=` | missing test, now there: `test_firstSettings` |
| 546 | SvmBridgeFees.sol:63 | `>` | `>=` | missing test, now there: `test_firstSettings` |
| 551 | SvmBridgeFees.sol:96 | `>` | `>=` | missing test, now there: `test_largestReport` |
| 552 | SvmBridgeFees.sol:100 | `>=` | `>` | missing test, now there: `test_reportsFrom6700` |
| 558 | SvmBridgeFees.sol:162 | `==` | `!=` | missing test, now there: `test_claimableByWeight` |
| 561 | SvmBridgeFees.sol:182 | `<` | `<=` | equivalent: splits less than 10,000 of the smallest unit a little earlier |
| 565 | SvmBridgeFees.sol:201 | `>` | `>=` | missing test, now there: `test_oldReportsDontCount` |
| 567 | SvmBridgeFees.sol:203 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 568 | SvmBridgeFees.sol:210 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 574 | SvmBridgeFees.sol:201 | `\|\|` | `&&` | missing test, now there: `test_oldReportsDontCount` |
| 612 | SvmBridgeFees.sol:162 | `s.operators[i] == account` | `true` | missing test, now there: `test_claimableByWeight` |
| 613 | SvmBridgeFees.sol:173 | `amount == 0` | `false` | equivalent: an event or a mint of zero more |
| 615 | SvmBridgeFees.sol:182 | `pool < BridgeTypes.TOTAL_WEIGHT` | `false` | equivalent: splits less than 10,000 of the smallest unit a little earlier |
| 654 | SvmBridgeFees.sol:28 | `1 days` | `(1 days) + 1` | missing test, now there: `test_oldReportsDontCount` |
| 655 | SvmBridgeFees.sol:28 | `1 days` | `(1 days) - 1` | missing test, now there: `test_oldReportsDontCount` |
| 656 | SvmBridgeFees.sol:29 | `6_700` | `(6_700) + 1` | missing test, now there: `test_reportsFrom6700` |
| 657 | SvmBridgeFees.sol:29 | `6_700` | `(6_700) - 1` | missing test, now there: `test_reportsFrom6700` |
| 746 | SvmBridgeHub.sol:587 | `<=` | `<` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 749 | SvmBridgeHub.sol:182 | `\|\|` | `&&` | missing test, now there: `test_partOfAnotherHubIsRefused` |
| 750 | SvmBridgeHub.sol:182 | `\|\|` | `&&` | missing test, now there: `test_partOfAnotherHubIsRefused` |
| 751 | SvmBridgeHub.sol:182 | `\|\|` | `&&` | missing test, now there: `test_partOfAnotherHubIsRefused` |
| 752 | SvmBridgeHub.sol:183 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 753 | SvmBridgeHub.sol:183 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 754 | SvmBridgeHub.sol:183 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 755 | SvmBridgeHub.sol:184 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 756 | SvmBridgeHub.sol:184 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 757 | SvmBridgeHub.sol:185 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 758 | SvmBridgeHub.sol:185 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 759 | SvmBridgeHub.sol:185 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 760 | SvmBridgeHub.sol:186 | `\|\|` | `&&` | missing test, now there: `test_everyWrongPartIsRefused` |
| 777 | SvmBridgeHub.sol:425 | `&&` | `\|\|` | equivalent: the open vote is never zero again after the first request |
| 846 | SvmBridgeHub.sol:323 | `code != proxy.currentCode()` | `true` | equivalent: runs the code in use again, whose onUpgrade does nothing |
| 848 | SvmBridgeHub.sol:341 | `if (!_isMember(msg.sender)) revert NotValidator();` | (taken out) | second protection: the caller or the next function checks the membership too |
| 854 | SvmBridgeHub.sol:358 | `if (!_isMember(msg.sender)) revert NotValidator();` | (taken out) | second protection: the caller or the next function checks the membership too |
| 858 | SvmBridgeHub.sol:364 | `!_confirm(keccak256(abi.encode("delivery", f)))` | `false` | missing test, now there: `test_deliveryNeeds7500` |
| 860 | SvmBridgeHub.sol:374 | `if (!_isMember(msg.sender)) revert NotValidator();` | (taken out) | second protection: the caller or the next function checks the membership too |
| 863 | SvmBridgeHub.sol:378 | `!_confirm(keccak256(abi.encode("action", f)))` | `false` | missing test, now there: `test_carriedActionNeeds7500` |
| 891 | SvmBridgeHub.sol:545 | `!stale` | `true` | equivalent: the count is done again in full anyway |
| 893 | SvmBridgeHub.sol:547 | `stale` | `true` | equivalent: the count is done again in full anyway |
| 897 | SvmBridgeHub.sol:552 | `t.reachedAt == 0` | `true` | missing test, now there: `test_readyTimeStays` |
| 898 | SvmBridgeHub.sol:557 | `if (!_isMember(msg.sender)) revert NotValidator();` | (taken out) | second protection: the caller or the next function checks the membership too |
| 910 | SvmBridgeHub.sol:209 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 913 | SvmBridgeHub.sol:221 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 916 | SvmBridgeHub.sol:233 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 932 | SvmBridgeHub.sol:449 | `nonReentrant` | (taken out) | second protection: the numbers are changed before the call goes out, and custody or the token has its own lock |
| 1009 | SvmBridgeRpcs.sol:58 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1017 | SvmBridgeRpcs.sol:96 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1033 | SvmBridgeRpcs.sol:34 | `if (_rpcs[id].active) revert BadRpc();` | (taken out) | missing test, now there: `test_sameRpcTwiceAtTheStart` |
| 1049 | SvmBridgeRpcs.sol:110 | `bytes(_rpcs[id].url).length == 0` | `true` | missing test, now there: `test_describeAnActiveRpc` |
| 1084 | SvmBridgeSets.sol:126 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1094 | SvmBridgeSets.sol:188 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1098 | SvmBridgeSets.sol:197 | `<=` | `<` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1105 | SvmBridgeSets.sol:235 | `<` | `<=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1111 | SvmBridgeSets.sol:266 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1165 | SvmBridgeSets.sol:191 | `found` | `false` | equivalent: only saves a second look: a member that is not jailed is skipped later |
| 1175 | SvmBridgeSets.sol:262 | `signers.length != _sets[activeHash].signers.length` | `false` | missing test, now there: `test_smallMemberLeaves` |
| 1208 | SvmBridgeSets.sol:189 | `found = ops[k] == current[i];` | (taken out) | equivalent: only saves a second look: a member that is not jailed is skipped later |
| 1224 | SvmBridgeSets.sol:175 | `false` | `true` | can't be seen with the stand-ins: how the staking precompile pages its answer |
| 1225 | SvmBridgeSets.sol:175 | `false` | `true` | can't be seen with the stand-ins: how the staking precompile pages its answer |
| 1236 | SvmBridgeSets.sol:175 | `500` | `(500 + 1)` | can't be seen with the stand-ins: how the staking precompile pages its answer |
| 1268 | SvmBridgeTokens.sol:192 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1269 | SvmBridgeTokens.sol:199 | `<` | `<=` | missing test, now there: `test_priceNameWith32Letters` |
| 1273 | SvmBridgeTokens.sol:207 | `>` | `>=` | missing test, now there: `test_largestPriceAndFirstRate` |
| 1306 | SvmBridgeTokens.sol:187 | `\|\|` | `&&` | second protection: without a price or a minimum the next lines give the same result; a rate of zero needs an odd first setting |
| 1307 | SvmBridgeTokens.sol:187 | `\|\|` | `&&` | second protection: without a price or a minimum the next lines give the same result; a rate of zero needs an odd first setting |
| 1329 | SvmBridgeTokens.sol:99 | `if (rules.length != first.length) revert BadToken();` | (taken out) | missing test, now there: `test_oneRulePerToken` |
| 1339 | SvmBridgeTokens.sol:187 | `minUsd == 0 \|\| p.feed == 0 \|\| p.rate == 0` | `false` | second protection: without a price or a minimum the next lines give the same result; a rate of zero needs an odd first setting |
| 1406 | SvmBridgeTokens.sol:52 | `200_000` | `(200_000) + 1` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 1407 | SvmBridgeTokens.sol:52 | `200_000` | `(200_000) - 1` | can't be seen with the stand-ins: one unit of gas more or less, or a larger margin |
| 1410 | SvmBridgeTokens.sol:199 | `32` | `(32 + 1)` | missing test, now there: `test_priceNameWith32Letters` |
| 1415 | SvmBridgeTokens.sol:293 | `1e18` | `(1e18 + 1)` | missing test, now there: `test_largestPriceAndFirstRate` |
| 1420 | SvmBridgeVotes.sol:111 | `==` | `!=` | missing test, now there: `test_H2_open_unpauseForBnbOnlyCountsAsAProposal` |
| 1433 | SvmBridgeVotes.sol:168 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1442 | SvmBridgeVotes.sol:225 | `>` | `>=` | missing test, now there: `test_liftedPauseTakesNoSignatures` |
| 1448 | SvmBridgeVotes.sol:231 | `>=` | `>` | missing test, now there: `test_signAfterItIsInEffect` |
| 1451 | SvmBridgeVotes.sol:238 | `==` | `!=` | missing test, now there: `test_joiningAndLeavingShareAGroup` |
| 1457 | SvmBridgeVotes.sol:250 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1467 | SvmBridgeVotes.sol:271 | `<=` | `<` | missing test, now there: `test_nothingLeftToLift` |
| 1472 | SvmBridgeVotes.sol:274 | `>` | `>=` | missing test, now there: `test_minimumUpToTheDailyLimit` |
| 1492 | SvmBridgeVotes.sol:294 | `>` | `>=` | missing test, now there: `test_minimumInDollarsEdges` |
| 1498 | SvmBridgeVotes.sol:301 | `>` | `>=` | missing test, now there: `test_priceRateEdges` |
| 1501 | SvmBridgeVotes.sol:303 | `>` | `>=` | missing test, now there: `test_M7_open_otherWaitingVotesSurviveAPause` |
| 1511 | SvmBridgeVotes.sol:111 | `&&` | `\|\|` | missing test, now there: `test_H2_open_unpauseForBnbOnlyCountsAsAProposal` |
| 1532 | SvmBridgeVotes.sol:271 | `\|\|` | `&&` | missing test, now there: `test_nothingLeftToLift` |
| 1568 | SvmBridgeVotes.sol:127 | `a.passedAt != 0` | `false` | missing test, now there: `test_lateSignatureOnAPause` |
| 1572 | SvmBridgeVotes.sol:132 | `a.kind == BridgeTypes.UNPAUSE` | `false` | missing test, now there: `test_liftedPauseTakesNoSignatures` |
| 1584 | SvmBridgeVotes.sol:168 | `number > _latest[group]` | `false` | missing test, now there: `test_confirmedInTheOtherOrder` |
| 1585 | SvmBridgeVotes.sol:168 | `number > _latest[group]` | `true` | missing test, now there: `test_confirmedInTheOtherOrder` |
| 1592 | SvmBridgeVotes.sol:225 | `a.kind == BridgeTypes.PAUSE` | `false` | missing test, now there: `test_liftedPauseTakesNoSignatures` |
| 1598 | SvmBridgeVotes.sol:236 | `kind == BridgeTypes.REMOVE_MESSENGER` | `false` | missing test, now there: `test_joiningAndLeavingShareAGroup` |
| 1602 | SvmBridgeVotes.sol:238 | `kind == BridgeTypes.UPGRADE_REMOTE` | `false` | missing test, now there: `test_newerRemoteUpgradeEndsTheOlder` |
| 1603 | SvmBridgeVotes.sol:238 | `kind == BridgeTypes.UPGRADE_REMOTE` | `true` | missing test, now there: `test_joiningAndLeavingShareAGroup` |
| 1648 | SvmBridgeVotes.sol:306 | `kind == BridgeTypes.ADD_RPC \|\| kind == BridgeTypes.REMOVE_RPC` | `true` | missing test, now there: `test_onlyKnownKindsCanBeProposed` |
| 1663 | SvmBridgeVotes.sol:133 | `lifted = a.value;` | (taken out) | missing test, now there: `test_liftedPauseTakesNoSignatures` |
| 1674 | SvmBridgeVotes.sol:127 | `false` | `true` | missing test, now there: `test_lateSignatureOnAPause` |
| 1687 | SvmBridgeVotes.sol:37 | `1 days` | `(1 days) - 1` | missing test, now there: `test_pauseVoteLastsADay` |
| 1691 | SvmBridgeVotes.sol:39 | `1_000e18` | `(1_000e18) - 1` | missing test, now there: `test_minimumInDollarsEdges` |
| 1714 | lib/Apportion.sol:19 | `>` | `>=` | equivalent: both sides are equal at that point, or the loop looks at one empty entry more |
| 1724 | lib/Apportion.sol:56 | `>` | `>=` | noticed by the existing tests in the second pass |
| 1735 | lib/Apportion.sol:14 | `if (n == 0) revert NoStake();` | (taken out) | second protection: an empty set fails a moment later (no active members, or division by zero) |
| 1736 | lib/Apportion.sol:32 | `if (total == 0) revert NoStake();` | (taken out) | second protection: an empty set fails a moment later (no active members, or division by zero) |
| 1741 | lib/Apportion.sol:56 | `out[k] > out[donor]` | `false` | noticed by the existing tests in the second pass |
| 1742 | lib/Apportion.sol:56 | `out[k] > out[donor]` | `true` | noticed by the existing tests in the second pass |
| 1758 | lib/Apportion.sol:38 | `10_000` | `(10_000 + 1)` | noticed by the existing tests in the second pass |
| 1759 | lib/BridgeTypes.sol:129 | `>` | `>=` | noticed by the existing tests in the second pass |
| 1779 | lib/BridgeTypes.sol:129 | `0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0` | `0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A1` | noticed by the existing tests in the second pass |
