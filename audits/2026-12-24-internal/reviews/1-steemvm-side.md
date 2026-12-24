# Audit of the SteemVM side: hub, votes, custody, fees, sets, tokens, RPC list, libraries

Manual review, line by line, of `src/SvmBridge*.sol` and `src/lib/*`, with `src/BridgeMinter.sol` and the Go oracle where they decide what is reachable.
Code: contracts commit 5e6043c, main repository 0d8cffa. Nothing in `src/` was changed.

Proofs
- `contracts/evm-bridge/test/audit/Svm.t.sol` (real build settings): 10 tests, all pass.
- `oracle/go/evmbridge/audit2_svm_test.go`: 1 test, passes.
- `oracle/go/evmbridge/audit2chain/audit2_svm_chain_test.go`: 3 tests, all pass. They run the built contracts inside SteemVM's own app with cosmos/evm 0.7.5 and its real
  staking and price precompiles. They are a package of their own because importing the app defines the test flag `update` twice. Build the contracts first (`forge build`),
  otherwise they are skipped. The copy had no `docs` Go package, so a stub `docs/docs.go` was added to make the app compile.

| ID | Title | Severity | Who |
|---|---|---|---|
| SVM-1 | One messenger can make every validator-set update unusable | High | One listed messenger of any weight |
| SVM-2 | No set update is possible once 20 members of the active set are gone | Medium | Anyone with about 20 small validators, or an accident |
| SVM-3 | A set update needs more gas than a transaction may have from about 90 to 95 validators on | Low today | Growth, or anyone with about 80 more validators |
| SVM-4 | The sender can switch the $5 minimum off | Low | Anyone |
| SVM-5 | A vote that BNB refuses stays open on SteemVM and blocks the same proposal | Low | Nobody on purpose; timing |
| SVM-6 | An unpause nobody carried can't be proposed again | Low | Nobody on purpose; 14 days without a messenger |
| SVM-7 | The messenger fee has no upper limit, and half the reporting weight sets it | Low | More than 33.5% to 50% |
| SVM-8 | Any validator can put a raise into effect here before BNB has it | Low | One validator of any weight |
| SVM-9 | With 50 tokens, the signature that completes a pause runs out of gas once | Low | Nobody on purpose |
| SVM-10 | Oracles find the open pause vote only among the last 1,000 votes | Low, not proven by a test | About 51 validators |
| SVM-11 | Smaller points | Informational | |

No way was found for an outsider to take, mint or lock funds.

---

## SVM-1: One messenger can make every validator-set update unusable

**Severity:** High (a safety function is switched off, at the cost of gas). **Who:** one listed messenger of any weight. Oracles approve a new messenger by themselves if its validator is
bonded and it holds 0.005 BNB.
**Where:** `SvmBridgeSets.sol:70` (`registerBridgeKey`), `SvmBridgeSets.sol:101` (`propose`), `SvmBridgeHub.sol:410` (`startSetUpdate`); in the oracle `runner.go:427` (`checkSet`), `hub.go:311` (`StakesAt`), `decide.go:184` (`checkWeights`).

`startSetUpdate` computes the set from the keys and stakes at that moment in the block. Oracles check it against the state at the end of that block, at the end of the block before, and now. They
allow 50 points of difference in a weight, but none in a key. A bridge key can be changed as often as its operator likes, also twice in one block, and may be a contract.

Scenario
1. The messenger prepares two bridge keys, K1 (registered) and K2. With contracts as keys, everything fits in one transaction.
2. In the first block in which an update is allowed (24 hours after the last one), it registers K2, calls `startSetUpdate`, and registers K1 again.
3. The pending set contains K2. In every state an oracle can read, the key is K1. So no honest oracle signs, and the set never gets 7500.
4. Nobody else can start another update for 24 hours. Then the messenger does the same again. Honest oracles always come second: they wait 5 seconds and for their turn.

