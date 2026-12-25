# State of the fixes

**As of 25 December 2026.** For the findings in the [audit report](README.md), which describes the code before any fix.

> The fixes were written and checked by the same AI that did the audit. Nobody independent has looked at them yet.

| Severity | Found | Fixed | Partly fixed | Open or not changed |
|---|---|---|---|---|
| High | 5 | 5 | 0 | 0 |
| Medium | 13 | 12 | 0 | 1 (M-19) |
| Low | 32 | 31 | 1 (L-36) | 0 |

**H-5, M-15, L-24 and L-47 needed a decision,** because they change who may replace the validator set on BNB Chain. It was made on 25 December, and they are fixed since. [What was decided](#what-was-decided)

**The contracts on BNB testnet have all these fixes since 25 December,** the last four through an [upgrade by vote](../../DEPLOYMENTS.md#upgrade-to-release-2). They were deployed anew that day: the older contracts can't be upgraded to them, because the new code counts its releases and the
old code doesn't. The ones on Sepolia are still old.

**Where the tests are:** the audit's own proofs in [`test/audit/`](../../test/audit) were turned around, so they now fail if a problem comes back. For the oracle they are in `audit2_test.go` and
`contracts2_test.go` in `oracle/go/evmbridge/` of the SteemVM repository.

## High

| ID | State | What changed |
|---|---|---|
| H-5 | Fixed | Two thirds of the weight can replace the validator set on BNB, after 28 days in public. A pause stops it, and a set signed by 75% takes its place. [One case is left](#what-was-decided) |
| H-6 | Fixed | A bridge key counts from the block after its registration, so nobody can show it to an update and take it back. If the validators don't sign an update, any other validator may start a new one after an hour instead of a day, and whoever started the bad one can't do that again early for two days. Oracles also accept another key of the same operator. A vote to remove a messenger, as the audit suggested, wasn't needed any more |
| H-7 | Fixed | At most 8 members that aren't bonded any more are looked up, the heaviest first. The others count as gone |
| H-8 | Fixed | Payouts run beside the loop that watches BNB. After three failures an oracle tries once a day, and it skips SteemVM's system accounts. Unpayable returns no longer keep others waiting |
| H-9 | Fixed | A third provider is asked whenever two don't agree in any way. An answer whose newest block is over 3 minutes old doesn't count. After a minute without agreement the operator gets a warning |

## Medium

| ID | State | What changed |
|---|---|---|
| M-15 | Fixed | A pause doesn't delete a set that 90% signed, and such a set takes the place of a weaker one that waits. A pause still deletes every waiting upgrade |
| M-16 | Fixed | `bridge verify-deployment <file>` compares the transaction that created each contract with the released code and settings, on both chains, and prints what it found in plain words. Each proxy also shows who may upgrade it |
| M-17 | Fixed | Before `BridgeMinter` hands over to new code, it checks that this still knows the validators, waits at most 60 days for upgrades, and accepts a trial signature but not a wrong one. Otherwise the upgrade is refused and the old code stays. This can't catch every possible mistake, so every release still needs a rehearsal |
| M-18 | Fixed | The set has 50 members at most, the largest ones. An update then takes about 10.4 million gas with 100 bonded validators, and 13.3 million if all of them have the longest descriptions; SteemVM allows 16.8 million |
| M-19 | **Not changed** | A contract can't read SteemVM's validators in any other way. The chain will provide the list itself in `v0.0.9b` |
| M-20 | Fixed | Validator sets and votes have their own daily budget. A transfer whose messenger fee pays for its gas doesn't count. A messenger without budget gives up its turn |
| M-21 | Fixed | Anyone may hand in a validator's signature, and an operator address may propose for its bridge key. If that key is empty, the oracle pays from the operator address |
| M-22 | Fixed | An answer may be 5 MB at most after unpacking, and a crash in the bridge part doesn't end the oracle. It still runs in the same process |
| M-23 | Fixed | A cleared alarm stays cleared, also after a restart, until something new is wrong. While the bridge is paused, an alarmed oracle still registers new keys and signs the set that brings them in |
| M-24 | Fixed | `bridge new-key` keeps the old key, which signs only the update that replaces it, and a pause |
| M-25 | Fixed | Everything but plain characters is shown as code. `bridge approve` shows the vote and asks first |
| M-26 | Fixed | Each provider counts once, whatever it repeats |
| M-27 | Fixed | A pause now ends every vote that waits, on SteemVM as on BNB. Oracles don't put ended votes into effect |

## Low

| ID | State | What changed |
|---|---|---|
| L-16 | Fixed | If the price can't be asked for, the transfer is refused. If there simply is no price, the fixed minimum applies, as before |
| L-17 | Fixed | A vote BNB can't take any more is over after 14 days, and one that passed but got stuck can be proposed again after a day |
| L-18 | Fixed | An unpause that never reached BNB can be proposed again |
| L-19 | Fixed | The messenger fee can at most double per hour. An absolute limit would need a vote whenever prices change a lot |
| L-20 | Fixed | A higher limit counts on SteemVM only once BNB has it |
| L-21 | Fixed | The oracle adds spare gas to pause votes |
| L-22 | Fixed | In the oracle: it looks further back for open votes. No new view in the contract |
| L-23 | Fixed | An unpause signed by 90% also counts on BNB before the pause it lifts has arrived. 75% isn't enough, because such an unpause skips the 48-hour wait |
| L-24 | Fixed | A set's number contains the time it was made. Validators sign it, and BNB refuses a set after 14 days |
| L-25 | Fixed | A daily limit below the minimum is refused |
| L-26 | Fixed | New code must be the release right after the one in use, so a late cancel is refused. The gov address on SteemVM may go back, as the last way out |
| L-27 | Fixed | A waiting upgrade can only be replaced by one for the same contract |
| L-28 | Fixed | Releases can't be skipped, as in L-26 |
| L-29 | Fixed | Messengers check a vote again before they put it into effect |
| L-30 | Fixed | A third provider is asked |
| L-31 | Fixed | `check-storage.sh` also compares enums, vote numbers, limits and everything that's hashed, and demands a new release number for changed code |
| L-32 | Fixed | An alarmed oracle signs a pause until it's on BNB |
| L-33 | Fixed | Payouts have their own loop, and every one leaves 0.1 STEEM for pause votes |
| L-34 | Fixed | A replaced key can't start updates once it's out of the set |
| L-35 | Fixed | A new bridge starts paused on SteemVM and opens by vote, after the validators have run `verify-deployment`. BNB's side accepts nothing without their signatures anyway |
| L-36 | **Partly** | The tool saves every step before it sends it, continues where it stopped, checks what's there, and can deploy to mainnet. It still reads the deployer's key from a file: no hardware wallet |
| L-37 | Fixed | For a pause, each provider's answer is used by itself |
| L-38 | Fixed | Names count without case, spaces, dots and dashes, two names on one server are one provider, and redirects aren't followed |
| L-39 | Fixed | The gas and BNB prices are the middle of three answers |
| L-40 | Fixed | A messenger checks that it's still its turn right before it sends |
| L-41 | Fixed | Requests to the own node have a time limit |
| L-42 | Fixed | The log shows only a provider's host name |
| L-43 | Fixed | Files are written to a temporary one first |
| L-44 | Fixed | The node must have made a new block since the problem was first seen |
| L-45 | Fixed | The mark only goes up |
| L-46 | Fixed | On SteemVM's and BNB's main chains, set-up refuses waits shorter than 48 hours (6 hours for a new validator set, 12 hours between two) |
| L-47 | Fixed | The thief can still send its set again after a pause, but the owners' set, signed by 90%, takes its place |

## Informational

| ID | State |
|---|---|
| I-15, I-16, I-19 | Fixed in the oracle: a crash in the bridge part is caught, `-` isn't a number, and cancelled upgrades aren't announced |
| I-18 | Fixed: an ordinary account that delegates to released code is refused |
| I-20 | Covered by L-31: a changed wrapped token changes the code of both contracts that contain it, and the check then demands a new release of each |
| I-25 | Fixed: Go 1.26.12 and `golang.org/x/net` 0.64.0. Images are still pinned by tag |
| I-29 | The part about the minimum isn't changed: anyone can see it, and a vote corrects it. An unpause for a pause only BNB knows still counts as a normal proposal |
| I-30, I-31 | Done with the audit |
| I-17, I-21 to I-24, I-26 to I-28, I-32 | Not changed |
| I-33 | Not changed. It takes 75% of the weight, blocks pausing for the rest of one second, and changes nothing else |

## What was decided

| ID | Problem | Decision | Price |
|---|---|---|---|
| H-5 | Over 25% of the weight could lock the bridge for good | Two thirds can replace the validator set on BNB after 28 days | Two thirds that collude can take over the BNB side, after a long public wait. Before, it took 75% |
| M-15 | A thief with 67 to 89% of the keys could delete the owners' new set again and again | A set signed by 90% survives a pause | A thief with 90% can do the same. The owners then have 6 hours to send a newer set, signed by 90% too |
| L-24, L-47 | An outdated set, or a thief's, could take the only place in the queue | Follow from the two above | |

**What is left of H-5:** the new set follows live stake, so validators that left or are jailed drop out of it. One with over 25% that stays bonded and only refuses to sign for the bridge stays in the set. The bridge then stands still until it signs, loses stake or a
chain upgrade deals with it. With more than a third, it can also block the slow way.

**Limits at launch:** the bridge starts without any, only with the minimum of $5. The audit advises keeping about $1,500 in the bridge at most and $300 a day at first, because taking it over costs an attacker little more than time. Validators can set limits by vote at any time.

## Where the fixes differ from what the audit suggested

- **H-6:** no vote to remove a messenger, since a bad update now costs an hour instead of a day, and only once in two days per messenger.
- **L-17, L-18:** votes can be replaced instead of being closed.
- **L-23:** needs 90%, not 75%.
- **L-26, L-28:** one rule for both, the release number, instead of a cancel that names its vote.
- **M-22:** the bridge didn't become a process of its own.

## New rules the fixes brought

- **A new bridge is closed** until validators open it: 90% at once, or 75% after 48 hours.
- **Every changed contract needs the next release number,** also if only a comment in a library changes its code. `check-storage.sh` says so.
- **More than 50 validators:** the smaller ones have no vote on the bridge. They keep every other duty.
- **`BridgeMinter` must always keep `weightOf`,** because the release before it asks for it.

## How the fixes were checked

| Check | Result |
|---|---|
| Contract tests | All 421 pass, with the release settings |
| The contracts in SteemVM's real app (`oracle/go/evmbridge/realchain/`) | All 5 pass. They cover H-7, H-8, M-18 and L-16, which Foundry can't show, and M-19, which is still open |
| Oracle and chain tests, also with Go's race detector for the oracle | All pass |
| [Fuzzing](fuzz/README.md), adapted to the fixed code | [300,000 calls](raw/fuzz-fixed-code.txt) broke no rule. All 38 planted bugs were caught, 9 of them in rules that came with the fixes |
| `check-storage.sh` on copies broken on purpose | Every dangerous change was refused. A new field in a struct's free bytes is allowed. It also refuses one harmless kind: a struct inside a mapping that grows at its end |
| Five validators on a local testnet with a local BNB stand-in, **before the last four fixes** | Deployment, also resumed halfway; `verify-deployment`; opening by vote; STEEM, SBD and SHERPA both ways; the minimum; a delivery sent twice; 84 calls by strangers, all refused; new weights on both sides about 2.5 minutes after a stake change |
| Drills with a thief who holds 75% of the keys, same testnet, also before them | Paused after 30 and 34 seconds. Until then the thief minted 15,000 unbacked wSTEEM. Its validator set and code were deleted, the alarm was cleared, and the bridge reopened |
| BNB testnet, 25 December, also before them | Transfers, races, votes, upgrades to a next release, weight updates, pauses and the theft drills: [results](../../DEPLOYMENTS.md) |
| BNB testnet, 25 December, **with the last four fixes** | The upgrade by vote, transfers both ways, M-15 (a set signed by 90% took effect during a pause) and H-5 (two thirds freed a locked bridge). This showed three mistakes in the oracle, which are fixed: [results](../../DEPLOYMENTS.md#upgrade-to-release-2) |

**Not done:**

- L-24 and L-47 on a network with several validators; so far only in tests
- Echidna and Medusa on the fixed code; it was only fuzzed with Foundry
- A check by somebody independent
