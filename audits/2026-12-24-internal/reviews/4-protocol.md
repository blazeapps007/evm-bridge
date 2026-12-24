# Bridge audit: the protocol across both chains

Contracts at `5e6043c`, spec draft 6, Go oracle at `0d8cffa`. Local tests only; nothing was sent to a live chain.

**No way was found for an outsider to mint without backing or take locked funds without 75% of the weight.** The problems are about the bridge stopping,
and about how cheap 25% or 75% of the weight is.

| ID | Severity | Who | Title |
|---|---|---|---|
| P-1 | High | One validator with over 25%, so anyone with about $1,700 to stake for a while | A quarter of the weight locks both chains for good, even after the stake is withdrawn |
| P-2 | Medium | 67% of the bridge keys (copied) | Stolen keys can stop their own replacement for good |
| P-3 | Medium | Any one messenger; a validator of any weight can become one | One messenger can block every validator-set update |
| P-9 | Medium | Anyone who can fill the validator set | With about 100 validators a set update needs more gas than one transaction may have |
| P-7 (oracle) | Medium | Anyone | Cheap transfers use up the messengers' gas budget, which also stops set updates and unpausing |
| P-4 | Low | Happens by itself, or 67% | An upgrade voted between the two sides' pauses is dead on BNB and can't be proposed again for 21 days |
| P-5 (oracle) | Low | Happens by itself | A pause during a set handover can be too light for BNB, and no oracle adds the missing signature |
| P-6 | Low | One messenger | A replaced validator set stays valid on BNB and can take the place of the one with new keys |
| P-8 (oracle) | Low | 75% | After one fake delivery the alarm can't be cleared, so the bridge can't resume |
| P-10 (oracle) | Low | Anyone | Many small returns hold up everyone's, and empty the bridge keys below the pause reserve |
| P-11 | Low | A key that was replaced | A replaced bridge key may still start set updates |
| P-12 | Informational | – | Smaller points |

Solidity tests: `contracts/evm-bridge/test/audit/Protocol.t.sol`. Go tests: `oracle/go/evmbridge/audit2_protocol_test.go`. They pass on the unchanged code;
a pass shows the problem. Results: all 13 Solidity tests in the first file and all 5 Go tests in the second pass, and so do the whole suites (265 Foundry tests, and the Go package).

---

## Findings

### P-1 (High): a quarter of the weight locks both chains for good

**Who:** one validator with more than 25% of the weight. An outsider gets there by staking a third of what is bonded: about $1,700 at $5,000.
**Where:** `BridgeMinter.sol:285` (`updateValidatorSet`) and `:679` (`_verify`), `SvmBridgeHub.sol:264` (`signSet`) and `:393` (`confirmSetUpdate`); `runner.go:409` (`signSet`).

Everything needs 7500 of the set BNB holds **now**, including the update that would remove somebody from that set. Weights leave BNB only with the
signatures of the set they are in. Whoever got over 25% into the set once can never be removed without its own signature.

