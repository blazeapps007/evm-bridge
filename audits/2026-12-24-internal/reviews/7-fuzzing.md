# Fuzzing of both sides together

Contracts at commit `5e6043c`, unchanged. **Later changes to `src/` are not covered:** run the harness again on them.
Harness, planted bugs and instructions: [`fuzz/`](../fuzz). Tests for the findings: [`Fuzz.t.sol`](../../../test/audit/Fuzz.t.sol).

In the [main report](../README.md) FUZZ-1 is L-18, FUZZ-2 is L-17 and FUZZ-3 is I-33.

**Result: nothing serious.** No sequence broke backing, payouts, fees, limits, waits, thresholds or upgrades, and from every state the fuzzers
reached, validators with just over 75% could still pause, unpause, change the set, upgrade both sides, deliver and pay out. Three small
problems with open votes came up (one Low, two Informational), each with a way out.

## Findings

### FUZZ-1 An unpause that isn't carried to BNB within 14 days can't be voted again

**Low.** Who: nobody on purpose; it takes every messenger failing to carry it for 14 days.
`src/SvmBridgeVotes.sol:271`, `src/BridgeMinter.sol:112`.

An unpause takes effect on SteemVM until 21 days after it was proposed, but BNB takes it only for 14. Once SteemVM is running again,
`propose` refuses an unpause for the same pause (`NotPaused`), because it only allows one for a pause SteemVM doesn't know. The specification
says pausing and unpausing are always possible.

Scenario: pause on both sides; the unpause passes and is applied on SteemVM; no messenger carries it for 14 days. BNB then refuses it (`Expired`),
and the command `bridge unpause`, which names the latest pause of either side, is refused too. BNB stays paused.

Way out: a vote that names a later number (`pauseNonce + 1`) passes and lifts BNB's pause, but the operator command can't make one. With
the commands alone, validators pause again and unpause again, which costs another 48 hours (or 90%).

Proof: `test_FUZZ1_unpauseNotCarriedInTime` and, for the second way out, `test_FUZZ1_pausingAgainAlsoWorks`. Both pass on the unchanged contracts.
Fix: let the command name `latest + 1` when SteemVM is already running, and document it. No contract change is needed.

### FUZZ-2 An upgrade voted between the two pauses is refused on BNB, and its code can't be voted again for 21 days

**Informational.** Who: nobody on purpose; bad timing. `src/BridgeMinter.sol:372`, `src/SvmBridgeVotes.sol:110`.

A pause reaches BNB a little after SteemVM. BNB refuses every upgrade proposed before the pause *arrived*, SteemVM only those proposed before its own.
An upgrade of the minter or vault proposed in between is refused on BNB for good, but SteemVM still counts the vote as open, so the
same code can't be proposed again (`AlreadyDone`) until it is 21 days old.

Way out: deploy the same code once more; the new address is a new vote. Proof: `test_FUZZ2_upgradeBetweenTheTwoPauses`, passes.
Fix: say in the operator guide: propose upgrades only after the pause is on both sides, and if one is refused, deploy a second copy.

### FUZZ-3 An unpause can name a pause that never existed, and blocks pausing for the rest of that second

**Informational.** Who: 75%, or a mistyped value that 75% sign. `src/SvmBridgeVotes.sol:133`, `:225`, `:267`.

The value of an unpause may be any number whose time isn't in the future. When 75% sign one with the present second and a high number, a pause proposed in the
same second counts as already lifted and takes no signatures (`Expired`). From the next second on pausing works. A block takes about 6
seconds, so a second try succeeds. Proof: `test_FUZZ3_oddUnpauseBlocksPausesOfThatSecond`, passes.
Fix: none needed; or let `timeOf(value)` be at most `block.timestamp - 1`.

## What was run

Tools: Echidna 2.4.0, Medusa 1.5.1, Foundry 1.5.1, solc 0.8.28 with the contracts' own settings (via_ir, 1 optimizer run, cancun). The fuzzed code differs
from the deployed code in one point: `block.chainid` is `uint256(56)` in the minter, since both chains share one EVM. The tests above run on
the unchanged code. The Foundry runs of the harness and the planted bugs were built without the optimizer, to save time.

The harness was improved three times, whenever a planted bug showed a blind spot. "Final" is the version in the folder.

