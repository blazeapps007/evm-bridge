| ID | Where | Change | Verdict | Killed by, or reason |
|---|---|---|---|---|
| 272 | BridgeMinter.sol:89 | `256` to `256 + 1` | Missing test | `test_nonceWindowIsExactly256` |
| 273 | BridgeMinter.sol:89 | `256` to `256 - 1` | Missing test | `test_nonceWindowIsExactly256` |
| 82 | BridgeMinter.sol:183 | `\|\|` to `&&` | Missing test | `test_replacementTakesNoListOrSet` |
| 129 | BridgeMinter.sol:183 | `if (first.length != 0 \|\| set.signers.length != 0) revert BadTarget()` to `(removed)` | Missing test | `test_replacementTakesNoListOrSet` |
| 188 | BridgeMinter.sol:186 | `_checkSet(set);` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 190 | BridgeMinter.sol:188 | `setBlock = uint64(block.number);` to `(removed)` | Missing test | `test_startBlockAndSnapshotFlags` |
| 168 | BridgeMinter.sol:221 | `nonReentrant` to `(removed)` | Missing test | `test_tokenCantReenter` |
| 169 | BridgeMinter.sol:234 | `nonReentrant` to `(removed)` | Missing test | `test_tokenCantReenter` |
| 171 | BridgeMinter.sol:256 | `nonReentrant` to `(removed)` | Second protection | state is written first and the vault has its own guard |
| 137 | BridgeMinter.sol:261 | `if (!a.home && WrappedToken(a.token).totalSupply() + amount > a.cap) r` to `(removed)` | Missing test | `test_mintStopsAtTheCap` |
| 140 | BridgeMinter.sol:278 | `if (next.nonce != setNonce + 1) revert StaleNonce();` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 205 | BridgeMinter.sol:279 | `_checkSet(next);` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 207 | BridgeMinter.sol:281 | `setNonce = next.nonce;` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 208 | BridgeMinter.sol:282 | `setBlock = uint64(block.number);` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 209 | BridgeMinter.sol:283 | `setCarrier = msg.sender;` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 174 | BridgeMinter.sol:295 | `nonReentrant` to `(removed)` | Second protection | state is written first and the vault has its own guard |
| 85 | BridgeMinter.sol:319 | `\|\|` to `&&` | Missing test | `test_onlySettingsInQueueSetting` |
| 165 | BridgeMinter.sol:319 | `revert BadKind();` to `(removed)` | Missing test | `test_onlySettingsInQueueSetting` |
| 15 | BridgeMinter.sol:322 | `>` to `>=` | Equivalent | asset 4294967295 is never listed, so the call is refused either way |
| 142 | BridgeMinter.sol:322 | `if (uint160(target) > type(uint32).max) revert BadAsset();` to `(removed)` | Missing test | `test_unknownAsset` |
| 17 | BridgeMinter.sol:325 | `>` to `>=` | Missing test | `test_sameValueIsNoRaise` |
| 86 | BridgeMinter.sol:325 | `&&` to `\|\|` | Missing test | `test_extraSignaturesAreIgnored` |
| 19 | BridgeMinter.sol:326 | `>` to `>=` | Missing test | `test_sameValueIsNoRaise` |
| 89 | BridgeMinter.sol:343 | `\|\|` to `&&` | Missing test | `test_migrateNeedsAnotherContract` |
| 143 | BridgeMinter.sol:343 | `if (newMinter.code.length == 0 \|\| newMinter == address(this)) revert` to `(removed)` | Missing test | `test_migrateNeedsAnotherContract` |
| 217 | BridgeMinter.sol:356 | `delete queued[nonce];` to `(removed)` | Missing test | `test_appliedOnlyOnce` |
| 224 | BridgeMinter.sol:392 | `_action(nonce, BridgeTypes.REMOVE_RELAYER, relayer, 0, set, sigs, Brid` to `(removed)` | Missing test | `test_removeRelayerNeedsSignatures` |
| 225 | BridgeMinter.sol:396 | `_relayers[at - 1] = last;` to `(removed)` | Missing test | `test_removingFromTheMiddleKeepsTheOthers` |
| 226 | BridgeMinter.sol:397 | `_relayerIndex[last] = at;` to `(removed)` | Missing test | `test_removingFromTheMiddleKeepsTheOthers` |
| 147 | BridgeMinter.sol:420 | `if (!paused) revert NotPaused();` to `(removed)` | Missing test | `test_unpauseOnlyWhenPaused` |
| 121 | BridgeMinter.sol:488 | `+` to `-` | Missing test | `test_paging` |
| 238 | BridgeMinter.sol:500 | `s.setBlock = setBlock;` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 239 | BridgeMinter.sol:501 | `s.setCarrier = setCarrier;` to `(removed)` | Missing test | `test_setNumbersFollowEachOther` |
| 241 | BridgeMinter.sol:503 | `s.paused = paused;` to `(removed)` | Missing test | `test_startBlockAndSnapshotFlags` |
| 242 | BridgeMinter.sol:504 | `s.migratedTo = migratedTo;` to `(removed)` | Missing test | `test_startBlockAndSnapshotFlags` |
| 243 | BridgeMinter.sol:505 | `s.previous = previous;` to `(removed)` | Missing test | `test_startBlockAndSnapshotFlags` |
| 39 | BridgeMinter.sol:529 | `>=` to `>` | Equivalent | an empty page either way |
| 40 | BridgeMinter.sol:530 | `<` to `<=` | Equivalent | both sides are equal then |
| 122 | BridgeMinter.sol:530 | `-` to `+` | Missing test | `test_pageEndsWithTheList` |
| 148 | BridgeMinter.sol:535 | `if (a.token == address(0)) revert BadAsset();` to `(removed)` | Missing test | `test_unknownAsset` |
| 95 | BridgeMinter.sol:544 | `\|\|` to `&&` | Missing test | `test_zeroNeverCounts` |
| 152 | BridgeMinter.sol:556 | `if (assets[asset].token != address(0)) revert BadAsset();` to `(removed)` | Missing test | `test_addTokenChecksOnBNB` |
| 154 | BridgeMinter.sol:562 | `if (t.chainId != svmChainId) revert BadAsset();` to `(removed)` | Missing test | `test_addTokenChecksOnBNB` |
| 271 | BridgeMinter.sol:574 | `true` to `false` | Missing test | `test_addTokenChecksOnBNB` |
| 156 | BridgeMinter.sol:580 | `if (relayer == address(0)) revert BadTarget();` to `(removed)` | Missing test | `test_zeroRelayerRefused` |
| 67 | BridgeMinter.sol:619 | `>` to `>=` | Missing test | `test_nonceWindowIsExactly256` |
| 68 | BridgeMinter.sol:623 | `>` to `>=` | Equivalent | writes the same value |
| 71 | BridgeMinter.sol:638 | `<` to `<=` | Missing test | `test_extraSignaturesAreIgnored` |
| 73 | BridgeMinter.sol:640 | `>=` to `>` | Missing test | `test_indexPastTheEnd` |
| 108 | BridgeMinter.sol:652 | `\|\|` to `&&` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 162 | BridgeMinter.sol:652 | `if (n == 0 \|\| n != set.weights.length) revert BadSet();` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 79 | BridgeMinter.sol:656 | `<=` to `<` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 109 | BridgeMinter.sol:656 | `\|\|` to `&&` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 163 | BridgeMinter.sol:656 | `if (set.signers[i] <= prev \|\| set.weights[i] == 0) revert BadSet();` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 265 | BridgeMinter.sol:657 | `prev = set.signers[i];` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 164 | BridgeMinter.sol:660 | `if (sum != BridgeTypes.TOTAL_WEIGHT) revert BadSet();` to `(removed)` | Missing test | `test_malformedSetsRefusedEvenIfSigned` |
| 284 | BridgeVault.sol:37 | `nonReentrant` to `(removed)` | Second protection | only the minter can call, and it has its own guard |
| 286 | BridgeVault.sol:44 | `nonReentrant` to `(removed)` | Second protection | only the minter can call, and it has its own guard |
| 282 | BridgeVault.sol:62 | `if (next.code.length == 0) revert BadController();` to `(removed)` | Missing test | `test_vaultControllerMustBeAContract` |
| 341 | SvmBridgeCustody.sol:83 | `if ((a == BridgeTypes.STEEM) != (tokens[a] == address(0))) revert BadA` to `(removed)` | Missing test | `test_onlyTheFirstAssetIsSteem` |
| 342 | SvmBridgeCustody.sol:94 | `if (token == address(0)) revert BadAsset();` to `(removed)` | Missing test | `test_onlyTheFirstAssetIsSteem` |
| 354 | SvmBridgeCustody.sol:105 | `nonReentrant` to `(removed)` | Missing test | `test_receiverCantReenter` |
| 370 | SvmBridgeCustody.sol:115 | `_net[asset].add(-int256(amount));` to `(removed)` | Missing test | `test_limitIsNet` |
| 356 | SvmBridgeCustody.sol:129 | `nonReentrant` to `(removed)` | Missing test | `test_receiverCantReenter` |
| 315 | SvmBridgeCustody.sol:140 | `>` to `>=` | Missing test | `test_wrappedMintStopsAtTheCap` |
| 347 | SvmBridgeCustody.sol:140 | `if (token.totalSupply() + amount > capOf(asset)) revert CapExceeded();` to `(removed)` | Missing test | `test_wrappedMintStopsAtTheCap` |
| 378 | SvmBridgeCustody.sol:148 | `fees += msg.value;` to `(removed)` | Missing test | `test_feesAreCountedAndPaidOnce` |
| 359 | SvmBridgeCustody.sol:151 | `nonReentrant` to `(removed)` | Missing test | `test_receiverCantReenter` |
| 381 | SvmBridgeCustody.sol:159 | `_known(asset);` to `(removed)` | Missing test | `test_unknownAssetRefused` |
| 382 | SvmBridgeCustody.sol:161 | `l.cap = capOf(asset);` to `(removed)` | Missing test | `test_raiseInForceIsTheNewBase` |
| 383 | SvmBridgeCustody.sol:162 | `(l.nextCap, l.capAt) = (0, 0);` to `(removed)` | Missing test | `test_raiseInForceIsTheNewBase` |
| 316 | SvmBridgeCustody.sol:164 | `>` to `>=` | Missing test | `test_sameValueAppliesAtOnce` |
| 387 | SvmBridgeCustody.sol:175 | `_known(asset);` to `(removed)` | Missing test | `test_unknownAssetRefused` |
| 388 | SvmBridgeCustody.sol:177 | `l.dailyLimit = dailyLimitOf(asset);` to `(removed)` | Missing test | `test_raiseInForceIsTheNewBase` |
| 317 | SvmBridgeCustody.sol:180 | `>` to `>=` | Missing test | `test_sameValueAppliesAtOnce` |
| 339 | SvmBridgeCustody.sol:181 | `+=` to `-=` | Missing test | `test_cancelKeepsWhatIsInForce` |
| 390 | SvmBridgeCustody.sol:181 | `at += raiseDelay;` to `(removed)` | Missing test | `test_cancelKeepsWhatIsInForce` |
| 391 | SvmBridgeCustody.sol:182 | `(l.nextDailyLimit, l.dailyLimitAt) = (value, uint64(at));` to `(removed)` | Missing test | `test_cancelKeepsWhatIsInForce` |
| 393 | SvmBridgeCustody.sol:194 | `(l.cap, l.dailyLimit) = (capOf(a), dailyLimitOf(a));` to `(removed)` | Missing test | `test_cancelKeepsWhatIsInForce` |
| 323 | SvmBridgeCustody.sol:218 | `>=` to `>` | Missing test | `test_cancelKeepsWhatIsInForce` |
| 349 | SvmBridgeCustody.sol:232 | `if (kind == AssetKind.None) revert BadAsset();` to `(removed)` | Missing test | `test_unknownAssetRefused` |
| 350 | SvmBridgeCustody.sol:236 | `if (kindOf[asset] != AssetKind.None) revert BadAsset();` to `(removed)` | Missing test | `test_assetIsAddedOnce` |
| 772 | SvmBridgeHub.sol:104 | `7 days` to `7 days - 1` | Missing test | `test_unpauseNeedsAPause` |
| 676 | SvmBridgeHub.sol:203 | `relayerMinBalance = c.relayerMinBalance;` to `(removed)` | Missing test | `test_configuration` |
| 641 | SvmBridgeHub.sol:218 | `nonReentrant` to `(removed)` | Second protection | custody has its own guard and state is written first |
| 642 | SvmBridgeHub.sol:228 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 643 | SvmBridgeHub.sol:228 | `notPaused` to `(removed)` | Missing test | `test_pauseStopsFeesAndNewFees` |
| 644 | SvmBridgeHub.sol:228 | `nonReentrant` to `(removed)` | Second protection | custody has its own guard and state is written first |
| 578 | SvmBridgeHub.sol:230 | `if (w.amount == 0) revert Unknown();` to `(removed)` | Missing test | `test_raiseFeeRules` |
| 580 | SvmBridgeHub.sol:232 | `if (msg.value == 0) revert BadAmount();` to `(removed)` | Missing test | `test_raiseFeeRules` |
| 645 | SvmBridgeHub.sol:239 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 647 | SvmBridgeHub.sol:239 | `nonReentrant` to `(removed)` | Second protection | custody has its own guard and state is written first |
| 586 | SvmBridgeHub.sol:261 | `if (retired) revert IsRetired();` to `(removed)` | Missing test | `test_startAtExactly90Percent` |
| 648 | SvmBridgeHub.sol:269 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 518 | SvmBridgeHub.sol:270 | `\|\|` to `&&` | Missing test | `test_emptyAndUnevenSignatureLists` |
| 588 | SvmBridgeHub.sol:270 | `if (ids.length != sigs.length \|\| ids.length == 0) revert BadAmount()` to `(removed)` | Missing test | `test_emptyAndUnevenSignatureLists` |
| 589 | SvmBridgeHub.sol:272 | `if (_withdrawals[ids[i]].amount == 0) revert Unknown();` to `(removed)` | Missing test | `test_emptyAndUnevenSignatureLists` |
| 649 | SvmBridgeHub.sol:278 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 590 | SvmBridgeHub.sol:279 | `if (setHash != sets.pendingHash()) revert Unknown();` to `(removed)` | Missing test | `test_signSetOnlyThePendingOne` |
| 650 | SvmBridgeHub.sol:287 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 519 | SvmBridgeHub.sol:295 | `\|\|` to `&&` | Missing test | `test_signedActionMustMatchInEveryField` |
| 419 | SvmBridgeHub.sol:296 | `>` to `>=` | Missing test | `test_unpauseNeedsAPause` |
| 651 | SvmBridgeHub.sol:314 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 595 | SvmBridgeHub.sol:317 | `if (a.applied) revert AlreadyDone();` to `(removed)` | Equivalent | still refused, by the number check or as BadAction |
| 426 | SvmBridgeHub.sol:320 | `>=` to `>` | Missing test | `test_rpcVotesDontBlockEachOther` |
| 427 | SvmBridgeHub.sol:321 | `<=` to `<` | Equivalent | an equal number was applied before, which the line above refuses |
| 695 | SvmBridgeHub.sol:323 | `a.applied = true;` to `(removed)` | Missing test | `test_passedVoteStaysOpenUntilApplied` |
| 755 | SvmBridgeHub.sol:323 | `true` to `false` | Missing test | `test_passedVoteStaysOpenUntilApplied` |
| 598 | SvmBridgeHub.sol:327 | `if (!paused) revert NotPaused();` to `(removed)` | Equivalent | an unpause vote can only exist while paused, and only one can pass |
| 430 | SvmBridgeHub.sol:331 | `<` to `<=` | Missing test | `test_unpauseAtExactly48h` |
| 431 | SvmBridgeHub.sol:332 | `<` to `<=` | Missing test | `test_fastUnpauseAtExactly9000` |
| 433 | SvmBridgeHub.sol:337 | `>` to `>=` | Missing test | `test_raisesRefusedWhilePausedLoweringNot` |
| 601 | SvmBridgeHub.sol:337 | `if (paused && a.value > custody.capOf(asset)) revert IsPaused();` to `(removed)` | Missing test | `test_raisesRefusedWhilePausedLoweringNot` |
| 435 | SvmBridgeHub.sol:340 | `>` to `>=` | Missing test | `test_raisesRefusedWhilePausedLoweringNot` |
| 602 | SvmBridgeHub.sol:340 | `if (paused && a.value > custody.dailyLimitOf(asset)) revert IsPaused()` to `(removed)` | Missing test | `test_raisesRefusedWhilePausedLoweringNot` |
| 443 | SvmBridgeHub.sol:352 | `==` to `!=` | Missing test | `test_applyVoteLeavesRemoteActionsAlone` |
| 652 | SvmBridgeHub.sol:359 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 653 | SvmBridgeHub.sol:368 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 605 | SvmBridgeHub.sol:369 | `if (!_isMember(msg.sender)) revert NotValidator();` to `(removed)` | Equivalent | _confirm checks it again; only an empty list gets past, with no effect |
| 527 | SvmBridgeHub.sol:372 | `\|\|` to `&&` | Missing test | `test_impossibleReportsRefused` |
| 528 | SvmBridgeHub.sol:372 | `\|\|` to `&&` | Missing test | `test_impossibleReportsRefused` |
| 529 | SvmBridgeHub.sol:372 | `\|\|` to `&&` | Missing test | `test_impossibleReportsRefused` |
| 637 | SvmBridgeHub.sol:372 | `revert Unknown();` to `(removed)` | Missing test | `test_impossibleReportsRefused` |
| 654 | SvmBridgeHub.sol:385 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 606 | SvmBridgeHub.sol:386 | `if (!_isMember(msg.sender)) revert NotValidator();` to `(removed)` | Equivalent | same as 605 |
| 607 | SvmBridgeHub.sol:390 | `if (w.amount == 0) revert Unknown();` to `(removed)` | Missing test | `test_impossibleReportsRefused` |
| 704 | SvmBridgeHub.sol:394 | `w.relayer = f.relayer;` to `(removed)` | Missing test | `test_lateReportsAreSkipped` |
| 655 | SvmBridgeHub.sol:402 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 608 | SvmBridgeHub.sol:403 | `if (!_isMember(msg.sender)) revert NotValidator();` to `(removed)` | Equivalent | same as 605 |
| 706 | SvmBridgeHub.sol:409 | `a.carried = true;` to `(removed)` | Missing test | `test_lateReportsAreSkipped` |
| 761 | SvmBridgeHub.sol:409 | `true` to `false` | Missing test | `test_lateReportsAreSkipped` |
| 710 | SvmBridgeHub.sol:416 | `knownMinter[a.target] = true;` to `(removed)` | Missing test | `test_returnsFromTheNewMinter` |
| 762 | SvmBridgeHub.sol:416 | `true` to `false` | Missing test | `test_returnsFromTheNewMinter` |
| 656 | SvmBridgeHub.sol:427 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 610 | SvmBridgeHub.sol:430 | `if (t.voted[msg.sender]) revert AlreadyDone();` to `(removed)` | Missing test | `test_setConfirmedOnceEach` |
| 713 | SvmBridgeHub.sol:431 | `t.voted[msg.sender] = true;` to `(removed)` | Missing test | `test_setConfirmedOnceEach` |
| 763 | SvmBridgeHub.sol:431 | `true` to `false` | Missing test | `test_setConfirmedOnceEach` |
| 457 | SvmBridgeHub.sol:433 | `<` to `<=` | Missing test | `test_setConfirmedAtExactly7500` |
| 716 | SvmBridgeHub.sol:435 | `_reward(relayer);` to `(removed)` | Missing test | `test_setRewardGoesToTheCarrier` |
| 657 | SvmBridgeHub.sol:442 | `live` to `(removed)` | Missing test | `test_noUpdateBeforeTheStart` |
| 659 | SvmBridgeHub.sol:453 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 614 | SvmBridgeHub.sol:457 | `if (r.status == RelayerStatus.Leaving) revert TooEarly();` to `(removed)` | Missing test | `test_relayerStates` |
| 536 | SvmBridgeHub.sol:458 | `&&` to `\|\|` | Equivalent | openNonce and lastNonce are both zero or both set when the status is None |
| 660 | SvmBridgeHub.sol:469 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 661 | SvmBridgeHub.sol:476 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 662 | SvmBridgeHub.sol:483 | `live` to `(removed)` | Missing test | `test_retiredHubRefusesEveryWrite` |
| 664 | SvmBridgeHub.sol:483 | `nonReentrant` to `(removed)` | Second protection | custody has its own guard and state is written first |
| 468 | SvmBridgeHub.sol:485 | `==` to `!=` | Missing test | `test_whoGetsTheFees` |
| 542 | SvmBridgeHub.sol:573 | `\|\|` to `&&` | Missing test | `test_impossibleReportsRefused` |
| 621 | SvmBridgeHub.sol:573 | `if (nonce == 0 \|\| nonce > _actions.length) revert Unknown();` to `(removed)` | Missing test | `test_impossibleReportsRefused` |
| 479 | SvmBridgeHub.sol:591 | `!=` to `==` | Missing test | `test_repeatedVoteTriggersARecount` |
| 623 | SvmBridgeHub.sol:609 | `if (!_isMember(msg.sender)) revert NotValidator();` to `(removed)` | Equivalent | each caller checks it first |
| 483 | SvmBridgeHub.sol:619 | `!=` to `==` | Missing test | `test_readyOnce` |
| 543 | SvmBridgeHub.sol:623 | `&&` to `\|\|` | Missing test | `test_readyOnce` |
| 545 | SvmBridgeHub.sol:630 | `\|\|` to `&&` | Missing test | `test_malformedActionsRefused` |
| 626 | SvmBridgeHub.sol:630 | `if (target != address(0) \|\| value != 0) revert BadAction();` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 627 | SvmBridgeHub.sol:631 | `if (kind == BridgeTypes.UNPAUSE && !paused) revert NotPaused();` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 549 | SvmBridgeHub.sol:640 | `\|\|` to `&&` | Missing test | `test_malformedActionsRefused` |
| 550 | SvmBridgeHub.sol:640 | `\|\|` to `&&` | Missing test | `test_malformedActionsRefused` |
| 632 | SvmBridgeHub.sol:640 | `if (target == address(0) \|\| target == minter \|\| value != 0) revert` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 501 | SvmBridgeHub.sol:641 | `==` to `!=` | Missing test | `test_hubSettingsWait48h` |
| 633 | SvmBridgeHub.sol:642 | `if (target != address(0)) revert BadAction();` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 553 | SvmBridgeHub.sol:644 | `\|\|` to `&&` | Missing test | `test_malformedActionsRefused` |
| 634 | SvmBridgeHub.sol:644 | `if (target != address(0) \|\| !rpcs.canSet(bytes32(value), kind == Bri` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 638 | SvmBridgeHub.sol:645 | `revert BadAction();` to `(removed)` | Missing test | `test_malformedActionsRefused` |
| 509 | SvmBridgeHub.sol:664 | `<=` to `<` | Missing test | `test_voteLifetimeToTheSecond` |
| 510 | SvmBridgeHub.sol:671 | `==` to `!=` | Missing test | `test_relayerStates` |
| 557 | SvmBridgeHub.sol:671 | `&&` to `\|\|` | Missing test | `test_relayerStates` |
| 512 | SvmBridgeHub.sol:672 | `!=` to `==` | Missing test | `test_lateRelayerReportsDontCount` |
| 636 | SvmBridgeHub.sol:672 | `if (r.status != RelayerStatus.Listed && r.status != RelayerStatus.Pend` to `(removed)` | Missing test | `test_relayerStates` |
| 513 | SvmBridgeHub.sol:680 | `<=` to `<` | Equivalent | an equal number was carried before; `a.carried` skips it |
| 746 | SvmBridgeHub.sol:681 | `r.lastNonce = nonce;` to `(removed)` | Missing test | `test_lateRelayerReportsDontCount` |
| 516 | SvmBridgeHub.sol:688 | `<` to `<=` | Equivalent | both sides are equal then |
| 798 | SvmBridgeRpcs.sol:32 | `if (providersWithout(0) < MIN_PROVIDERS) revert BadRpc();` to `(removed)` | Missing test | `test_threeProvidersAlways` |
| 799 | SvmBridgeRpcs.sol:41 | `if (!canSet(id, active)) revert BadRpc();` to `(removed)` | Missing test | `test_threeProvidersAlways` |
| 790 | SvmBridgeRpcs.sol:49 | `\|\|` to `&&` | Missing test | `test_rpcEntryLimits` |
| 813 | SvmBridgeRpcs.sol:49 | `false` to `true` | Missing test | `test_rpcEntryLimits` |
| 782 | SvmBridgeRpcs.sol:68 | `<` to `<=` | Equivalent | the extra entry is empty and never matches |
| 785 | SvmBridgeRpcs.sol:77 | `>` to `>=` | Missing test | `test_rpcEntryLimits` |
| 786 | SvmBridgeRpcs.sol:77 | `<` to `<=` | Missing test | `test_rpcEntryLimits` |
| 787 | SvmBridgeRpcs.sol:77 | `>` to `>=` | Missing test | `test_rpcEntryLimits` |
| 794 | SvmBridgeRpcs.sol:77 | `\|\|` to `&&` | Missing test | `test_rpcEntryLimits` |
| 795 | SvmBridgeRpcs.sol:77 | `\|\|` to `&&` | Missing test | `test_rpcEntryLimits` |
| 796 | SvmBridgeRpcs.sol:77 | `\|\|` to `&&` | Missing test | `test_rpcEntryLimits` |
| 800 | SvmBridgeRpcs.sol:77 | `revert BadRpc();` to `(removed)` | Missing test | `test_rpcEntryLimits` |
| 817 | SvmBridgeRpcs.sol:77 | `32` to `33` | Missing test | `test_rpcEntryLimits` |
| 818 | SvmBridgeRpcs.sol:77 | `12` to `13` | Missing test | `test_rpcEntryLimits` |
| 819 | SvmBridgeRpcs.sol:77 | `128` to `129` | Missing test | `test_rpcEntryLimits` |
| 952 | SvmBridgeSets.sol:13 | `50` to `50 + 1` | Missing test | `test_toleranceIsExactly50` |
| 953 | SvmBridgeSets.sol:13 | `50` to `50 - 1` | Missing test | `test_toleranceIsExactly50` |
| 910 | SvmBridgeSets.sol:57 | `domainSeparator = BridgeTypes.hubDomain(block.chainid, msg.sender);` to `(removed)` | Missing test | `test_keyRegistrationDomain` |
| 829 | SvmBridgeSets.sol:89 | `<` to `<=` | Missing test | new tests |
| 831 | SvmBridgeSets.sol:120 | `>` to `>=` | Equivalent | both sides are equal then |
| 870 | SvmBridgeSets.sol:153 | `&&` to `\|\|` | Missing test | `test_setDataIsComplete` |
| 946 | SvmBridgeSets.sol:159 | `false` to `true` | Missing test | `test_noUpdateBeforeTheStart` |
| 947 | SvmBridgeSets.sol:169 | `false` to `true` | Mock can't show it | the mock ignores paging |
| 948 | SvmBridgeSets.sol:169 | `false` to `true` | Mock can't show it | the mock ignores paging |
| 956 | SvmBridgeSets.sol:169 | `500` to `501` | Mock can't show it | the mock ignores paging |
| 871 | SvmBridgeSets.sol:175 | `\|\|` to `&&` | Missing test | `test_whoCountsInTheStake` |
| 841 | SvmBridgeSets.sol:182 | `<` to `<=` | Equivalent | the extra entry is empty and never matches |
| 930 | SvmBridgeSets.sol:183 | `found = ops[k] == current[i];` to `(removed)` | Equivalent | the check for `jailed` skips bonded validators too; costs more gas |
| 844 | SvmBridgeSets.sol:187 | `<=` to `<` | Equivalent | height 0 is older than the grace period on a running chain |
| 873 | SvmBridgeSets.sol:187 | `\|\|` to `&&` | Missing test | `test_whoCountsInTheStake` |
| 874 | SvmBridgeSets.sol:187 | `\|\|` to `&&` | Missing test | `test_whoCountsInTheStake` |
| 851 | SvmBridgeSets.sol:224 | `<` to `<=` | Equivalent | every signer is found before the end |
| 852 | SvmBridgeSets.sol:225 | `==` to `!=` | Missing test | `test_placeholderKeepsTheWeightCounted` |
| 943 | SvmBridgeSets.sol:245 | `pendingHash = 0;` to `(removed)` | Missing test | `test_setDataIsComplete` |
| 857 | SvmBridgeSets.sol:255 | `>` to `>=` | Equivalent | the difference is 0 either way |
| 858 | SvmBridgeSets.sol:255 | `>` to `>=` | Missing test | `test_toleranceIsExactly50` |
| 904 | SvmBridgeSets.sol:262 | `if (b.length != 42) revert BadKey();` to `(removed)` | Missing test | `test_oddOperatorTextRefused` |
| 879 | SvmBridgeSets.sol:268 | `&&` to `\|\|` | Missing test | `test_oddOperatorTextRefused` |
| 991 | SvmBridgeTokens.sol:83 | `\|\|` to `&&` | Missing test | `test_firstListFieldByField` |
| 1007 | SvmBridgeTokens.sol:187 | `\|\|` to `&&` | Missing test | `test_descriptionLimits` |
| 1010 | SvmBridgeTokens.sol:187 | `\|\|` to `&&` | Missing test | `test_descriptionLimits` |
| 1068 | SvmBridgeTokens.sol:187 | `64` to `65` | Missing test | `test_descriptionLimits` |
| 1069 | SvmBridgeTokens.sol:187 | `16` to `17` | Missing test | `test_descriptionLimits` |
| 1070 | SvmBridgeTokens.sol:187 | `18` to `19` | Missing test | `test_descriptionLimits` |
| 984 | SvmBridgeTokens.sol:188 | `>` to `>=` | Missing test | `test_descriptionLimits` |
| 985 | SvmBridgeTokens.sol:188 | `>` to `>=` | Missing test | `test_descriptionLimits` |
| 1012 | SvmBridgeTokens.sol:188 | `\|\|` to `&&` | Missing test | `test_descriptionLimits` |
| 1024 | SvmBridgeTokens.sol:188 | `if (t.cap > type(uint128).max \|\| t.minAmount > t.dailyLimit) revert ` to `(removed)` | Missing test | `test_descriptionLimits` |
| 1014 | SvmBridgeTokens.sol:204 | `\|\|` to `&&` | Missing test | `test_canList` |
| 1026 | SvmBridgeTokens.sol:204 | `if (r.listed \|\| _pairs[pair]) revert BadToken();` to `(removed)` | Missing test | `test_canList` |
| 1075 | WrappedToken.sol:54 | `if (next == address(0)) revert BadMinter();` to `(removed)` | Missing test | `test_wrappedTokenMinter` |
| 1109 | lib/Apportion.sol:14 | `if (n == 0) revert NoStake();` to `(removed)` | Equivalent | an empty list has total stake 0, refused further down |
| 1088 | lib/Apportion.sol:19 | `>` to `>=` | Equivalent | signers are unique |
| 1110 | lib/Apportion.sol:32 | `if (total == 0) revert NoStake();` to `(removed)` | Equivalent | dividing by zero reverts instead; stakes are never 0 |
| 1098 | lib/Apportion.sol:56 | `>` to `>=` | Missing test | `test_note_orderCanFlipByOne` |
| 1127 | lib/BridgeTypes.sol:121 | `>` to `>=` | Missing test | `test_recoverEdges` |
| 1145 | lib/BridgeTypes.sol:121 | `0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A0` to `0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E7357A4501DDFE92F46681B20A1` | Missing test | `test_recoverEdges` |
| 1130 | lib/BridgeTypes.sol:123 | `if (signer == address(0)) revert BadSignature();` to `(removed)` | Missing test | `test_recoverEdges` |
