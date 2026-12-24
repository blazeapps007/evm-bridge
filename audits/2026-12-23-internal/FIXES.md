# State of the fixes

**As of 24 December 2026.** For the findings in the [audit report](README.md), which describes the code before any fix.

> The fixes were written and checked by the same AI that did the audit. Nobody independent has looked at them yet.

> **Checked again in the [second audit](../2026-12-24-internal/README.md) of 24 December 2026.** All four High findings are fixed. M-1, M-12 and M-13 are only partly fixed, and M-5, M-6, M-7
> and M-10 came back in another shape, so the table below was too positive. The entries say where. [State of all 47](../2026-12-24-internal/reviews/9-old-findings-and-mutation.md#all-47-old-findings-today).

| Severity | Found | Fixed | Partly fixed | Not changed |
|---|---|---|---|---|
| High | 4 | 4 | 0 | 0 |
| Medium | 14 | 9, of which M-5, M-6, M-7 and M-10 in another shape | 4 (M-1, M-9, M-12, M-13) | 1 (M-8) |
| Low | 15 | 13 | 1 (L-7) | 1 (L-10) |

**Since the report, relayers are called messengers.** A bridge fee and a required messenger fee were added too, in a new contract, `SvmBridgeFees`. That is new code: the
audit never saw it.

**Later on 24 December the contracts became upgradable,** which changes some entries below. Neither the audit nor these fixes cover it:
- **Upgrades replace migrations.** A new version now keeps the address and the storage, so `migrate`, `adopt` and everything that guarded them are gone (M-10, M-14, L-2, L-6, I-13).
  The waiting time and the cancelling vote stay, and a pause now cancels an upgrade too.
- **No limits at launch.** Caps and daily limits still work but start at "none". Entries that rely on them (M-8, L-10, and the thief's 5,000 STEEM in the second drill) hold only once validators set limits.
- **New:** a minimum of $5 per transfer to BNB Chain. The pool for messenger rewards is gone.

The contracts on BNB testnet in [DEPLOYMENTS.md](../../DEPLOYMENTS.md) have the fixes since 24 December 2026. Those on Sepolia are the **old** ones.

**Where the tests are:** contracts in [`test/Regressions.t.sol`](../../test/Regressions.t.sol), named after the finding
(`test_H1_…`); what stays as it is in [`test/audit/KnownLimits.t.sol`](../../test/audit/KnownLimits.t.sol); oracle in `oracle/go/evmbridge/audit_test.go` in the
SteemVM repository.

## High

| ID | What changed |
|---|---|
| H-1 | A payout gives the recipient 100,000 gas and no more, and ignores what it answers. If that fails, the STEEM stays in custody until the recipient calls `claim(to)`; the return counts as paid, so nobody tries again. The oracle also has a gas ceiling, stops after three failed payouts of one return (then once a day), and keeps 0.1 STEEM for pause votes |
| H-2 | Votes moved to a new contract, `SvmBridgeVotes`. What validators sign contains the time of the proposal, and BNB checks that instead of counting numbers, so junk votes there have no effect. Ten proposals per validator, then one every 2.4 hours; pausing and unpausing are always possible, except lifting a pause that only BNB knows (I-29) |
| H-3 | An unpause names the pause it lifts. An older unpause vote no longer blocks a new one, so pausing twice can always be undone |
| H-4 | A new validator set waits on BNB before it counts (6 hours suggested), and a pause deletes it. Any key in the current set may carry a pause, so thieves can't stop it by emptying the messenger list. Oracles raise the alarm when BNB shows a set SteemVM never made. A messenger removed by thieves can leave and join again |

## Medium

| ID | State | What changed |
|---|---|---|
| M-1 | Partly | An unpause ends every earlier pause vote. The oracle compares the pause state of both chains and votes again if needed. **Second audit:** an old pause vote can come back in a rare order of events (L-45) |
| M-2 | Fixed | A vote is proposed first and signed afterwards, so nobody has to guess its number |
| M-3 | Fixed | The RPC list holds only addresses in use. Recording one doesn't change it |
| M-4 | Fixed | Messenger changes earn nothing and count towards the ten proposals |
| M-5 | Fixed, but see M-15 | Set updates work while paused. **Second audit:** a thief can delete the new set again and again |
| M-6 | Fixed, but see H-6 | Oracles sign a set if no weight differs by more than 50 points from their own result. **Second audit:** stake or a key changed within one block still blocks an update |
| M-7 | Fixed, but see M-27 | A pause ends every raise proposed before it, on both chains, and none starts during a pause. **Second audit:** votes that aren't raises or upgrades survive a pause |
| M-8 | **Not changed** | A lowered daily limit still holds larger transfers until it's raised again. Paying in parts, or letting them through, would weaken the limit. The operator command now counts such transfers and warns |
| M-9 | **Partly** | Zero amounts are refused. A thief with 75% of the keys can still use up a number with the smallest amount, until the pause. The locked funds stay in custody, for a chain upgrade to return |
| M-10 | Changed, see M-17 | The new contract must have been deployed to replace this one, with the same vault, hub, custody and chain. A waiting migration can be cancelled by a vote. The operator command refuses a wrong address too. **Second audit:** there are no migrations any more, but a faulty upgrade can't be repaired |
| M-11 | Fixed | BNB refuses a vote dated more than an hour in the future, so numbers can't be pushed out of reach |
| M-12 | Partly | The oracle checks how old its node's latest block is, and an alarm needs three readings in a row. **Second audit:** a node up to 30 seconds behind can still set it off (L-44) |
| M-13 | Partly | The alarm check comes first, reads go in batches, and proposals are limited. Every transfer now has to pay a fee (L-11). **Second audit:** many small returns still delay the alarm (L-33, H-8) |
| M-14 | Fixed | The old contract refuses set updates once the migration is over |

## Low

| ID | State | What changed |
|---|---|---|
| L-1 | Fixed | Any key in the current validator set may carry a pause, not only messengers. Strangers still can't |
| L-2 | Fixed | A migration takes over the pause and today's net flow. Waiting raises end and need a new vote |
| L-3 | Fixed | Amounts above 2^128 - 1 are refused |
| L-4, L-5 | Fixed | On BNB a signed pause works for 2 days, anything else for 14 |
| L-6 | Fixed | At most 50 tokens. A test migrates all of them in one transaction |
| L-7 | Partly | The oracle's gas margin is lower and capped at the limit per transaction. Storage was not repacked: test this again before the bridge has 70 or more validators. **Second audit:** the limit is at about 90 validators (M-18) |
| L-8 | Fixed | A messenger may carry its own removal |
| L-9 | Fixed | Only the operator address can change where fees go |
| L-10 | **Not changed** | A transfer of exactly the full daily limit still needs a day without other transfers |
| L-11 | Fixed | A transfer that doesn't pay for its delivery is refused, and every transfer pays 0.10%. Tests: [`test/Fees.t.sol`](../../test/Fees.t.sol) |
| L-12 | Fixed | A new set can confirm itself only if the set before it signed it with 75% |
| L-13 | Fixed | As H-3 |
| L-14 | Fixed | The grace period starts in the block of the jailing |
| L-15 | Fixed | One provider can't stop a pause, and a pause doesn't count against the daily BNB budget |

## Informational

- **Fixed:** I-9 (constructors check their settings, but not the waiting times: L-46), I-13 (after a migration a waiting set is signed again; messenger votes get more signatures if
  BNB still needs them), and the comment in I-14.
- **Better:** I-2. Since the contracts are upgradable, the hub is the tight one with 2,472 bytes free; `BridgeMinter` has 3,384. I-7: a minimum above the daily limit is refused; a limit of 0 isn't.
- **Checked again:** I-1, see below.
- **Not changed:** I-3 to I-6, I-8, I-10 to I-12, and the library check in I-14.

## How the fixes were checked

The first table is about the fixes alone, before the fees were added.

| Check | Result |
|---|---|
| Contract tests | 218 pass |
| Random runs, both chains together, with pauses, migrations and stake changes | 300 runs of 150 steps: no rule broken |
| Halmos | 30 proofs pass: `BridgeMinter` (10, with up to 3 signatures), custody (14), wrapped tokens (3), vault, weights of a single validator, and the daily window in hourly steps. Among them: 6,700 to pause, 7,500 to deliver, strangers can do neither, a new set is well formed. Two things still run out of time, as in the audit: weights for two or more validators, and the 24-hour window at any second |
| Slither | 114 results, of the same kinds as before. The four new reentrancy notes concern calls between the bridge's own contracts |
| Compiler settings (I-1) | All 218 tests also pass without the optimizer and with solc 0.8.39 |
| Oracle tests | Pass, also with Go's race detector |
| Theft drill on a private test network | A thief with the keys of 4 of 5 validators removed the other messengers and queued its own set. After 34 seconds the bridge was paused and that set was gone. Later the removed messengers rejoined by themselves. In a second drill the thief minted 4,000 wSTEEM, within the 5,000 daily limit, before the pause at 32 seconds |
| Also on that network | Transfers both ways for all three tokens, a stake change, a raised limit, pause and unpause, 54 calls by strangers (all refused), a migration cancelled while it waited, a vote for a wrong address (refused by BNB's contract), and a completed migration with transfers after it |

### Again with the fees

| Check | Result |
|---|---|
| Contract tests | 236 pass, also without the optimizer and with solc 0.8.39 |
| Random runs with a 0.10% bridge fee and a 0.4 STEEM messenger fee | 300 runs of 150 steps: no rule broken, and the fees in custody always equal what is owed |
| Halmos | Custody's 15 proofs pass, now with any bridge fee; one is new (paying fees can't touch locked tokens). `BridgeMinter` has the same logic as before, so its proofs weren't repeated |
| Slither | 121 results; the 7 new ones are harmless patterns (time comparisons, variables that start at zero) |
| Private test network | All three tokens out and back. The 100 SHERPA fee of one transfer was split 25 / 25 / 50 exactly. The oracles agreed on the messenger fee by themselves, a fee vote passed and took effect, and 65 calls by strangers were refused |
| Takeover drill, repeated | Paused after 36 seconds, the thief's set was gone, and all messengers rejoined by themselves |

### On BNB testnet, 24 December 2026 (before the contracts were upgradable)

| Check | Result |
|---|---|
| Transfers | 50 STEEM, 5 SBD and 250,000 SHERPA out arrived minus 0.10%, and returns were paid in full. A token from BNB was listed by vote and went both ways |
| Refusals | A messenger fee that was too low, a second delivery, and 65 calls by strangers, also after the contract was replaced |
| Votes | A higher cap and a bridge fee of 0.2% took effect after their wait. A stake change led to a new validator set |
| Pause | 64% of the weight didn't pause it. With all votes in, both sides were paused within 15 seconds |
| Takeover drill | Paused after 41 seconds, the thief's set was gone. After the operators' vote to reopen, transfers worked again |
| Replacing `BridgeMinter` by vote | Worked, with transfers both ways through the new one |
| **Found and fixed in the oracle** | Messengers paid more for gas than the messenger fee brought in: about 0.36 to 0.46 STEEM against 0.215. The fee was worked out from a lower gas price than the one messengers used. Both now use the middle answer of all RPC providers. BNB testnet's providers change their answer often, so a single delivery there can still cost more than its fee |

The theft drill that mints tokens wasn't repeated here.

**Not done yet:** the Echidna and Medusa runs. Their [harness](fuzz) fits the old contracts and must be adapted first. Mutation testing wasn't
repeated either, nor were tests on Sepolia.

An independent audit is still needed before mainnet.
