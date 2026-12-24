# Fixes taken out, one at a time

Made by `scripts/unfix.py` (contracts, without optimizer and `via_ir`) on a scratch copy. Tests from `test/audit/Retest.t.sol` and
`test/audit/Missing.t.sol` are new; the others were there before. Lines that start with *proposed* put a suggested fix in instead: the
`open` test, which shows the problem, then fails. For the oracle see `oracle-fixes-removed.txt`.

| Fix | Without it | Tests that fail |
|---|---|---|
| H-1a | a payout hands over all gas | `test_H1_hostileRecipientCostsLittle` |
| H-1b | no check that enough gas is left | `test_H1_payerCantMakeTheRecipientGiveUp` |
| H-1c | a refused payout reverts, as before | `test_H1_hostileRecipientCostsLittle` |
| H-1d | a fee payout hands over all gas | `test_H1_payeeThatBurnsGas` |
| H-2a | BNB accepts numbers at most 256 ahead | `test_H2_junkVotesDontStopRealOnes`, `test_H2_safetyFunctionsAfterTheJunk` |
| H-2b | no limit on proposals | `test_H2_junkVotesDontStopRealOnes`, `test_H2_open_unpauseForBnbOnlyCountsAsAProposal`, `test_H2_safetyFunctionsAfterTheJunk` |
| H-3a | one unpause vote at a time, and a passed one stays open | `test_H3_pauseKnownToOneSideOnly` |
| H-3b | BNB doesn't check which pause is lifted | `test_H3_unpauseOnlyLiftsWhatItNames` |
| H-3c | SteemVM doesn't check which pause is lifted | `test_H3_pausingTwiceCanBeLifted`, `test_H3_unpauseOnlyLiftsWhatItNames`, `test_H3_votesUpgradedWhilePaused` |
| H-4a | a set counts at once | `test_H4_queuedSetStays`, `test_H4_stolenKeysCantReplaceTheSetAtOnce` |
| H-4b | a pause doesn't delete a waiting set | `test_H4_stolenKeysCantReplaceTheSetAtOnce`, `test_H4_thiefQueuesAgainWhilePaused` |
| H-4c | only messengers carry a pause (also L-1) | `test_H4_stolenKeysCantReplaceTheCodeAtOnce`, `test_H4_stolenKeysCantReplaceTheSetAtOnce`, `test_H4_thiefQueuesAgainWhilePaused`, `test_L1_strangersCantCarryAPause` |
| H-4d | a pause doesn't delete a waiting upgrade | `test_H4_stolenKeysCantReplaceTheCodeAtOnce`, `test_pauseCancelsAWaitingUpgrade` |
| H-4e | an upgrade signed before the pause can be queued again | `test_H4_stolenKeysCantReplaceTheCodeAtOnce`, `test_pauseCancelsAWaitingUpgrade` |
| H-4f | new code runs at once | `test_H4_stolenKeysCantReplaceTheCodeAtOnce`, `test_minterUpgradeKeepsEverything` |
| M-1 | an unpause leaves older pause votes alive | `test_M1_open_liftedCanGoDown`, `test_M1_strayVoteOlderThanTheLiftedPause` |
| M-1 on BNB | BNB accepts a pause older than the last unpause | `test_pauseThatWasLiftedBeforeItArrived` |
| M-3 | everything recorded is on the list | `test_H2_safetyFunctionsAfterTheJunk`, `test_M3_rpcListOnlyHoldsWhatIsInUse` |
| M-4 | messenger changes don't count as proposals | `test_H2_safetyFunctionsAfterTheJunk`, `test_M4_cyclingEarnsNothing` |
| M-5a | SteemVM refuses set updates while paused | `test_M5_keyRotationWhilePaused`, `test_M5_open_thiefDeletesTheReplacementSet` |
| M-5b | BNB refuses set updates while paused | `test_M5_keyRotationWhilePaused`, `test_M5_open_thiefDeletesTheReplacementSet` |
| M-7a | a raise can be queued on BNB while paused | `test_M7_pauseEndsEveryRaise` |
| M-7b | BNB takes a raise from before the pause | `test_M7_pauseEndsEveryRaise` |
| M-7c | a queued raise survives a pause on BNB | `test_M7_pauseEndsEveryRaise`, `test_M7_raiseToNoneIsCancelledToo` |
| M-7d | a passed raise survives a pause on SteemVM | `test_M7_pauseEndsEveryRaise` |
| M-7e | custody's waiting raises survive a pause | `test_M7_raiseToNoneIsCancelledToo` |
| M-9 | zero can be delivered | `test_M9_zeroDeliveryRefused` |
| M-10a | BNB queues any address as code | `test_wrongCodeRefusedOnBnb` |
| M-10b | the proxy takes any code | `test_proxyRefusesOtherCode` |
| M-11 | BNB accepts votes from the future | `test_M11_nonceFromTheFuture`, `test_M11_pauseFromTheFuture` |
| L-3a | huge limits on BNB | `test_L3_hugeAmountsRefused` |
| L-3b | huge limits on SteemVM | `test_L3_hugeAmountsRefused` |
| L-4, L-5 | signed actions never expire | `test_H3_unpauseCarriedTooLate`, `test_L4_L5_signedActionsExpire` |
| L-6a | no limit on tokens on BNB | `test_tokenLimitOnBNB` |
| L-6b | no limit on tokens on SteemVM | `test_L6_everyToken` |
| L-8 | a messenger can't carry its own removal | `test_H4_emptiedMessengerListCanBeRefilled` |
| L-9 | a bridge key can set the payee of its validator | `test_L9_bridgeKeyAndTheSplit`, `test_L9_bridgeKeyCantRedirectFees` |
| L-11 | no fee needed | `test_messengerFeeIsRequired` |
| L-12 | a set can confirm itself without signatures | `test_L12_unsignedSetCantActivateItself` |
| L-12b | any stored set can be activated | `test_L12_overtakenSetStaysOut` |
| L-13 | an overtaken vote that passed stays open | `test_L13_replacedValueCanReturn` |
| L-14 | no grace in the block of the jailing | `test_L14_graceFromTheFirstBlock` |
| I-7 | the fixed minimum may be above the daily limit | `test_malformedActionsRefused` |
| I-9a | BNB doesn't check its addresses | `test_I9_constructorChecks` |
| I-9b | the hub doesn't check its parts | `test_partOfAnotherHubIsRefused` |
| proposed M-1 | `lifted` only goes up | `test_M1_open_liftedCanGoDown` |
| proposed I-9 | init checks the delays | `test_I9_open_delaysAreNotChecked` |
| proposed M-5 | a pause leaves a set signed by 9000 alone | `test_M5_open_thiefDeletesTheReplacementSet` |
| proposed M-7 | a pause ends every vote that waits 48 hours | `test_M7_open_lyingProvidersOutliveThePauseAndTheKeys`, `test_M7_open_otherWaitingVotesSurviveAPause` |
| proposed M-10 | an upgrade of BridgeMinter is undone unless the new code still knows the validator set | `test_M10_open_faultyMinterCantBeReplaced` |
| proposed H-2 | no unpause vote counts as a proposal | `test_H2_open_unpauseForBnbOnlyCountsAsAProposal` |