| Harness | Tool | Calls | Sequence | Seed | Time, workers | Result |
|---|---|---|---|---|---|---|
| **final** | **Medusa** | **109,654** | 120 | random | 25 min, 2 | **no rule broken** |
| **final** | **Echidna** | **38,160** | 120 | 974706123711961280 | 25 min, 2 | **no rule broken** |
| **final** | **Foundry invariants** | **300,000** | 500 | 20261226 | 29 min, 1 | **no rule broken** |
| before | Foundry invariants | 350,000 | 500 | 20261225 | 30 min, 1 | no rule broken |
| before | Medusa | 292,408 | 120 | random | 45 min, 2 | no rule broken |
| before | Echidna | 102,240 | 120 | 721895829115013781 | 45 min, 2 | no rule broken |
| before | Medusa | 247,671 | 120 | random | 45 min, 2 | no rule broken |
| before | Foundry invariants | 250,000 | 500 | 20261224 | 20 min, 1 | no rule broken |
| none | The project's own `test/Invariant.t.sol`, real settings | 500,000 (1,000 runs) | 500 | 20261224 | 12 min, 1 | passed; 319,861 calls were refused, as that test expects |

Echidna's and Medusa's final runs made fewer calls than the earlier ones: they were shorter and the computer was busy with other runs at the same time. Medusa doesn't print its
seed. To show the depth, Echidna also searched for 65 successful steps the harness counts (each must be reached at least once): 64 of 65 in 20,640 calls (final harness, seed 5817276996073710762). It missed only dropping a jailed messenger, which Foundry's random runs reach.

One failure turned up in the first Foundry run and it was the harness's own: a liveness run started with the largest possible
number overflowed (`Harness 1005`). Fixed. In an early random run an unpause for an odd number blocked a pause in the same second; that is FUZZ-3, and the
liveness runs now try again one block later.

## Does the harness catch bugs?

29 bugs were planted one at a time and searched for with Medusa, at most 400 seconds each. **All 29 were caught.** "Before" is the first run with an older
harness, at most 240 seconds. A rule in brackets is a second one that broke in the same step.

| Planted bug | Before (calls) | Now, after calls | Caught by (rule, code) |
|---|---|---|---|
| 01 BridgeMinter.deliver no longer checks whether an id was delivered | caught (695) | 1,436 | Once 1 (Accounting 0) |
| 02 SvmBridgeHub.payOut doesn't remember that a return was paid | caught (3,598) | 251 | Once 2 (Accounting 3) |
| 03 Custody releases more than the daily limit | missed (15,786) | 16,201 | Limits 5 |
| 04 The minter counts one signer's weight as often as its signature is repeated | caught (2,138) | 761 | Threshold 32 (Accounting 0) |
| 05 The hub accepts 7000 instead of 7500 for confirmations and votes | caught (124) | 111 | Threshold 4 |
| 06 Custody doesn't burn a wrapped token that leaves SteemVM | caught (815) | 1,887 | Accounting 3 |
| 07 The validators' share of the bridge fee also goes to the messenger | caught (203) | 1,859 | Fees 12 |
| 08 The minimum weight of 1 isn't taken from the largest member, so weights sum to more than 10000 | caught (4,348) | 4,018 | LiveSet 52 |
| 09 A pause on SteemVM doesn't cancel limit raises that are waiting | false alarm (4,442) | 1,138 | Timelocks 8 |
| 10 Anyone can send a payout | caught (16,352) | 3,821 | Strangers 101 |
| 11 BNB lets 7500 unpause at once, without the 48 hours or 9000 | caught (11,744) | 902 | Threshold 6 |
| 12 Liveness: the hub gives a new validator set a nonce the minter won't take | caught (1,089) | 463 | LiveSet 52 |
| 13 BNB runs new code at once, without the 48 hours | caught (20,516) | 1,658 | Upgrades 10 |
| 14 Liveness: a payout is refused 24 hours after the return is final | caught (3,039) | 4,112 | LivePay 83 |
| 15 A pause on BNB doesn't delete a waiting upgrade | missed (22,404) | 294 | Upgrades 6 |
| 16 A pause on BNB doesn't delete a waiting validator set | caught (656) | 1,236 | Timelocks 18 (SetsInStep 3) |
| 17 The dollar minimum is worked out but not used | caught (128) | 526 | Minimum 2 |
| 18 A recipient can claim the same STEEM again | caught (15,508) | 4,877 | Payouts 13 (Balances 0) |
| 19 Custody no longer checks that enough gas is left for a payout, so a caller can make a good one fail | missed (21,806) | 4,753 | Payouts 11 |
| 20 On SteemVM a pause doesn't end an upgrade proposed before it | missed (21,769) | 1,273 | Upgrades 2 |
| 21 Fees that were paid out stay owed | caught (215) | 1,061 | Fees 100 |
| 22 BNB takes a new validator set at once, without the 6 hours | caught (4,345) | 3,647 | Timelocks 13 |
| 23 Liveness: SteemVM's contracts can't be repaired while paused | caught (517) | 4,667 | LiveHubUpgrade 60 |
| 24 Liveness: BNB's contracts can't be repaired while paused | caught (4,586) | 1,930 | LiveMinterUpgrade 62 |
| 25 The step that runs after an upgrade resets a setting | caught (301) | 972 | Upgrades 14 |
| 26 Anyone can replace the code behind a proxy | caught (752) | 336 | Strangers 52 |
| 27 The messenger fee moves although too few validators reported | caught (at once) | at once | Fees 16 |
| 28 Liveness: stolen keys can't be replaced while the bridge is paused | caught (5,844) | 290 | LiveSet 51 |
| 29 On SteemVM the vote for the code in use doesn't stop an older upgrade | missed (25,841) | 1,212 | Settings 3 |

