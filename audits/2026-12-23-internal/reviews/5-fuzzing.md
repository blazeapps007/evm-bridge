# Fuzzing the SteemVM – BNB bridge contracts

Stateful property fuzzing of the whole bridge: hub, sets, RPC list, token list and custody on the SteemVM side, minter, vault and wrapped tokens
on the BNB side. Contracts at commit b98609c, main repository at 9d29a29. The contracts were not changed.

The harness is in [`fuzz/`](../fuzz) (how to run it: its `README.md`). The proofs are in
[`test/audit/FuzzFindings.t.sol`](https://github.com/blazeapps007/evm-bridge/tree/6f3e5d4436cca4af65fbc77610ab39c62c860c23/test/audit/FuzzFindings.t.sol) and run on the unchanged contracts:

    ./forge.sh test --match-contract FuzzFindingsTest -vv      # 9 passed

## Findings

| ID | Title | Severity | Who |
|---|---|---|---|
| FUZZ-01 | A second pause during the unpause wait locks the bridge for good | High | 75% and 67% acting normally |
| FUZZ-02 | One validator can stop every vote, pause included, from reaching BNB | High | one validator of any weight |
| FUZZ-03 | A set update carried to the old minter after a migration splits the validator sets | Medium | any relayer, or bad timing |
| FUZZ-04 | A stray half-voted pause makes the next pause stop only SteemVM | Medium | one validator of any weight |
| FUZZ-05 | A migration ends a pause on BNB without an unpause vote | Medium | 75%, or nobody on purpose |
| FUZZ-06 | A migration restarts the 24-hour window of the daily limits | Low | 75%, or nobody on purpose |
| FUZZ-07 | A passed vote that a newer one replaced blocks its value for good | Low | 75% acting normally |
| FUZZ-08 | A daily limit of 2^255 or more stops all payouts | Low | 75%, by mistake |
| FUZZ-09 | One validator can grow the RPC list without limit | Low | one validator of any weight |

FUZZ-01 and FUZZ-02 were found by reading the code while the harness was written; random runs of the harness then hit both. FUZZ-04 was found by
random runs of the harness. FUZZ-03, 05 and 06 come from properties written for the harness: random runs hit 05 and 06, and a fixed sequence of the
harness's own actions shows 03, which random runs did not reach. FUZZ-07 to 09 come from reading.

### FUZZ-01 A second pause during the unpause wait locks the bridge for good

**High.** Who: nobody has to be malicious. It takes a normal pause (67%), a normal unpause vote (75%) and a second pause (67%) during the
48 hours, which is what the wait is for.
Where: `src/SvmBridgeHub.sol` `_open` (661) and `_checkNewAction` (649–650); `applyVote` (UNPAUSE, `createdAt < pausedAt`).

`_open` counts an action as open for ever once it has passed (`a.passedAt != 0`) until it is applied or carried. After a second pause the first
unpause can never be either: the hub refuses it with `Expired` because it is older than the pause, and BNB refuses it with `StaleNonce` because the
second pause has a higher nonce in the same group. The hub allows only one open action for the same (kind, target, value), and an unpause has no
target or value to vary, so every new unpause vote is refused with `AlreadyDone`. Transfers stay stopped and everything in custody and in the vault
stays locked.

Scenario: pause; 75% vote to unpause; 24 hours later pause again. In the test, 100% of the validators then try for a year.

Way out without new contracts: 75% call `confirmActions` for the old unpause, which claims, falsely, that BNB carried it. That marks it carried and
a new vote is possible. The oracle can't do this.

Proof: `test_repauseLocksTheBridgeForGood`, passes. Harness: property `echidna_live_unpause`, code 40 (5 of 1,500 random runs in Foundry).
Medusa hit a milder variant (code 41): if the unpause vote is opened in the same second as the second pause, SteemVM accepts the old unpause and BNB
refuses it. One more pause and unpause repairs that (`CodesTest.test_sameSecondCanBeRepaired`).
The existing test `test_repauseRestartsTheWait` goes through the same states but doesn't try a new vote.

Fix: in `_open`, treat an UNPAUSE with `createdAt < pausedAt` as closed. Also treat any action with a nonce at or below `_lastApplied` of its group
as closed, which fixes FUZZ-07. Add the test.

### FUZZ-02 One validator can stop every vote, pause included, from reaching BNB

**High.** Who: one validator of any weight (weight 1 of 10000 in the test). Cost: gas for 257 transactions.
Where: `src/SvmBridgeHub.sol` `signAction` (285; no limit per validator) and `src/BridgeMinter.sol` `_action` (619; `MAX_NONCE_JUMP`, 89).

Any validator may open votes, and each takes the next nonce. BNB accepts a nonce at most 256 above the highest it has seen. 257 junk votes that
never pass push the next nonce past that limit. From then on BNB refuses every action with `StaleNonce`: pause, unpause, limits, tokens, relayers and
migration. SteemVM still pauses. The numbers BNB would accept all belong to junk votes, and they can only pass if 75% vote for junk.

Way out: 67% sign a pause with a low nonce outside the hub and send it to BNB themselves. The test shows this works, but neither the hub nor the
oracle supports it.

Proof: `test_oneValidatorDisablesPauseOnBNB`, passes. Harness: `echidna_live_pause` (code 31), `echidna_live_unpause` (41),
`echidna_live_migration` (80), `echidna_live_relayer` (21).

Fix: allow each validator only a few open votes (for example 3), and give actions that go to BNB their own counter, or only number an action when it
passes. A limit per validator alone still leaves `validators × limit` expired votes per week, so keep the total well below 256.

### FUZZ-03 A set update carried to the old minter after a migration splits the validator sets

**Medium** (the effect is a lasting stop, the time window is narrow). Who: any listed relayer on purpose, or an honest one by bad timing.
Where: `src/BridgeMinter.sol` `updateValidatorSet` (272) doesn't check `migratedTo`, while `_action` (615) does.

If a set update is signed when the migration ends, the old minter still accepts it. The new minter copied the previous set in `adopt()`. The hub still
follows the old minter until the migration is confirmed, so the validators confirm the update truthfully. Then SteemVM counts set 2 while the
new minter holds set 1. The next update has nonce 3 and the new minter only takes 2; set 2 can't be signed again on the hub, because it is active and
no longer pending. BNB keeps following set 1 for good. Transfers go on only as long as enough members of set 1 keep signing.
The Go oracle's `setJob` (`oracle/go/evmbridge/relay.go`, 549) doesn't check `migratedTo` either.

Way out: members of set 1 with 75% sign set 2 for the new minter outside the hub (shown in the test).

Proof: `test_setUpdateOnMigratedMinterSplitsTheSets`, passes. Harness: `echidna_validator_sets_in_step`, sequence `KnownTest.test_setsSplit`.

Fix: `if (migratedTo != address(0)) revert Migrated();` in `updateValidatorSet`.

### FUZZ-04 A stray half-voted pause makes the next pause stop only SteemVM

**Medium** (up to 7 days, and it can be repeated). Who: one validator of any weight.
Where: `src/SvmBridgeHub.sol` `_checkNewAction` (649–650); `src/BridgeMinter.sol` `_group` and `_action` (619).

While the bridge is paused, one validator opens a second pause vote. The unpause that follows gets a higher nonce. The next real pause can't
be a new vote, because one is open, so everybody joins the old one. SteemVM pauses, but BNB refuses the pause (`StaleNonce`: older than the
unpause) and goes on minting and burning. Only then is a second pause vote possible. An oracle in alarm doesn't start it: `votePause`
(`oracle/go/evmbridge/runner.go`, 666) returns as soon as the hub is paused.

Proof: `test_staleOpenPauseCannotReachBNB`, passes. Harness: `echidna_live_pause`, code 31, found by random runs.

Fix: when an unpause is created or applied, treat open pause votes with a lower nonce as closed. In the oracle, vote again while BNB isn't paused.

### FUZZ-05 A migration ends a pause on BNB without an unpause vote

**Medium** (a safety function silently ends; it needs a migration in progress). Who: a pause voted in the last 7 days of a migration; any
relayer then ends the migration.
Where: `src/BridgeMinter.sol` `adopt` (199) and `applySetting` (352–358).

`applySetting` ends a migration while paused, and `adopt` doesn't copy `paused`. The replacement starts running: it delivers withdrawals that are
already signed and takes returns, without the 75% vote and the 48-hour wait that ending a pause otherwise needs. SteemVM stays paused.

It may be useful that a migration can end during a pause, as a way out of a broken contract. Then the replacement should still start paused.

Proof: `test_migrationDropsThePauseOnBNB`, passes. Harness: `echidna_pause_survives_migration`.

Fix: copy `paused` and `pausedAt` in `adopt`, or refuse to finish a migration while paused.

### FUZZ-06 A migration restarts the 24-hour window of the daily limits

**Low.** Where: `src/BridgeMinter.sol` `adopt` (199); the window `_net` isn't copied. Two full daily limits can be delivered on BNB within one day, once
per migration. Custody on SteemVM keeps its own window, so payouts there stay limited.

Proof: `test_migrationResetsTheDailyLimit`, passes. Harness: `echidna_daily_limit_holds_across_migration`.

Fix: copy the current sum per asset in `adopt`, or say in the specification that a migration restarts the window.

### FUZZ-07 A passed vote that a newer one replaced blocks its value for good

**Low.** Same cause as FUZZ-01. Two votes for one setting pass; the newer is applied and carried first. The older can never be applied, stays "open", and
that exact value can never be voted for again. One unit more works, so this is only confusing.

Proof: `test_replacedValueCannotBeVotedAgain`, passes. Fix: see FUZZ-01.

### FUZZ-08 A daily limit of 2^255 or more stops all payouts

**Low.** Where: `src/BridgeMinter.sol` 263, `src/SvmBridgeCustody.sol` 133: `int256(dailyLimit)`. "No limit" written as the largest number becomes −1, and
every delivery and payout fails with `DailyLimitExceeded`. It is repaired by voting a sensible limit, which counts as lowering and works at once.

Proof: `test_hugeDailyLimitStopsEverything`, passes. Fix: refuse values above `type(int256).max` when the vote is created.

### FUZZ-09 One validator can grow the RPC list without limit

**Low.** Where: `src/SvmBridgeHub.sol` `describeRpc` (359), `src/SvmBridgeRpcs.sol` `providersWithout` (61). Any validator can record any number of addresses,
and nothing removes them. A vote to remove an address walks through the whole list: over 4 million gas for each 1,000 entries. With enough
entries no address can be removed any more. No funds are at risk.

Proof: `test_rpcListGrowsWithoutLimit`, passes. Fix: limit entries per validator, or only walk through active ones.

### Notes

- While the bridge is paused, validator set updates stop too. If more than 25% of the weight leaves for good during a pause, nobody can unpause.
- Between the end of a migration on BNB and its confirmation on SteemVM, a pause voted on the hub is signed for the old minter and can't reach the
  new one. Both need several rare events at once; not proven with a test.

## What was run

Versions: Echidna 2.4.0, Medusa 1.5.1, forge 1.5.1-stable (b0a9dd9), solc 0.8.28, via_ir, optimizer_runs 1, cancun: the settings the contracts are
built with. One Echidna or Medusa call can be a whole procedure with many contract calls. Sequence length 120, 3 workers each.

| Run | Time | Calls | Seed | Result |
|---|---|---|---|---|
| Medusa, known problems avoided | 25 min | 683,157 | not shown by Medusa | no failure |
| Echidna, known problems avoided | 25 min | 198,480 | 7215183055487124566 | no failure |
| Foundry random runs, known problems avoided, 1,500 × 150 steps | 8 min | 225,000 | 2026 | no failure |
| Medusa, nothing avoided | 10 min | 46,504 | – | 4 properties fail |
| Echidna, nothing avoided | 10 min | 45,960 | 5677861722094233936 | 2 properties fail |
| Foundry random runs, nothing avoided, 1,500 × 150 steps | – | 225,000 | 99 | 5 properties fail |
| Medusa, reach claims | 8 min | 133,698 | – | all 27 claims broken, as they should be |
| Echidna, reach claims | 8 min | 8,280 | 6249197943706479665 | all 27 claims broken, as they should be |
| Existing `InvariantTest`, 1,000 runs × depth 500 | 5 min | 500,000 (227,016 reverted) | 0x5e11 | passes |

An Echidna seed doesn't repeat a run that was stopped by time. The Foundry run with seed 99 used a slightly earlier version of the harness.

**Every failure was traced to a known cause:**

| Property | Failed in | Cause |
|---|---|---|
| `live_pause` | Medusa, Foundry | FUZZ-02 (the shrunk sequence is three spam actions and a pause), FUZZ-04 |
| `live_unpause` | Medusa, Foundry | FUZZ-01, FUZZ-02 |
| `live_relayer` | Medusa, Echidna, Foundry | FUZZ-02 |
| `live_migration` | Foundry | FUZZ-02 |
| `pause_survives_migration` | Medusa, Echidna, Foundry | FUZZ-05 |

`daily_limit_holds_across_migration` failed once in another Foundry run (seed 77), from FUZZ-06. No run broke an accounting, threshold, limit, timelock or
stranger property.

**Avoided in the "known problems avoided" runs:** a pause while an unpause vote is open; more than 200 votes ahead of BNB; half-voted pauses; and the two
migration properties (FUZZ-05, FUZZ-06), which are not reported there. Those runs therefore say nothing about states behind these actions.

### Does the harness get deep?

Successful steps in the 1,500 Foundry runs with seed 2026, and in how many runs each happened:

| Step | Times | Runs | | Step | Times | Runs |
|---|---|---|---|---|---|---|
| Bridge out | 6,375 | 1,393 | | Pause on SteemVM / BNB | 5,691 / 1,845 | 1,470 / 1,105 |
| Return or deposit on BNB | 5,888 | 1,366 | | Unpause on SteemVM / BNB | 2,913 / 2,411 | 1,346 / 1,273 |
| Delivery on BNB | 3,815 | 1,315 | | Set update complete | 1,784 | 1,074 |
| Payout on SteemVM | 2,681 | 1,156 | | Raise or migration finished on BNB | 447 | 386 |
| Action carried to BNB | 2,776 | 1,275 | | Migration complete | 397 | 344 |
| Fees claimed | 730 | 564 | | Relayer removed | 580 | 499 |
| Each of the 7 liveness procedures | 2,312 to 2,491 | 1,174 to 1,245 | | Raise in effect on SteemVM | 50 | 49 |

Raises on SteemVM and dropped relayers (39) are the least tested steps.

Lines of the contracts reached (constants and declarations count as lines):

| Contract | Medusa | Echidna |
|---|---|---|
| BridgeMinter | 85.1% | 86.3% |
| BridgeVault | 100% | 100% |
| SvmBridgeHub | 94.3% | 95.4% |
| SvmBridgeCustody | 93.0% | 93.5% |
| SvmBridgeSets | 95.5% | 95.9% |
| SvmBridgeTokens | 86.2% | 88.9% |
| SvmBridgeRpcs | 88.9% | 86.7% |
| Total with libraries and wrapped token | 91.7% (788 of 859) | 92.3% (865 of 937) |

The lines I looked up among those not reached are declarations, functions that only read, a few refusals, `describeRpc`, `retire` and `setController`.

### Does it catch bugs?

14 bugs were planted in copies of the contracts, one at a time. **Medusa caught 14 of 14** within 240 seconds each. Echidna was tried on 5 and caught
5 of 5 in 180 seconds each. A bug counts as caught only if a named property failed after real calls.

| Planted bug | Property that failed | Medusa calls | Echidna calls |
|---|---|---|---|
| 01 withdrawal delivered twice | once, accounting | 961 | |
| 02 return paid twice | once, accounting | 9,316 | 10,800 |
| 03 custody ignores the daily limit | caps and limits | 23,918 | |
| 04 a signer counts twice | thresholds, pause | 492 | |
| 05 threshold 7000 instead of 7500 | thresholds (Echidna also: accounting, fees) | 148 | 10,800 |
| 06 wrapped token not burned | accounting | 9,917 | 11,280 |
| 07 reward not taken from the pool | fees | 286 | 13,800 |
| 08 weights can exceed 10000 | live set update | 6,131 | |
| 09 a pause doesn't cancel raises | 48-hour wait | 11,870 | |
| 10 a stranger can pay out | strangers, accounting | 18,916 | |
| 11 unpause without waiting | pause, thresholds | 23,658 | |
| 12 the hub gives a set a nonce BNB refuses | live set update | 981 | |
| 13 a migration forgets deliveries | once, accounting | 23,601 | |
| 14 payouts expire | live payout | 3,133 | 16,680 |

Calls are the total when the run ended, not when the bug was found. Number 08 was caught because BNB refuses the set, not by the property on weights.

### Mistakes in the harness that were found and fixed

- An earlier version missed bugs 06 and 07 in Medusa after more than 100,000 calls. Medusa takes the value of a pranked call from the caller, which
  had no coins, so every step that sends STEEM failed. The harness now holds coins. Medusa results from before that fix are not used here.
- An earlier version of the harness missed bugs 01 and 03, because random picks rarely hit a transfer that was ready. It now prefers those.
- Early lists showed bugs 04 and 05 as caught after 0 calls. Medusa prints its counter only every 3 seconds; the logs show failing sequences of 3 to 69
  calls. Both were run again and the script now asks for real calls and a named property.
- Echidna's final "Total calls" falls back to 0 when it ends while shrinking. The highest count in its log is given instead.
- Echidna refuses a seed together with a time limit, and two Medusas in one folder collided at the start. Both runs had not started and were repeated.
  `run.sh` now reports a run that did not start.
- Two false alarms: votes that the harness didn't record, and a raise queued in the same second as a pause.

## Checked, no problem found

In every state these runs reached:

- Wrapped supply plus transfers in flight equals what is locked, per asset and side, including a token from BNB.
- Custody and vault hold at least what is locked plus fees; owed fees plus reward pool never exceed the fees held.
- No withdrawal delivered twice and no return paid twice, also across migrations and with old or repeated data.
- Caps and 24-hour limits hold on each contract; raises wait 48 hours.
- Weights sum to 10000, with sorted and unique signers.
- Every delivery, payout, action and set update had its threshold. Groups below it, strangers and single relayers changed nothing they may not.
- Apart from FUZZ-01 to 04, validators with 100% of the weight could always pause, unpause, change the set, deliver, pay out, migrate and add a
  relayer within a fixed number of steps and waits.

## What this does not show

- Fuzzing is no proof. It shows that these runs did not break these properties; rare states may be missed.
- Liveness assumes that all validators still have their keys and take part. With exactly 75% it was not tested.
- The harness puts both chains in one EVM, and `BridgeMinter` reads a constant chain ID there (two places). Differences between the two chains, real chain
  IDs in the signatures, reorgs and gas prices are not covered. Gas limits of real blocks are not checked either.
- Staking is a mock. The real precompile, its rounding and its failures are not tested.
- The Go oracle was read only where a finding touches it. Its behaviour is not fuzzed.
- `retire()`, `setController()` and `describeRpc()` are only tried by a stranger, never with success, so what follows them is untested. FUZZ-09 comes from a Foundry test.
- Tokens that take a fee on transfer, change balances, call back or block addresses are not used.
- FUZZ-03 has a deterministic proof, but no random run reached it.
- Limits of 2^255 or more are not generated by the harness (FUZZ-08 comes from a Foundry test).

