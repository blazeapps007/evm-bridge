# SteemVM bridge contracts: internal security audit

| | |
|---|---|
| **Date** | 23 December 2026 |
| **Code** | [`b98609c`](https://github.com/blazeapps007/evm-bridge/tree/b98609cdf5f37be0a974f41432e3a6164f6b40e6), all of `src/` (12 files, about 2,570 lines) |
| **Also read** | Specification and Go oracle in [SteemVirtualMachine-EVM](https://github.com/blazeapps007/SteemVirtualMachine-EVM/tree/9d29a29276c30c9714132f224eba8c91a900f8a7) at `9d29a29`, where a contract's safety depends on them |
| **Result** | **Not ready for mainnet.** 4 High findings must be fixed first |
| **Fixed since** | See [FIXES.md](FIXES.md). This report describes the code as it was audited |

> **This is an internal audit, run by AI (Claude) for the project's own team. It is not an independent audit** and doesn't replace one. The same
> AI also helped write these contracts, so it may share their blind spots. An outside audit is still needed before mainnet.

## Summary

**No reviewer or tool found a way for an outsider to steal locked funds or mint tokens without backing.** Signature checks, replay protection,
accounting and double-payment protection held up in every review, test and proof.

The serious problems are about **safety functions that can be switched off**: pausing, unpausing and replacing the contract. Weight protects the
funds well, but it doesn't protect vote numbers, the RPC list or the reward pool, which any single validator can use up.

| Severity | Findings |
|---|---|
| Critical | 0 |
| High | 4 |
| Medium | 14 |
| Low | 15 |
| Informational | 14 |

Only testnet deployments exist, and their tokens have no value, so no user funds are at risk today.

### All findings

"One validator" means one of any weight, tested with 1 of 10,000.

| ID | Severity | Who | Finding |
|---|---|---|---|
| [H-1](#h-1) | High | Anyone | A hostile payout recipient drains every validator's bridge key |
| [H-2](#h-2) | High | One validator | Junk votes stop pause, unpause, migration and settings on BNB |
| [H-3](#h-3) | High | 67%, also in good faith | Pausing twice can make the pause permanent |
| [H-4](#h-4) | High | Thief with 75% of the keys | Stolen keys replace the validator set at once, and the owners can't pause |
| [M-1](#m-1) | Medium | One validator, or by accident | A stray pause vote makes the next pause fail on BNB |
| [M-2](#m-2) | Medium | One validator | Taking the next vote number stops new votes, pauses too |
| [M-3](#m-3) | Medium | One validator | The RPC list can be made unreadable |
| [M-4](#m-4) | Medium | One validator | Joining and leaving as a relayer drains the reward pool |
| [M-5](#m-5) | Medium | Thief with 75% of the keys | Stolen keys can't be replaced while paused |
| [M-6](#m-6) | Medium | Anyone | A small delegation in the same block blocks a set update |
| [M-7](#m-7) | Medium | One relayer or validator, after a 75% vote | A pause doesn't cancel every raise |
| [M-8](#m-8) | Medium | 75%, a normal protective vote | Lowering a daily limit strands larger transfers |
| [M-9](#m-9) | Medium | Thief with 75% of the keys | Zero-amount deliveries destroy waiting transfers |
| [M-10](#m-10) | Medium | 75%, by mistake | A migration to a wrong address bricks the bridge for good |
| [M-11](#m-11) | Medium | 67% and a relayer | The nonce limit can be chained, so no hub vote can lift the pause |
| [M-12](#m-12) | Medium | By chance | *Oracle:* a node that is catching up sets off the permanent alarm |
| [M-13](#m-13) | Medium | One validator | *Oracle:* junk votes and free transfers slow every duty |
| [M-14](#m-14) | Medium | Any relayer, or bad timing | A set update sent to the old BNB contract after a migration splits the two sides |
| L-1 to L-15 | Low | | [See below](#low) |
| I-1 to I-14 | Info | | [See below](#informational) |

## How it was done

| Step | What | By |
|---|---|---|
| Manual review | SteemVM side line by line; BNB side and tokens line by line; both chains as one system from an attacker's view, with a rule-by-rule check against the specification | Three separate AI reviewers, none of whom saw the others' work, plus the lead reviewer |
| Static analysis | Slither 0.11.6, every result triaged | Fourth reviewer |
| Symbolic proofs | Halmos 0.3.3 | Fourth reviewer |
| Mutation testing | 1,134 valid small changes to the contracts, to see which the tests notice | Fourth reviewer |
| Fuzzing | Echidna 2.4.0, Medusa 1.5.1 and Foundry invariants | Fifth reviewer |
| Verification | Every proof rerun on a clean copy of the audited commit; key oracle code read again; severities settled | Lead reviewer |

H-2 was found separately by all four manual reviewers and by the static analysis review; H-3 by three of the manual reviewers, and H-1 by two. That is a good sign for
coverage, though not proof of it.

**Severity** is impact times likelihood. *Critical:* an outsider causes direct loss of funds. *High:* loss or a permanent freeze that few parties can cause, or a safety
function switched off. *Medium:* a temporary freeze, a limit bypassed, or loss under unlikely conditions. The reviewers disagreed on some ratings; those are noted.

**Accepted by design, and not counted as findings:** validators with 75% of the weight can do anything within the daily limits; 67% can pause; more than 33% can block a pause;
there is no slashing yet; withdrawals have no refund.

**Proofs.** Tests named below are in [`test/audit/`](https://github.com/blazeapps007/evm-bridge/tree/6f3e5d4436cca4af65fbc77610ab39c62c860c23/test/audit) at commit `6f3e5d4`; later commits have regression tests instead. Those for findings pass when the problem **exists**, so after a fix they must be turned around.

---

## High

<a id="h-1"></a>
### H-1 A hostile payout recipient drains every validator's bridge key

**Who:** anyone. **Where:** `SvmBridgeCustody.sol:245` (`_send`), `SvmBridgeHub.sol:239` (`payOut`); oracle `hub.go:320-324`, `runner.go:859`.

A STEEM payout forwards all remaining gas to the recipient. The oracle estimates the gas, adds half plus 250,000, and sends. A contract can behave well in the estimate, for example
because the gas price is 0 there, and burn everything in the real transaction. The payout stays unpaid, so **every** validator tries it again: after 30 seconds, then at
growing intervals up to an hour, without end.

**Scenario:** someone returns 1 wSTEEM to such a contract. Each try costs each validator about 0.02 STEEM. Seven to ten such returns use up the suggested 1 STEEM per key within about an
hour. Without gas, no oracle can sign, confirm **or vote to pause** until its operator tops it up.

**Proof:** `test_H3_recipientBurnsValidatorsGas`, `test_P05_hostileRecipientDrainsOracleKeys`. The core of it was also checked on a real SteemVM node (private testnet): the node estimated
10,621,061 gas, and the transaction, sent with the oracle's formula, failed and used all 16,181,591. The full attack on running oracles was not carried out; its total cost is calculated from the
retry times in the code.

**Fix:** pay out with a fixed gas allowance (for example 50,000 to 100,000) and don't copy the returned data. If it fails, leave the amount for the recipient to claim. In the oracle: a gas ceiling for payouts,
only a few tries, and a reserve kept for pause votes.

<a id="h-2"></a>
### H-2 Junk votes stop pause, unpause, migration and settings on BNB

**Who:** one validator, or a thief with one bridge key. **Where:** `BridgeMinter.sol:619`, `SvmBridgeHub.sol:285-293, 653`.

BNB accepts an action only if its number is at most 256 above the highest it has seen, and that rises only when an action is *carried* there. On SteemVM any member can create unlimited
votes, and each takes the next number. About 257 junk votes, for roughly 0.07 to 0.09 STEEM, push every later vote out of reach.

**Scenario:** the junk votes are made. Later, keys are stolen and all validators vote to pause. SteemVM pauses. BNB answers `StaleNonce`, and the thief goes on minting one daily limit per day.
Unpause, migration, relayer changes and limits fail too. Deliveries and set updates still work. The oracle hides it: `relay.go:799` takes `StaleNonce` on a pause to mean another relayer was first.
It can also happen slowly without an attacker, through expired votes and votes that concern SteemVM only.

**Way out today:** validators with 75% sign an action with a low enough number by hand. BNB accepts that, but neither the hub nor the oracle can do it.

**Proof:** `test_H1_oneValidatorDisablesPauseAndMigrationOnBNB`, `test_M01_oneValidatorDisablesPauseAndEveryAction`, `test_P01_…`, `test_F1_…`, `test_lead_oneValidatorDisablesBnbActions`; the way out in
`test_M01a_recoveryNeedsSignaturesMadeByHand`.

**Fix:** a separate number sequence for pause and unpause, and BNB numbers given only when a vote **passes**. Limit open votes per validator. Make the relayer report a refused pause.

<a id="h-3"></a>
### H-3 Pausing twice can make the pause permanent

**Who:** 67% of the weight, also in good faith. One validator can prepare it. **Where:** `SvmBridgeHub.sol:329, 649-650, 661`.

An unpause vote made before the latest pause is refused (`Expired`). But a vote that has passed counts as open until it is applied or carried, with no time limit, and only one unpause vote may be open.
So the old vote can never be used, and no new one can ever start (`AlreadyDone`).

**Scenario:** the validators pause. An unpause vote passes and waits its 48 hours. Something new turns up and they pause again, as the specification suggests. Now nobody can unpause, not even with 100%.
Everything locked is frozen.

**Way out today:** a chain upgrade, or validators with 75% *falsely* confirming that BNB carried the old vote. No command does that.

**Proof:** `test_H2_repauseMakesUnpauseImpossible`, `test_H2_oneValidatorPreparesIt`, `test_P04_…`, `test_P04b_…`, `test_lead_hubCanNeverUnpause`. The existing test `test_repauseRestartsTheWait` stopped one step too early to notice.

**Fix:** in `_open`, treat an unpause vote older than the latest pause as closed, and any passed vote whose number is no longer usable. A small change.

<a id="h-4"></a>
### H-4 Stolen keys replace the validator set at once, and the owners can't pause

**Who:** a thief with keys worth 75%. **Where:** `BridgeMinter.sol:272` (`updateValidatorSet`).

It is accepted that 75% can do anything *within the daily limits*. This goes further. Section 9 of the specification says a thief gets at most one daily limit before the validators pause, who still
hold the same keys. But the thief can first install a set that contains only its own key, which takes effect at once. BNB then refuses the owners' pause for good (`WrongSet`).

**Scenario:** after 48 hours the thief has raised every limit, empties the BNB vault and mints without backing. What is locked on SteemVM stays protected by the hub's own set and custody's limits.
Our earlier theft drill missed this, because its thief never tried it.

**Rating:** one reviewer said Medium because it needs 75% of the keys. We rate it High: the documented protection fails completely, and stolen keys have been the cause of the largest bridge losses (Ronin, Harmony, Orbit).

**Proof:** `test_M02_setTakeoverLocksValidatorsOut`, `test_P06_stolenKeysReplaceTheSetAndCannotBePaused`.

**Fix:** let the previous set pause for some days after an update, and delay set updates on BNB so that a pause can cancel them. The oracle should raise the alarm when BNB shows a set SteemVM doesn't know.

---

## Medium

<a id="m-1"></a>
### M-1 A stray pause vote makes the next pause fail on BNB
**One validator, or an operator who votes a few seconds late.** `SvmBridgeHub.sol:648-650`, `BridgeMinter.sol:599, 619`.
A pause vote opened while already paused keeps a lower number than the unpause that follows. For up to 7 days it is the only pause vote the hub allows. In the next emergency everybody joins it: SteemVM pauses, BNB refuses, and the
oracles don't vote again because SteemVM is already paused.
*Rating:* one reviewer said High. Voting to pause once more by hand works (`test_lead_strayPauseCanBeRepairedByVotingAgain`), so we chose Medium.
*Proof:* `test_M1_oldPauseVoteIsUselessOnBNB`, `test_P03_…`. *Fix:* an unpause must void older pause votes; the oracle should compare both sides' pause state.

<a id="m-2"></a>
### M-2 Taking the next vote number stops new votes
**One validator that gets its transaction in first.** `SvmBridgeHub.sol:290`.
A signature contains the vote's number, so a voter must guess the next one. If a junk vote takes it first, the call reverts. Repeating that in every block keeps a pause from starting. Joining an existing vote still works.
The tests assume the attacker wins the order in each block. *Proof:* `test_M2_…`, `test_P02_…`, `test_F1b_…`. *Fix:* as H-2; or create votes without a signature first.

<a id="m-3"></a>
### M-3 The RPC list can be made unreadable
**One validator, about 0.2 to 0.4 STEEM.** `SvmBridgeRpcs.sol:36, 53`, `SvmBridgeHub.sol:359`.
Any member can add entries, nothing removes them, and `list()` returns them all. From about 1,000 entries it needs more gas than a node's default limit of 25 million. Running oracles keep their list; a restarted one can't read BNB until its operator sets `ORACLE_EVM_RPCS_56`.
*Proof:* `test_M3_…`, `test_P09_…`, `test_F6_…`. *Fix:* a separate list of active entries, paged reads, and a limit per validator.

<a id="m-4"></a>
### M-4 Joining and leaving as a relayer drains the reward pool
**One validator.** `SvmBridgeHub.sol:453, 469, 687`.
Joining and leaving both pay a reward, oracles approve both automatically, and a relayer may carry its own. A loop earns two rewards per round.
*Proof:* `test_M4_…` (20 STEEM in 5 rounds), `test_P08_…` (100 in 25). *Fix:* no reward for relayer changes, and a waiting time before joining again.

<a id="m-5"></a>
### M-5 Stolen keys can't be replaced while paused
**A thief with 75% of the keys.** `SvmBridgeHub.sol:442`, `BridgeMinter.sol:277, 199`.
New keys count only after a set update, and both sides refuse those while paused. So the stolen keys stay valid, and after 48 hours the thief can unpause with them. A migration copies the same set.
*Way out today:* lower all daily limits to 0 while paused, unpause with 90%, update the set, then raise again. Not documented.
If more than 25% of the weight is gone for good during a pause, not even that works (by reading).
*Proof:* `test_M5_…`, `test_P14_…`. *Fix:* allow set updates while paused, together with the delay from H-4.

<a id="m-6"></a>
### M-6 A small delegation in the same block blocks a set update
**Anyone, once a day.** `SvmBridgeSets.sol:95, 233`; oracle `runner.go:383`.
The hub computes weights in the middle of a block. Oracles compare them with the state at its end and want an exact match. A delegation later in that block that moves one weight by a single point makes every oracle refuse, and the next try is a day later.
Repeating it keeps the set from changing. *Proof:* `test_M6_…` for the contract side; the oracle's comparison was read, not run. *Fix:* the oracle should always allow the usual tolerance of 50 points.

<a id="m-7"></a>
### M-7 A pause doesn't cancel every raise
**One relayer or validator, after a 75% vote.** `BridgeMinter.sol:311, 365`, `SvmBridgeHub.sol:314-341`.
The specification says a pause cancels every waiting raise. Two cases escape: a raise carried to BNB *during* a pause runs its 48 hours meanwhile and applies the moment the pause ends; and a raise that passed but wasn't applied yet can be applied at any later time. The second
can also leave the two sides with different limits, so larger transfers get locked and can't be delivered.
*Proof:* `test_M03_…`, `test_M7_…`, `test_P07a_…`, `test_P07b_…`, `test_F2_…`. *Fix:* refuse raises on BNB while paused, refuse raises that passed before the latest pause, and let passed votes expire.

<a id="m-8"></a>
### M-8 Lowering a daily limit strands larger transfers
**75%, as a normal protective vote.** `BridgeMinter.sol:263`, `SvmBridgeCustody.sol:133`.
A transfer larger than the new limit never goes through unless enough flows the other way, and there is no refund. This holds in both directions. The specification says such transfers wait.
*Proof:* `test_P10_…`. *Fix:* let a transfer through when the window is otherwise empty, or pay it in parts. Until then, warn in the operator command.

<a id="m-9"></a>
### M-9 Zero-amount deliveries destroy waiting transfers
**A thief with 75% of the keys.** `BridgeMinter.sol:249`.
Delivering 0 (or 1 wei) under someone's transfer number uses it up for good, also for later contracts, without touching the daily limit. The thief gains nothing, but every waiting transfer can be destroyed, and future ones too. The money stays locked.
*Proof:* `test_M05_…`. *Fix:* refuse zero, and give the hub a way to settle a number whose delivery doesn't match the request.

<a id="m-10"></a>
### M-10 A migration to a wrong address bricks the bridge for good
**75%, by mistake.** `BridgeMinter.sol:337, 352-364`.
`migrate` checks only that the target has code. A contract that accepts any call, as WBNB does, passes every step, and all tokens and the vault then belong to a contract that can't use them. A pause doesn't stop a waiting migration, and there is no way to cancel one.
*Proof:* `test_M06_…`, with a stand-in for WBNB. *Fix:* require `previous()`, `vault()` and the set hash of the target to match, before and after; add a cancel.

<a id="m-11"></a>
### M-11 The nonce limit can be chained
**67% together with a relayer.** `BridgeMinter.sol:606-623`.
The limit of 256 holds for one step only. With 40 pauses signed outside the hub, the last number is over 10,000 ahead, and no unpause made on the hub is accepted. The hub then only offers a migration, which takes at least 7 days.
*Proof:* `test_M04_…`. *Fix:* together with H-2: an unpause should name the pause it lifts instead of competing with it for numbers.

<a id="m-12"></a>
### M-12 Oracle: a node that is catching up sets off the permanent alarm
**By chance.** `runner.go:589-606`.
A SteemVM node that is a few minutes behind doesn't know a transfer BNB already delivered. One such reading is enough for the oracle to stop signing for good and try to pause. If validators with over 25% restart nodes while transfers flow, the bridge stops until operators clear it.
*Proof:* `TestAuditNodeBehindRaisesAlarm` ([Go proofs](proofs/oracle_audit_test.go.txt)). *Fix:* check that the node is in sync, and need several readings.

<a id="m-13"></a>
### M-13 Oracle: junk votes and free transfers slow every duty
**One validator (votes) or anyone (transfers).** `runner.go:285-309, 407-430`.
Every open vote and transfer is read again, one by one, about every 3 seconds, before signing and before the pause vote. Thousands of them would stretch one pass to minutes. Found by reading, **not measured**; one reviewer said Low.
*Fix:* the vote limit from H-2, a minimum fee, reads in batches, and the pause check first.

<a id="m-14"></a>
### M-14 A set update sent to the old BNB contract splits the two sides
**Any listed relayer, or an honest one at a bad moment; only around a migration.** `BridgeMinter.sol:272`; oracle `relay.go:549`.
After a migration the old contract refuses every action, except a validator set update. If a signed one arrives there just after the migration, SteemVM counts the new set, while the new BNB contract keeps the previous one and can never
take a later update. Transfers go on only as long as enough members of the previous set keep signing.
*Way out today:* the previous set, with 75%, signs the update for the new contract by hand. *Proof:* `test_setUpdateOnMigratedMinterSplitsTheSets`. *Fix:* refuse set updates once `migratedTo` is set; the oracle should check it too.

---

<a id="low"></a>
## Low

| ID | Who | Finding | Proof | Fix |
|---|---|---|---|---|
| L-1 | Listed relayers | Pausing on BNB needs a listed relayer, though the signatures already prove the decision. With none available, 67% to 74.99% can't pause (`BridgeMinter.sol:405`) | `test_L01_…` | Let anyone carry a pause |
| L-2 | 75% | A migration drops the pause, the 24-hour window and waiting raises (`BridgeMinter.sol:199`). One reviewer rated the pause part Medium; validators can pause the new contract again | `test_L02_…`, `test_P13_…`, `test_lead_migrationLosesPauseAndDailyWindow` | Copy them, or document it |
| L-3 | 75%, by mistake | A daily limit of 2^255 or more turns negative and stops all payouts, on both sides (`BridgeMinter.sol:263`, `SvmBridgeCustody.sol:133`) | `test_L03_…`, `test_L4_…`, `test_F5_…` | Refuse values above `type(uint128).max` |
| L-4 | One relayer | A pause that passed but was never carried stays usable on BNB for ever | `test_L04_…`, `test_F3_…` | An end time in signed actions |
| L-5 | One relayer | A vote that expired on SteemVM can still pass on BNB once its signers hold enough weight | `test_L1_…`, `test_F4_…` | Same |
| L-6 | Growth | Migration gas grows with every token and reaches BNB's limit per transaction at about 90 tokens (calculated) | `test_L05_migrationGas` | A token limit, or migrate in steps |
| L-7 | Growth | A set update needs too much gas from about 70 validators (13 on mainnet today; 100 is the maximum). Two reviewers said Medium | `test_M8_setUpdateGas`, `test_P16_…` | A lower gas margin in the oracle now; packed storage |
| L-8 | One validator, or by chance | The last relayer that leaves is locked out until another joins (`SvmBridgeHub.sol:669`) | `test_L2_…` | Let it carry its own removal |
| L-9 | One stolen bridge key | It can redirect and take that relayer's fees (`SvmBridgeHub.sol:453, 483`) | `test_L3_…`, `test_P17_…` | Only the operator key may change the payee |
| L-10 | Anyone | 1 STEEM a day holds back a transfer of exactly the full daily limit | `test_P11_…` | Allow at most half the limit per transfer |
| L-11 | Anyone with the cap in funds | Transfers with no fee fill the cap at once (`SvmBridgeHub.sol:213`) | `test_P12_…` | A minimum fee |
| L-12 | 75% of the stake in one block | A new set can activate itself on SteemVM though nobody signed it (`SvmBridgeHub.sol:427`) | `test_P15_…` | Require the set's signatures to have reached 75% |
| L-13 | 75% | A vote that a newer one overtook blocks its exact value for ever. Same cause as H-3 | `test_P18_…` | As H-3 |
| L-14 | A relayer | A set update in the very block of a jailing drops that validator without its grace period (`SvmBridgeSets.sol:167`) | None, by reading | Count a jailed validator that is still bonded |
| L-15 | One RPC provider | *Oracle:* a relayer drops a pause when one of its two providers claims it's done; a pause also counts against the daily BNB budget | `TestAuditOneProviderStopsAPause` | A pause should need neither |

<a id="informational"></a>
## Informational

| ID | Note |
|---|---|
| I-1 | Two low-rated solc 0.8.28 optimizer bugs can't be ruled out by reading. All tests give the same result without the optimizer and with 0.8.39, which fixes one of them |
| I-2 | The hub is 758 bytes below the size limit, so fixes there need space first |
| I-3 | `stakesNow` reads at most 500 bonded validators |
| I-4 | Small weight changes add up over many validators, so "75% of all stake" is approximate |
| I-5 | The net daily limit really means "limit plus what came in during the last day". After a large return drops out of the window, deliveries can wait up to a day |
| I-6 | Tokens whose issuer can freeze accounts can strand a transfer or the whole vault. Check this before a listing vote |
| I-7 | Settings accept odd values: a minimum above the daily limit, or a limit of 0, which also closes the way home |
| I-8 | Some SteemVM contracts aren't refused as recipients. Tokens sent there are lost to the sender |
| I-9 | The constructors don't check hub, custody, chain ID or delays |
| I-10 | For long names the permit domain uses the symbol. Apps should read `eip712Domain()` |
| I-11 | `retire()` also blocks open payouts and fees. The phase 2 upgrade must pay them |
| I-12 | *Oracle:* with the minimum of three RPC providers, two lying ones are a majority and can forge returns within the daily limits. Voters must check who is behind each provider |
| I-13 | *Oracle, by reading:* after a migration, a waiting set isn't signed again until a restart; a vote that passed gets no more signatures during a handover |
| I-14 | A stale comment in `foundry.toml` ("shanghai"), and `install-deps.sh` doesn't notice changed files in the libraries |

---

## Tool results

### Fuzzing
One harness drives both sides of the bridge: users, validators and relayers act in random order, with badly behaving ones among them, and 21 rules are checked after every step.
These rules cover accounting, double payment, weights, limits, waiting times, strangers, and whether the validators can still pause, unpause, pay and migrate.

| Run | Calls | Result |
|---|---|---|
| Medusa, known problems avoided, 25 minutes | 683,157 | **No rule broken** |
| Echidna, known problems avoided, 25 minutes | 198,480 | **No rule broken** |
| Foundry, known problems avoided | 225,000 | **No rule broken** |
| Medusa, nothing avoided, 10 minutes | 46,504 | 4 rules broken |
| Echidna, nothing avoided, 10 minutes | 45,960 | 2 rules broken |
| The project's own invariant test, 1,000 runs of 500 steps | 500,000, of which 227,016 reverted | Passes |

- **Every broken rule was traced** to H-2, H-3, M-1 or L-2. No run broke a rule on accounting, double payment, weights, waiting times or strangers. The daily limit broke only across a migration (L-2).
- **"Known problems avoided"** means that the harness stays away from those steps, because they would hide everything else. So these runs say nothing about states behind them.
- **Does it catch bugs?** 14 were planted, one at a time. Medusa caught all 14. Echidna was tried on 5 and caught those.
- **Does it get deep?** Both reached about 92% of the contract lines, and each of 27 important steps.
- **M-14 was not found by random runs.** It came from writing the harness, and is proven by a fixed sequence.

A clean result is not proof. Both chains ran in one simulated chain with a stand-in for staking. Unusual tokens, chain reorganisations, exactly 75% of the validators taking part, and the oracle were not
fuzzed. [Details, seeds and coverage](reviews/5-fuzzing.md), [harness](fuzz)

### Slither
97 results, **no vulnerability**: 43 false positives and 54 accepted. [Reason for each one](raw/slither-triage.md), [original output](raw/slither.txt). All ERC-20 and ERC-2612 checks pass for `WrappedToken`.

### Halmos
Proven for any values within the stated limits:
- **Minter:** a pause needs 6,700 and a delivery 7,500; repeated or badly ordered signers and a wrong set never pass; a new set is always well formed (exactly 3 validators, up to 3 signatures).
- **Custody:** only the controller moves funds; a release never exceeds the balance or the daily limit; a raise never counts before its 48 hours.
- **Vault and wrapped tokens:** only the controller or minter acts.

To check the proofs themselves, ten bugs were planted. The matching proof caught nine; another proof caught the tenth.

**Not proven:** the 24-hour window at any second (hourly steps are proven), and weights for more than one validator. Those ran out of time and were tested by brute force instead. The hub wasn't covered.
The proofs cover the source without the optimizer, not the deployed bytecode. [Details](reviews/4-formal-and-static.md)

### Mutation testing
How many small, deliberate mistakes in the contracts do the tests notice?

| Tests | Caught, of 1,134 |
|---|---|
| The project's 89 tests | 903 (80%) |
| With the new tests from this audit | 1,099 (97%) |

Of the 231 that got past the existing tests, 196 showed a missing test. Those tests are now written (`Missing*.t.sol`), and the contracts were right in every case. The other 35 change nothing that matters, or can't be seen with a stand-in for staking. [Full list](raw/mutation-survivors.md)

### Coverage
Existing tests: 97% of lines, 74% of branches. With the new ones: 99% and 98%.

### Build
Library commits match the official releases, and the compiler matches its official hash.

## Specification
Thirteen rules in `SPEC.md` are not met or described wrongly; the full table is in [review 3](reviews/3-protocol.md#spec-conformance-rules-not-met-or-described-wrongly). The most important are "at most one daily limit" after a key theft (H-4), "a pause cancels every raise" (M-7),
"a recipient only blocks its own payout" (H-1), and "a transfer over a limit waits" (M-8).

## Checked, no problem found
- Signatures: malleability, zero address, order, duplicates, wrong set; replay between chains, contracts, sets and kinds of message
- Paying a return or delivering a withdrawal twice, also after a migration
- Accounting of locked funds, fees and rewards
- Reentrancy through recipients and tokens; tokens that take a fee, call back or return nothing
- Vote counts across set changes and key changes; key registration
- Both chains agreeing on token addresses, IDs and decimals
- An old BNB contract has no power after a migration

## What this audit does not cover
- **It is not independent,** as said at the top.
- The Python and JavaScript oracles, the deployment tool and scripts, the chain itself, and OpenZeppelin's code, which was taken as correct.
- The Go oracle was read only where a contract depends on it.
- The real staking precompile. All tests use a stand-in, so real gas costs are higher and jail timing is untested.
- Reorgs and transaction order on a live BNB node. These come from reasoning.
- Whether the deployed testnet bytecode matches this source.
- Whether the validators, limits and stake are economically safe. At the last check (22 December 2026) all bonded stake was worth about $5,100.

## Suggested order of fixes
1. **H-3 and M-1:** small changes to the hub's vote rules
2. **H-2, M-2, M-11:** separate numbers for pause and unpause, numbers given when a vote passes, a limit on open votes
3. **H-1:** a fixed gas allowance for payouts, plus limits in the oracle
4. **H-4 and M-5:** a delay on set changes, and a right to pause for the previous set
5. **M-3, M-4, M-6 to M-10, M-12 to M-14**, then the Low findings
6. Turn the proofs into regression tests, deploy again to a testnet, and repeat this audit on the new code
7. **An independent audit before mainnet**

The fixes to the hub and `BridgeMinter` need new contracts. No upgrade of the existing ones is possible, by design.

## Files
| | |
|---|---|
| [`reviews/`](reviews) | The five reviewers' own reports, unedited except for local file paths. Their IDs and some ratings differ from this report, which is the final word |
| [`raw/`](raw) | Tool output |
| [`test/audit/` at `6f3e5d4`](https://github.com/blazeapps007/evm-bridge/tree/6f3e5d4436cca4af65fbc77610ab39c62c860c23/test/audit) | All proofs and new tests. Run `./forge.sh test --match-path "test/audit/*"` |
| [`../../audits/2026-12-23-internal/fuzz/`](fuzz) | The fuzzing harness, with instructions |