1. The attacker starts a validator, stakes 34% of the bonded amount and registers a bridge key (or doesn't; an unregistered validator counts too).
2. Within a day the oracles compute, sign, carry and confirm the new set. No person is asked, and nothing raises an alarm: the set is genuine.
3. The attacker undelegates. The bridge has no slashing, so all the stake comes back after the unbonding time.
4. From then on nothing reaches 7500: deliveries, returns, set updates, unpausing, new tokens, upgrades on either chain. The others can still pause (they hold about 7460), but
   can't resume.

SteemVM's side can be repaired by a chain upgrade (gov address). **BNB's side can't be repaired by anybody**: wSTEEM, wSBD and wSHERPA there can no longer be returned through this contract,
and a token whose home is BNB would be stuck in the vault for good. The attacker can also keep signing transfers and only withhold set updates, so nobody notices, or ask for a ransom.

The same happens without an attacker if validators with over 25% stop for good or lose their keys before an update is signed, or if a large new validator never runs
the bridge (spec §15 says there is no Python or JS client yet).

**Proof:** `test_P1_aQuarterOfTheWeightLocksTheBridgeForGood`: passes. A 25.4% validator leaves; a year of monthly attempts with every other signature gives 7463 of 7500.

**Fix:** a slower second way for set updates only. For example, BNB accepts a set signed by 5000 to 6700 under its own EIP-712 type, with a wait of 14 to 30 days that a pause can cancel, and the hub allows
the same for `_setSigned`. Also: limit how much weight one validator can hold on the bridge or gain per update (20%, say); count stake only after it was bonded for some weeks; make the
oracles ask the operator before they sign a set that gives a validator over 20% or moves over 10% at once.

### P-2 (Medium): stolen keys can stop their own replacement for good

**Who:** whoever copied bridge keys with 6700 weight. That is less than minting needs.
**Where:** `BridgeMinter.sol:444-445` (`pause` deletes `nextSet` and `nextUpgrade`) and `:285` (`updateValidatorSet`: the first one queued stays).

Spec §3.1 says stolen keys can be replaced: register new ones, update the set, unpause. But the new set waits 6 hours on BNB and a pause deletes it, and
an upgrade waits 48 hours with the same rule. The thief signs a new pause with the copied keys whenever something waits and carries it with one of them. That costs a
little gas every 6 hours. The bridge stays paused, `returnTokens` too, and no party on BNB can end it. With 7500 the thief can also put its own set into
the only slot right after every pause, so that the genuine one gets `AlreadyQueued`.

This goes further than the known "67% can pause": the freeze has no end, although the owners still hold all their keys.

**Proof:** `test_P2_stolen67PercentStopKeyReplacementForGood`: passes. With 7499 stolen (6700 is all a pause needs), a set signed by all 10000 is deleted 20 times in a row, then an upgrade is too.

**Fix:** let a set (and an upgrade) signed by 9000 replace whatever waits and survive a pause. The owners hold all keys and reach 9000; a thief with 67 to 89% doesn't.

### P-3 (Medium): one messenger can block every validator-set update

**Who:** any listed messenger. A validator of any weight becomes one automatically: the oracles approve anyone who is bonded and holds 0.005 BNB.
**Where:** `SvmBridgeHub.sol:410` (`startSetUpdate`), `SvmBridgeSets.sol:101` (`propose`) and `:124` (`lastChange`); `runner.go:427` (`checkSet`), `decide.go:184` (`checkWeights`).

The hub computes weights in the middle of a block. Oracles compare them with the stake at the end of that block, of the block before, and now, with a tolerance of 50
points. A messenger sends three transactions in one block: stake 0.6% more, `startSetUpdate`, undelegate the same. The set matches none of the three states, so no oracle signs it.
It still counts as the latest change, and nobody may start another for 24 hours. The messenger repeats this in the first possible second each day; honest oracles
wait 5 seconds longer.

- **Effect:** the set never changes. Stolen keys can't be replaced, validators who left keep their weight, and once over 25% of it is gone, P-1 follows.
- **Cost:** no loss, only capital. 0.6% of the stake per day, locked for the unbonding time: about $30 a day or $630 in all for 21 days, spread over some accounts.
- **No remedy by vote:** `propose` refuses `REMOVE_MESSENGER`, and `dropMessenger` works only for validators that are jailed or not bonded. New hub code would help.

An outsider could try the same around an honest messenger's transaction, but has to land on both sides of it in one block.

**Proof:** `test_P3_oneMessengerBlocksEverySetUpdate` (30 days in a row) and `TestAudit2_P3_SetMadeMidBlockIsNeverSigned` (the real `signSet` refuses, and signs an honest set): both pass.
The mock changes stake at once in the middle of a block, as x/staking does; I didn't run it on a real node.

**Fix:** allow a new `startSetUpdate` when the pending set has not reached 7500 within, say, 30 minutes, and let any validator do that. Or refuse to compute when stake changed in the same block, for example by fixing the
set in one block and accepting it in a later one only if it is still the same. Add a vote that removes a messenger.

### P-9 (Medium): a full validator set needs more gas than one transaction may have

**Who:** nobody has to do anything if the set grows to about 100. An attacker can fill it with tiny validators.
**Where:** `SvmBridgeSets.sol:101` (`propose`), `:173` (`stakesNow`), `:221` (`_build`), `:244` (`_store`); limit: 2^24 gas per transaction on SteemVM (EIP-7825, active since v0.0.9 according to `app/upgrades.go`; `maxTxGas`, `hub.go:417`).

| Validators | Gas for `startSetUpdate`, **without** the staking precompile's own cost |
|---|---|
| 13 | 1.70 million |
| 50 | 7.36 million |
| 75 | 12.44 million |
| 100 | 17.06 million (limit 16.78 million) |

The precompile's cost comes on top, and signers sorted the wrong way round cost more, so the real limit is below 100. Above it no set update can start,
with the effects of P-3. Starting from 13 validators (an assumption), an attacker needs about 87 more, each with a Steem name and one unit of stake, and has to keep them out of jail. The other
validators still have 7500 and could vote in better code.

**Proof:** `test_P9_aFullSetNeedsMoreGasThanOneTransactionMayHave`: passes. I assumed 100 as the chain's maximum (comments in the oracle say so) and did not check the mainnet parameter.

**Fix:** split the work over several transactions, store `keccak256` of the operators instead of three arrays, or limit the bridge set to the largest 50 or so. Test it with the real precompile at 100.

### P-7 (Medium, oracle): cheap transfers use up the messengers' gas budget

**Who:** anyone. Ordinary traffic does it as well.
**Where:** `messenger.go:1175` (`sendRemote`), `:431` (`carry` stops at `errBudget`), `store.go:135` (`allowed`); default `ORACLE_MESSENGER_MAX_BNB_PER_DAY` = 0.01.

Only pauses are exempt from the daily budget. Transfers, validator sets, unpausing, upgrades and settings share it. When a flood of $5 transfers has used it,
that messenger carries nothing until midnight UTC. A messenger without budget still gets its turns, since the others only see its balance.

One delivery with 13 validators needs about 340,000 gas. At 0.05 gwei 0.01 BNB pays for about 510 deliveries, at 1 gwei for about 26. The attacker pays the messenger fee for each (what the messengers spend, plus 10%)
and 0.10%, and gets the $5 back: **about 0.011 BNB per messenger and day, plus around $2,600 (0.05 gwei) or $130 (1 gwei) of money in motion.** With three messengers
the direction to BNB, and key replacement, stop for the rest of the day for about 0.033 BNB.

**Proof:** `TestAudit2_P7_SpamStopsSetUpdatesToo`: passes. After 26 deliveries at 1 gwei, a waiting set update is refused for lack of budget.

**Fix:** a separate budget for sets, unpausing, upgrades and settings. Don't count a transfer's gas against the limit as far as its fee covers it. Announce "no budget" so that others take the turn.

### P-4 (Low): an upgrade voted between the two sides' pauses is stuck

**Where:** `BridgeMinter.sol:372` (`timeOf(nonce) <= pausedAt`), `SvmBridgeVotes.sol:110` and `:200` (`isOpen`).

SteemVM counts from its own pause, BNB from the moment the pause arrived there. An upgrade proposed in between passes on SteemVM, and BNB refuses it for good (`Expired`). SteemVM keeps the vote open for 21 days, so the same
upgrade can't be proposed again (`AlreadyDone`). Normally the gap is half a minute, but it lasts as long as no messenger can carry, and it comes back whenever BNB is paused again.
The way out: deploy the same code at another address and vote for that.

A relative: if an unpause isn't carried within 14 days of its proposal, SteemVM runs and BNB doesn't, and `bridge unpause` fails with `NotPaused` (not tested; from reading `_check` and `pauseToLift`).
Pausing both again helps.

**Proof:** `test_P4_upgradeBetweenTheTwoPausesIsStuck`: passes.
**Fix:** on BNB compare with the pause's nonce (its proposal time) instead of `pausedAt`, and let a vote whose 14 days for BNB are over count as closed.

### P-5 (Low, oracle): a pause during a handover can be too light for BNB

**Where:** `decide.go:146` (`pauseWanted`), `runner.go:808` (`votePause`).

Between `applySet` on BNB and its confirmation on SteemVM the two chains count different weights. A pause can pass on SteemVM with 6700 of the old set and hold less of the new one, so BNB
refuses it. Every oracle that hasn't signed sees a passed pause "on its way" and doesn't sign, for up to two days. The window is about a minute per set update. An operator can add a signature with `bridge approve <number>`.

**Proof:** `test_P5_pauseDuringAHandoverTooLightForBnb` and `TestAudit2_P5_NobodyAddsTheMissingSignature`: both pass.
**Fix:** alarmed oracles always sign the open or passed pause until BNB has it.

### P-6 (Low): a replaced validator set stays valid on BNB

**Where:** `BridgeMinter.sol:285` (`updateValidatorSet`), `SvmBridgeHub.sol:266` (`_setSigned`).

Two pending sets can have the same nonce when the first was signed but not carried within a day. A messenger can queue the older one, perhaps with a stolen key in it. The newer
one is refused (`AlreadyQueued`), and the next can start only 24 hours after the older one is confirmed. It needs a set that nobody carried for a day.

**Proof:** `test_P6_replacedSetTakesThePlaceOfTheNewKeys`: passes.
**Fix:** allow a set with a later creation time (put it into the signed message) to replace a waiting one.

### P-8 (Low, oracle): after one fake delivery the alarm can't be cleared

**Where:** `runner.go:690` (`checkHealth`), `:1086` (`save`); `store.go:75` (`ClearAlarm`).

A delivery SteemVM never requested stays in BNB's records. The saved cursor never moves past it, so after `bridge clear-alarm` and a restart three readings raise the alarm again, for ever. The same goes for minted tokens
without backing. So even after the keys are replaced the bridge needs a new oracle release. A thief with 75% can cause it with one unit.

**Proof:** `TestAudit2_P8_AlarmCantBeCleared` (five restarts): passes.
**Fix:** let the operator accept one named record, or store accepted ones, and say in the spec how missing backing is made good.

### P-10 (Low, oracle): many small returns

**Where:** `runner.go:871` (`confirmReturns`, 10 per pass, by number), `:1023` (`payReturns`, up to 10 transactions in a row, each waiting to be mined); `hub.go:449` (`sendGas`, no reserve check).

Returns are free and need only 1 wSTEEM. One costs about 126,000 gas on BNB (measured), so 14,000 cost about 0.09 BNB at 0.05 gwei, plus 14,000 wSTEEM (about $550) that come back.

- **Delay:** the oracle confirms ten per pass, in order. If a pass takes 15 to 60 seconds, 14,000 returns hold up everybody behind them for 6 to 23 hours. That is an estimate from the code, not a measurement.
- **Empty bridge keys:** confirming ten costs a validator 0.55 to 1.25 million gas (measured), roughly 0.0007 to 0.0016 STEEM at 1.25 gwei, so a key with 1 STEEM is empty after about 6,000 to 14,000. The spec promises 0.1 STEEM for pause votes, but only payouts keep it.

**Proof:** `TestAudit2_P10_ReturnsUseUpThePauseReserve`: passes. With 0.005 STEEM left, the oracle refuses a payout and still sends the confirmation.
**Fix:** check the reserve before everything except pause votes and set signatures, warn early, handle more per pass, and send payouts without waiting for each.

### P-11 (Low): a replaced bridge key may still start set updates

**Where:** `SvmBridgeHub.sol:411` (`startSetUpdate`), `SvmBridgeSets.sol:152` (`operatorOf`).

`operatorOfKey` keeps every key ever registered, and the messenger branch checks only the operator's status, not that the key is current. So a stolen key that was replaced can still
choose the moment of set updates, and together with somebody's stake do what P-3 describes. It can't sign anything.

**Proof:** `test_P3_replacedKeyStillStartsSetUpdates`: passes.
**Fix:** require `keyOf[operator] == msg.sender` or the operator itself.

### P-12 (Informational): smaller points

1. **Two RPC companies are enough to lie when the list has three,** the least the contract allows. An oracle that sees a contradiction asks the third, and the two liars win. With 7500 of the oracles misled that way they
   confirm returns that never happened, which pays out custody. Require at least five, and warn below that.
2. **A single wrong RPC can take one messenger out:** if one of its two providers says "delivered", it stands down. Others with other providers go on; a lone messenger doesn't.
3. **Pausing only BNB doesn't stop SteemVM.** Users can still lock funds that then wait at least 48 hours. Oracles could vote to pause the hub when they see it.
4. **The validators' part of the fees is split by the weights at the moment somebody claims,** not at the time of the transfer. A validator that is large for a day gets a share of what was earned before.
5. **SBD and other tokens have no way out if the recipient can't receive them.** Only STEEM has `claim`. A return to such an address, or a delivery of a token from BNB whose issuer blocks the recipient, stays open for good.
6. **`describe` has no limit per validator.** It only makes the list of descriptions longer.
7. **The release is a single point of trust.** `code.json` and the oracle that checks it come from the same publisher.

---

## 1. Threat model

| Actor | Can gain or break |
|---|---|
| User | Nothing at others' cost. Can lose its own funds by naming a recipient that can't receive (P-12.5) |
| Outsider | Can't call anything that moves others' funds. Can slow or stop the bridge: P-7, P-10, P-9 with many validators, and P-1 with $1,700 |
| Searcher on BNB | Can't copy a delivery: only listed messengers may call `deliver`. Can trade ahead of large mints |
| Messenger | Can't change a transfer. Turns are only a custom of the oracles, so it can take every profitable delivery. Can hold back; others follow after 20 seconds. Can block set updates (P-3) and choose an older set (P-6) |
| One validator, small | One signature. Ten proposals, then one every 2.4 hours. Can't hold up pausing: an open pause vote is shared, and dies after a day |
| One stolen bridge key | That validator's vote. Can use up its proposals and take it off the messenger list (it joins again), but can't redirect fees |
| Stolen operator key | The above, plus a new bridge key from the next set, the fees, the BNB for gas and the validator's own stake |
| Over 25% | Stops everything except pausing, for good (P-1) |
| Over 33% | Also blocks pauses (known). Sets the messenger fee if hardly anyone else reports |
| 67% | Pauses (known), and keeps BNB paused for good (P-2) |
| 75% | Everything (known). It can be **bought**, see section 3 |
| Lying RPC provider | Alone: nothing but delays. Two together: P-12.1 |
| Someone who moves a lot of stake | Has the weight from the next set on, and keeps it until the others sign it away. Holding the stake over a single block's end is enough to get in |
| Price voters | Over half of the voting stake sets STEEM/USD. Since a price needs only 50% of the stake to vote, that can be just over 25%. See section 3 |
| Deployer | Nothing after deployment, if set, code, tokens and addresses are checked before the first transfer |
| Gov address | SteemVM side only, by chain upgrade |
| Publisher of oracle releases | In practice as strong as 75%: every oracle runs its code, and bridge key and operator key are on the same machine |

**Known bridge failures**

| Case | Class | Here |
|---|---|---|
| Ronin 2022, Harmony, Orbit, Multichain | Too few keys, or keys in one hand | **Applies.** Keys are hot and lie on validators' servers, and one release runs everywhere. 75% by stake may be few operators |
| Ronin 2024 | An upgrade left a threshold unset | Thresholds are constants, not storage. A faulty upgrade is still possible; checks are the code hash and 48 hours |
| Wormhole | Unchecked signature verification; contract open to initialisation | No: `ecrecover` against a stored set, and code contracts can't be set up |
| Nomad | An empty value counted as proven | No: zero digests, sets and ids are refused; `delivered` starts false and only signatures change that |
| BNB Bridge | Forged proof | No proofs. The counterpart is forged RPC answers (P-12.1) |
| Qubit | Deposit of nothing, zero address | No: custody and vault check that the exact amount arrived; zero address is refused |
| Poly Network | A message could call privileged contracts | No: messages have fixed kinds, and there is no arbitrary call |
| Socket | User data in a call used old approvals | No: the amount is always taken from the caller |

## 2. Both chains together

**Out of step.** Checked: a pause known to one side only (can be lifted), a passed unpause and a later pause (it names the pause it lifts), older and newer actions in the wrong order (only higher nonces
count), a set queued twice, a pause that deletes a waiting set (the same signatures queue it again), a token listed on BNB first (returns wait until SteemVM lists it), new code on one side only. Problems: P-4, P-5, P-6. Further:
any validator can apply a raised limit on SteemVM before BNB has it (`applyVote` doesn't check). If a pause then cancels it on BNB, transfers over BNB's limit wait until the next vote. This doesn't matter while there are no limits.

**Backing.** Wrapped supply can't exceed what is locked, without 75%. `lock` counts exactly the net amount that is signed; the bridge fee is kept apart in `fees`; both sides use the same units and decimals, so rounding only affects the fee
(rounded down, in the user's favour). For tokens from BNB the fee is minted again on SteemVM out of the burned amount, so supply equals the vault's balance.

**Every way a transfer can get stuck**

| Way | Cause | Ends |
|---|---|---|
| Nothing reaches 7500 | Over 25% (P-1) | Never on BNB |
| Paused again and again | 67% (P-2) | Never on BNB |
| Number used up by a tiny delivery | 75% (known) | Chain upgrade |
| Recipient refuses a token, is blocked by its issuer, or is a module account (STEEM) | The user, or the issuer | Never |
| The issuer blocks the vault | The token's issuer | Never |
| Limit lowered below the transfer | 75% | When raised |
| No messenger, or none with BNB or budget | Messengers; anyone (P-7) | When one returns |
| Less than the fixed minimum left on BNB | The user | When it gets more |
| Two providers never agree, or fewer than two answer | Providers | When the list is changed |

## 3. Economics

- **Bridge fee.** Splitting transfers doesn't avoid it: it is proportional, and the messenger fee and the $5 apply each time. A messenger that is its own user gets half back.
- **Messenger fee.** The fee is really gas × 1.15 × 1.10 = 26.5% above the middle gas price. A messenger pays 1.15 × that price and keeps 10%. It loses when gas or STEEM's price moves over about 10% between the transfer and the delivery, most of all
  after a pause of 48 hours or more: the fee is fixed at the start, and **the oracle delivers without comparing fee and cost.** The daily budget bounds that loss, and then the bridge stops for the day (P-7).
- **Lying about gas.** The middle report counts. With all reporting, a liar needs over half. With only 6700 reporting, 3350 is enough. The liar can set up to 2^128 (nobody can send) or close to zero (messengers lose).
  If over 33% don't report, the fee freezes at its last value.
- **Lying about STEEM's price.** Too low: the $5 become millions of STEEM and nobody can send. Too high: only the small fixed minimum counts (1 STEEM, about $0.04), and the messenger fee falls towards zero as well, so spam gets cheap at the messengers' cost.
  Validators with 7500 can switch the dollar minimum off at once. An upper limit on what `minimumOf` can ask would help.
- **SHERPA at 0.004 STEEM.** If its real price is a hundred times higher, the least transfer is $500; if lower, the minimum protects less. No funds are at risk.
- **Small or single messengers.** One that delivers only large transfers earns more, and the others pay for sets. A single one can refuse or wait for a raised fee. Anyone who validates can become another.
- **Set updates.** `updateValidatorSet` costs 832,000 gas with 100 validators and 78 signatures (measured), plus about 53,000 for `applySet`: under 0.001 BNB a day at 1 gwei. Half of a 0.10% fee pays for that from about $1,200 a day at
  1 gwei or $60 at 0.05 gwei (assuming $600 per BNB). Below that messengers work at a small loss, and somebody has to be willing to.

| Attack | Costs the attacker | Damage |
|---|---|---|
| Use up the budgets (P-7) | About 0.011 BNB per messenger and day | No transfers to BNB, no set updates, until midnight UTC |
| Flood of returns (P-10) | About 0.006 BNB per 1,000 | Up to 1.5 hours' delay per 1,000 |
| Block set updates (P-3) | Nothing; about $630 locked | No key replacement |
| Lock everything (P-1) | Nothing; about $1,700 locked | The whole bridge, for good |

## 4. How much value the bridge can hold safely

Not a finding. All bonded stake was worth about $5,000 in December 2026, and there is no maximum per transfer.

| Weight wanted | New stake needed (S = $5,000) | Gives |
|---|---|---|
| Over 25% | S/3 = $1,700 | Lock the bridge for good |
| Over 33.3% | S/2 = $2,500 | And block a pause |
| 67% | 2.03 S = $10,200 | Pause for good |
| 75% | 3 S = **$15,000** | Mint any amount, release everything locked, replace the code |

- **No theft of keys is needed for 75%.** Whoever stakes $15,000 is put into the set by the oracles themselves within about 30 to 54 hours. The alarm doesn't react, because the set is genuine. The attacker then holds 75%, so nobody can pause (that needs 67%).
- **The stake isn't lost.** There is no slashing for the bridge. The real cost is the unbonding time (21 days is the usual value; I didn't check SteemVM's) and the price risk: at an assumed 10%, **about $1,500**. Existing validators need no new stake: 75% of today's is $3,750, much of it probably delegated by others.
- **What can be taken** is everything locked in custody, plus whatever is in the BNB pools, because minted wSTEEM can be sold there.
- **So:** locked value plus pool liquidity should stay **below about $1,500** if only economics protect it, and below about $3,750 if one also trusts the present operators. Above $15,000 the attack pays even if the whole stake became worthless.
  The same weight also controls svm.bank and the chain itself, so the bridge adds to a prize that exists already.
- **Recommended before mainnet:** set a cap and a daily limit, against the present decision. For example $1,500 in total and $300 a day over all tokens, growing with stake. With limits a thief gets one day's worth, not everything.
  Add a wait for new stake and an operator's approval for large weight changes (P-1). List no token from BNB before slashing exists.

**What an honest risk statement should say**

1. The bridge is only as safe as its validators. If those with 75% of the stake cooperate, or their keys are stolen, they can take everything in it at once.
2. All that stake is worth about $5,000. Somebody could buy enough of it for about $15,000, and would get the stake back. There is no penalty.
3. There is no limit per transfer or per day. A pause takes about half a minute at best, and one transaction is enough.
4. A quarter of the stake can stop the bridge for good. Your wSTEEM might then never come back.
5. A transfer can't be cancelled or refunded. A wrong address or a token the recipient can't receive means it's lost.
6. The contracts can be replaced by the validators after 48 hours. No independent audit has been done.
7. Don't bridge more than you can afford to lose.

## 5. Spec conformance

| Spec | Says | Really |
|---|---|---|
| §3.1 | Stolen keys can be replaced while paused | Not against 67% that keep pausing (P-2), one hostile messenger (P-3) or an earlier pending set (P-6) |
| §3.1 | A handover can't get stuck when over 25% left | Only the last step, the confirmation. The signing before it can, for good (P-1) |
| §3.1 step 2 | Oracles use the stake "at that block" | They also accept the block before, and the stake now |
| §4.1 | The fee is gas plus 10%, and messengers pay the middle price | Both use 115% of it, so the fee is 26.5% above |
| §4.1 | No way to move the fee far with less than half of the reporting weight | Correct, but that can be 33.5% of all weight |
| §5 | The oracle always keeps 0.1 STEEM for pause votes | Only payouts respect that (P-10) |
| §6 | Upgrades proposed after a pause work while it lasts (also §2.3, §9) | Not if proposed before the pause reached BNB (P-4) |
| §6 | A raise goes first to the chain that pays out | The oracles do that; the contracts let any validator apply it earlier |
| §6 | A pause ends every raise proposed before it, on both chains | On BNB only once the pause arrives there |
| §6 | Unpausing is always possible | Lifting a pause only BNB knows counts against the ten proposals |
| §7 | Only one messenger may send at any moment | A custom of the oracles; BNB accepts any listed one |
| §7 | A messenger is removed when its validator was jailed or unbonded for an hour | The contract allows it at once |
| §9 | The operator clears the alarm with `bridge clear-alarm` | Not after a fake delivery or missing backing (P-8) |
| §9 | Three readings in a row must show it | An id above 64 bits raises the alarm at once |
| §9 table | – | Missing: over 25% that stop signing; buying weight with stake; two lying providers |
| §11 | The bridge key needs about 1 STEEM | Enough for about 6,000 to 14,000 returns (P-10) |

All other rules in §1 to §12 that I compared with the code agree. I didn't check the code sizes in §2.

## 6. Checked, no problem found

- **Replay:** ids, vote nonces and set nonces each work once; domains bind chain and contract; changed fields fail; high `s`, zero signer and double signers are refused.
- **Pausing:** a stray or old pause vote doesn't block a new one; a used one can't be replayed after unpausing; nonces from the future are refused after one hour.
- **Votes:** the content can't change after signing, and one validator's flood doesn't use up another's proposals.
- **Custody:** locked funds, fees and unclaimed STEEM are counted apart; payout before call; recipient gas bounded; re-entry closed.
- **Fees:** all shares add up to the fee; nobody can redirect another's; a bridge key can't change the payee.
- **Prices:** no overflow in `minimumOf` at the highest price and rate; old and future prices count as none.
- **Reading BNB:** the finalized height is read before the records, and one provider can't add a record.
- **New sets:** members of the new set can confirm only what the old one signed; signatures for open transfers are made again after a change.

## 7. Not checked

- Nothing ran on a real SteemVM or BNB node. The staking precompile is a mock (in P-9 its cost is left out), and so are the prices.
- P-3's three transactions in one block were not tried against the real mempool.
- Mainnet parameters (unbonding time, most validators, who holds how much stake) and the real RPC list weren't read. Dollar figures use the $5,000 of the task and $600 per BNB as an assumption.
- The delays in P-10 are estimates.
- The deployment tool, the Python and JS clients, svm.bank and the chain's own code, except the price module's tally and the price precompile's query.
- No formal proof, no long fuzzing: that is the other auditors' part.