Plainly about the difficult ones:

- **03, 15, 20, 29** were missed at first because random calls rarely made the whole story: a limit in force, or a pause or a cancelling
  vote during a wait. The harness got steps for that.
- **09** was reported as caught at first, but by the harness's own overflow (see above), not by the rule. A second try with the overflow fixed missed
  it in 41,931 calls. With the new step it's caught by the right rule.
- **08** is noticed because BNB refuses the wrong weights, so set updates stop working, before the rule about the sum is asked.
- **19** couldn't be caught before: the test recipient ran out of gas inside, which leaves the bridge too little gas to record a refusal, so the bug did
  no harm in 42,837 further calls either. It matters for recipients that check their gas and refuse at once. The recipient now does that.
- **10, 11, 18** were caught in the first round, missed in the second (31,000 to 34,000 calls), and are caught early by the final harness.
- For the table, bugs 10, 11 and 18 were run with the final harness, the other 26 with the version just before, which lacks only one action and two extra tries in
  another.

Echidna, final harness, 300 seconds each, six of the bugs:

| Planted bug | Result | Caught by (rule, code, step) | Calls |
|---|---|---|---|
| 01 | caught | Accounting (code 0, step 2) Once (code 1, step 2) | 240 |
| 11 | caught | Threshold (code 6, step 34) | 360 |
| 15 | caught | Upgrades (code 6, step 17) | 4,080 |
| 18 | not caught | - | 6,360 |
| 19 | caught | Payouts (code 11, step 36) | 4,560 |
| 21 | caught | not named: stopped while it was shortening the sequence | 5,040 |

Echidna makes far fewer calls a second here than Medusa, so it missed 18 (a second claim) in 6,360 calls. Medusa found it after 4,877 with the same harness.
The count is what both workers had done when the rule broke, to within about 240 calls (it is shown every 3 seconds, in steps of 120).

## Checked, no problem found

- **Backing.** Wrapped supply plus transfers on their way equals what is locked, for STEEM, SBD, SHERPA, and USDT with 6 decimals from BNB, in both directions.
  Balances cover locked, fees and unclaimed STEEM.
- **Once only.** No withdrawal delivered twice, no return paid twice, no claim or fee paid twice, also with recipients that call back.
- **Fees.** Every book adds up; shares 25/25/50; the messenger fee is the weighted middle of reports under a day old.
- **Limits and minimum.** Caps, daily limits in the rolling window, set from "none" and back; the minimum in tokens and dollars with moving, stale, missing and
  future prices.
- **Votes.** Threshold, age, order and waits of all 16 kinds; spam votes; votes cancelled by newer ones.
- **Pauses.** Nothing moves while paused; a pause ends waiting raises, upgrades and sets.
- **Upgrades** of all nine contracts, to a second copy and to a version with one more variable: never early, never after a pause, and no readable state changes.
- **Strangers and misbehaving messengers.** Forged, repeated, reordered and missing signatures, wrong sets, future and old nonces, wrong amounts: nothing worked.
- **Payouts** to recipients that refuse, burn gas, call back or are given too little gas: paid, kept for them, or failed as a whole.
- **Liveness.** Eight procedures from random states, with everybody and with the smallest group above 75%: pause, unpause, set update, hub upgrade, minter
  upgrade, delivery, payout, becoming a messenger. All worked. The longest took about 5 days (allowed: 45), because of 48-hour waits in a row.

Coverage of the contracts' lines: 1,076 of 1,098 (98.0%) in the final Medusa run, 97.4% by Echidna's count. The lines not reached are read-only functions,
`retire` and `setController` (gov only), describing a new RPC address, and refusals of malformed input or a wrong setup. Medusa counts lines, not combinations of states.

## Not checked

- Two real chains: their nodes, reorganisations, RPCs, block gas limits and gas prices; the real staking and price precompiles (mocks here).
- The Go oracle. Its behaviour is only assumed ("honest validators confirm what BNB did").
- `gov` actions, `retire`, and describing new RPC addresses.
- Sequences longer than 120 steps in Echidna and Medusa (500 in Foundry), more than eight validators, more than seven tokens.
- Clock differences above 90 seconds between the chains.
- A clean run is not a proof. Rare combinations of three or more unusual events can be missed, as the planted bugs showed.