While this lasts, stolen bridge keys can't be replaced, validators that left keep their weight on BNB, and new ones never get any. If over 25% of the weight leaves, transfers stop.

A swing in stake does the same: delegating more than 0.5% of all stake before the call and taking it back in the same block. That only locks the money for the unbonding time (not tested).

**No way to remove such a messenger:** `SvmBridgeVotes.propose` refuses kinds 6 and 7, and `dropMessenger` works only for a validator that is jailed or not bonded.
What's left is a 75% vote for new code (48 hours), or an oracle release that accepts such sets.

**Proof:** `test_SVM1_oneMessengerBlocksEverySetUpdate` (a messenger of weight 1 of 10,000 blocks updates for five days in a row, and can't be voted out): passes.
`TestSVM1_oraclesRefuseASetMadeDuringAKeyChange` (the oracle's own check refuses the set): passes.

**Fix**
- Oracle: compare by operator. Accept a signer if `operatorOfKey(signer)` is that operator, instead of asking for `keyOf` at the end of the block. Keys are never deleted from `operatorOfKey`, so this
  always works, and the operator signed for that key.
- Contract: count a new key only from the next block on, or allow one key change per operator and day.
- Let any validator start again, for example after one hour, while the pending set has less than 7500.
- Let 75% remove a messenger.

## SVM-2: No set update is possible once 20 members of the active set are gone

**Severity:** Medium. The same safety function stops, until 75% vote for new code. The attack needs about 20 validators. **Who:** anyone with 20 small validators, or an accident.
**Where:** `SvmBridgeSets.sol:192`, in `stakesNow`: the loop over `current`.

cosmos/evm 0.7.5 allows **20 precompile calls in one transaction** (`MaxPrecompileCalls`), and call 21 reverts. `stakesNow` makes one call for the bonded list, plus one for every member
of the active set that isn't in it: jailed, unbonding or gone. With 20 of those it needs 21 calls, so `startSetUpdate` and `updateNeeded` always revert. The active set can only change through an
update, so this doesn't heal by itself unless some of them come back.

Scenario: someone creates 20 validators with 1 STEEM each (each needs a registered Steem name). The next daily update takes them in, with weight 1 or a little more. Then they unbond, or are jailed for
being offline. From then on no update works. Without an attacker: a bad node release that jails 20 validators within a day does the same, once there are that many. Today there are 13.

**Proof:** `TestSVM2_setUpdateStopsWhenTwentyMembersLeft` on the real chain code, 33 members: with 19 gone the update works, with 20 it gives
`max calls to precompiles (20) reached`. Passes. `test_SVM2_twentyDepartedMembersNeedTooManyPrecompileCalls` counts the 21 calls and shows the effect in the hub: passes.

**Fix:** read jailed members with the list calls instead (`validators("BOND_STATUS_UNBONDING", …)`, and unbonded if wanted), so there are always two or three calls. Or stop after 15 single calls
and treat the other missing members as gone.

## SVM-3: A set update needs more gas than a transaction may have from about 90 to 95 validators on

**Severity:** Low today, with 13 validators. It has to be fixed before there are 80. The effect is that of SVM-2. **Who:** growth, or anyone who creates about 80 validators.
**Where:** `SvmBridgeSets.sol:173` (`stakesNow`), `:221` (`_build`), `:244` (`_store`).

A transaction may use 16,777,216 gas (EIP-7825; active on SteemVM since v0.0.9, and also `maxTxGas` in the oracle). x/staking's default is up to 100 validators. Measured on the real chain code,
without the hub's own share:

| Validators | `start` | `propose` | Fits |
|---|---|---|---|
| 13 | 1.7 million | 1.7 million | yes |
| 50 | 6.8 million | 7.4 million | yes |
| 75 | 10.9 million | 12.3 million | yes |
| 90 | 13.9 million | 15.7 million | yes |
| 95 | 14.9 million | 17.0 million | **no** |
| 100 | 15.7 million | 18.0 million | **no** |
| 85, each with 3,000 bytes of identity text | 14.8 million | 16.6 million | barely |
| 90, the same | 15.8 million | 17.7 million | **no** |

**Proof:** `TestSVM3_setUpdateNeedsTooMuchGasNear100Validators`: passes.

**Fix:** don't store `operators` a second time (derive them from `operatorOfKey`), pack each weight with its signer in one slot, and drop `weightIn` in favour of that or fill it when the set is
activated. Sorting and matching each take steps that grow with the square of the number of validators; sorting operators along with signers saves one of them.

## SVM-4: The sender can switch the $5 minimum off

**Severity:** Low. A rule of the spec (§4.2) doesn't hold, but the fixed minimum and both fees still do, and no funds are at risk. **Who:** anyone.
**Where:** `SvmBridgeTokens.sol:205` (`if (!ok || …) return 0` in `priceNow`) and `:184` (`minimumOf`).

A failed price call counts as "no price". The sender can make it fail: a contract makes 20 calls to any precompile (about 3,000 gas each) and then calls `bridgeOut` in the same transaction. The price
call is number 21, reverts at once and leaves the gas. Only the fixed minimum is left: 1 STEEM instead of about 125, 100 SHERPA instead of about 31,000. SBD isn't affected, because its own transfer
needs precompile calls too.

Two other ways don't work: with too little gas, or a call depth near 1,024, nothing is left to finish the transfer.

**Proof:** `TestSVM4_minimumIsGoneAfterTwentyPrecompileCalls` on the real chain code: 125 STEEM after 0 and after 19 calls, 1 STEEM after 20. Passes.
`test_SVM4_senderSwitchesTheDollarMinimumOff` (the hub then takes a transfer of $0.04; the precompile's revert is simulated there): passes.

**Fix:** revert when the call itself fails (`!ok`). The precompile answers zeros for an unknown name, and a switched-off precompile gives an empty answer, so a stopped feed still doesn't block anything.

Same cause, view only: `listed()` asks for a price per token with a price rule. From the 21st such token on it shows only the fixed minimum.

## SVM-5: A vote that BNB refuses stays open on SteemVM and blocks the same proposal

**Severity:** Low. **Who:** nobody on purpose; it depends on timing. **Where:** `SvmBridgeVotes.sol:110` (`propose`), `:200` (`isOpen`), `:223` (`_counts`); `BridgeMinter.sol:351`, `:372`, `:654`.

The hub keeps a passed vote open until it's applied, carried, replaced or 21 days old. BNB is stricter in two cases:
- it takes votes for 14 days only. From day 14 to 21 the vote is dead there and open here;
- it compares a vote's time with the time **BNB** was paused. SteemVM pauses first. A repair (`UPGRADE_REMOTE`) proposed in between counts on SteemVM, but BNB refuses it with `Expired`.

In both cases `propose` answers `AlreadyDone` for the same change, for up to a week or up to 21 days. It also holds for messenger votes: a messenger can stay Pending or Leaving that long.
Way around it: for an upgrade, deploy the same code at another address; for a token, describe it again.

**Proof:** `test_SVM5_deadOnBnbButStillOpenHere`: passes.

**Fix:** in `isOpen`, treat a passed vote for BNB as closed after 14 days, and let `propose` replace a passed vote that wasn't carried within, say, a day.

## SVM-6: An unpause nobody carried can't be proposed again

**Severity:** Low. **Who:** nobody on purpose. **Where:** `SvmBridgeVotes.sol:271`.

If SteemVM applied an unpause and no messenger carried it within 14 days, BNB stays paused. A new unpause that names the same pause is refused with `NotPaused`, and that is what `bridge unpause` always
sends. The bridge has to be paused again (6700) and unpaused again. A made-up nonce one higher works, but no command offers that.

**Proof:** `test_SVM6_unpauseThatNobodyCarriedCantBeRepeated`: passes.

**Fix:** allow a value equal to `lifted` if the last unpause was never carried, or let the command name the pause's nonce plus one.

## SVM-7: The messenger fee has no upper limit, and half the reporting weight sets it

**Severity:** Low. **Who:** more than half of the weight that reported: 50% if all report, just over 33.5% if only 6700 do. **Where:** `SvmBridgeFees.sol:92` (`reportFee`), `:96`.

The spec says that half the reporting weight can move the fee. It doesn't say what that means: `fee` may be as high as 2^128 - 1, and then every `bridgeOut` is refused with `FeeTooLow`. So less weight than a
pause (6700) or a setting (7500) needs can stop transfers to BNB for as long as it keeps reporting. An app that takes the fee from `quote` without a check would also let users pay a very high one.

**Proof:** `test_SVM7_halfTheReportersStopTransfersToBnb` (5000 against 2500, 2500 silent): passes.

**Fix:** a highest fee that only a vote can change, or at most a doubling per hour.

## SVM-8: Any validator can put a raise into effect here before BNB has it

**Severity:** Low. **Who:** one validator of any weight, or any messenger. **Where:** `SvmBridgeHub.sol:288` (`applyVote`), `SvmBridgeVotes.sol:139` (`take`); the order is kept only in `messenger.go:335`.

Spec §6: a raise goes first to the chain that pays out. The contract doesn't check it. Someone can apply a passed raise for a token from SteemVM before it's carried. After 48 hours, users can send amounts that
BNB refuses with `DailyLimitExceeded`. They wait until the raise is carried and its own 48 hours are over. It matters only when limits are voted in.

**Proof:** `test_SVM8_raiseHereBeforeBnbLocksATransfer`: passes.

**Fix:** in `take`, ask for `carried` for raises of tokens whose home is SteemVM.

## SVM-9: With 50 tokens, the signature that completes a pause runs out of gas once

**Severity:** Low. **Who:** nobody on purpose. **Where:** `SvmBridgeCustody.sol:225` (`cancelRaises`), `SvmBridgeHub.sol:271` (`signAction`); `hub.go:407` (`Send`, 250,000 spare gas).

The signature that completes a pause also goes through all tokens: 854,000 gas with 50 tokens, against 168,000 for one before it. In an alarm all oracles sign at almost the same moment, each with an
estimate from before the others. An oracle then sets about 533,000. From roughly 28 tokens on, that isn't enough: the deciding signature fails, and so do those after it in the same block. The oracles try
again after 3 seconds with a correct estimate. The pause comes one or two blocks later, while thieves can go on. With 3 tokens nothing happens.

**Proof:** `test_SVM9_pauseGasWith50Tokens`: passes.

**Fix:** more spare gas for `signAction` (1,000,000), or store one time stamp in `cancelRaises` and ignore raises older than it.

## SVM-10: Oracles find the open pause vote only among the last 1,000 votes

**Severity:** Low. Found by reading; **no test**. **Who:** about 51 validators. **Where:** `runner.go:578` (`openVote`).

Only one pause vote can be open at a time, for up to a day. The oracle looks for it among the last 1,000 votes. A validator can make about 20 proposals in a day. With 51 of them, someone can open a pause
vote and then push it out of that range. Oracles then can't find it, and `propose` answers `AlreadyDone`, until the vote is a day old. Not possible with 13 validators.

**Fix:** a view `openAction(kind, target, value)` that returns the number in `_openAction`.

## SVM-11: Smaller points (Informational)

- `take` waits 48 hours only if the code is new. A `cancel` that passed but was never applied turns into a rollback once the other upgrade is in use, after its own 48 hours. Oracles apply votes at once, so
  this needs all of them to be off.
- `SET_MIN_AMOUNT` is checked against the daily limit only when it's proposed. If the daily limit is lowered below the minimum later, no transfer of that token is possible until one of them changes.
- An old bridge key, replaced long ago, can still call `startSetUpdate` for a listed messenger (`operatorOfKey` is never cleared). That does no more than SVM-1's caller can do anyway.
- `SvmBridgeTokens.describe` has no limit per validator. It only costs the sender's own gas: nothing goes through all descriptions.

---

## Checked, no problem found

- **Access control.** Every write function of the seven contracts and who may call it: the hub-only functions, `custody.setController` and `retire` (gov only), proxies upgradable only by hub and gov, `init`
  inside the proxy's constructor, code addresses that can't be set up, and no name used both by the proxy and by the code behind it.
- **Withdrawals.** The id counter in custody, one delivery per id, the fee booked once, a raised fee after the delivery, the closed-token rule only away from the home chain, exact `msg.value`.
- **Returns.** One result per number, wrong facts counted separately, `paid` set before the money moves, the gas check before a STEEM payout, a refused STEEM payout kept for `claim`, and a token that refuses its
  recipient only holds up that one return.
- **Tallies across set changes.** Votes are recounted against the current set. A validator that changed its key can't count twice, because its old key weighs nothing in the new set. Oracles vote again after a
  change, so a tally that already has enough weight doesn't hang. Members of the pending set can sign but don't count before their set is active. The new set can confirm itself only if the old one signed it.
- **Weights.** They always sum to 10,000; two validators never share a signer, including an operator address already used as another's key; members jailed in the current block; the grace period.
- **Votes.** One open vote per change, pauses and the matching unpause outside the proposal limit, two pauses can't pass in the wrong order, an unpause can't lift a later pause, a pause ends earlier raises and upgrades, a raise
  can't start while paused, an older vote can't undo a newer one on either chain, and passed votes reported from BNB in any order.
- **Nonce.** `createdAt << 32 | number` rises with the number, and BNB's rules (1 hour ahead, 14 days, 2 days for a pause, order per subject) fit it, apart from SVM-5 and SVM-6.
- **Key registration.** Replay, using another validator's key or operator address, and an address that becomes a validator later. A stolen bridge key alone can't register a key or redirect fees.
- **Reentrancy.** STEEM payouts (100,000 gas), `claim`, `payFee`, tokens with callbacks in `lock`, and calls from there into the other six contracts.
- **Accounting.** Locked amount, fees and unclaimed STEEM against the real balance for STEEM, tokens from SteemVM and wrapped tokens. The 25/25/50 split and its rounding always add up to the fee; what is left of the
  validators' pool stays in it. For wrapped tokens the fee is minted again after the burn, so the supply never exceeds what the vault holds.
- **Prices.** Rate and time are read with 18 decimals and in seconds, as the precompile's code gives them. Zero, unknown, over a day old, in the future, negative or too large: no price. No overflow with the largest
  price, rate, minimum and 18 decimals. Decimals from 0 to 18 are scaled correctly. Apart from SVM-4, only the price vote itself or a 75% vote moves the minimum.
- **"None" (2^128 - 1)** in caps, daily limits, the 24-hour sum and its signed conversion: no overflow.
- **Messenger fee.** Old and missing reports, reports of keys no longer in the set, equal reports, the 6700 limit.
- **Gas with 100 members** (real build, measured in Foundry): ten signatures with a full recount 4.2 million, a fee report 2.5 million, a fee claim that splits the pool 3.1 million. All fit in a transaction.

## Not checked

- `BridgeMinter`, `BridgeVault`, `WrappedToken` and `BridgeProxy` were read only where they meet the SteemVM side. The Go oracle was read in part: views, signing, confirming, fees, set updates, applying votes.
- No live chain, and no end-to-end run with real nodes. In the Go tests the validators are written straight into x/staking, and the hub is replaced by a plain address that calls the sets contract.
- SBD's own ERC-20 precompile was not run with the contracts. Whether the live chain still has x/staking's default of 100 validators was not looked up.
- SVM-1 with a stake swing instead of a key change, and SVM-10, have no test.
- No fuzzing and no formal proofs; the storage layouts were not compared.
