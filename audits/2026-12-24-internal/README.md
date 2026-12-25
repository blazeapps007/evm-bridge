# SteemVM bridge: second internal security audit

| | |
|---|---|
| **Date** | 24 December 2026 |
| **Contracts** | [`5e6043c`](https://github.com/blazeapps007/evm-bridge/tree/5e6043ca), all of `src/` (16 files, about 3,300 lines) |
| **Oracle and specification** | [SteemVirtualMachine-EVM](https://github.com/blazeapps007/SteemVirtualMachine-EVM/tree/release/v0.0.9a) at `0d8cffa`: the Go oracle's bridge part (about 6,000 lines) and `SPEC.md` draft 6 |
| **Also checked** | The live contracts on BNB testnet, the build, the deployment tool, and the contracts running inside SteemVM's real code |
| **Result** | **Not ready for mainnet.** 5 High findings must be fixed first |
| **After this** | [State of the fixes](FIXES.md) |
| **Before this** | [First audit](../2026-12-23-internal/README.md) of 23 December and [its fixes](../2026-12-23-internal/FIXES.md) |

> **This is an internal audit, run by AI (Claude) for the project's own team. It is not an independent audit** and doesn't replace one. The same
> AI also helped write these contracts and fix the first audit's findings, so it may share their blind spots. An outside audit is still needed before mainnet.

## Summary

**Nobody found a way for an outsider to steal locked funds or mint tokens without backing.** Signatures, replay protection, accounting and the new upgrade system held up in every review, test and proof. All four High findings of
the first audit are fixed.

**The serious problems are about the bridge being stopped, or its alarm being switched off,** and an outsider can cause three of the five High ones for little money:
- A quarter of the stake can lock the bridge for good, and nobody can repair the side on BNB Chain (H-5).
- The validator set on BNB can be kept from changing, so stolen keys couldn't be replaced (H-6, H-7).
- The oracles' alarm can be held up by anyone, or switched off by one outdated RPC provider without a log line (H-8, H-9).

**All five were already in the code the first audit looked at, and it missed them.** It tested the contracts against stand-ins and read the oracle only in part. This time the contracts also ran inside SteemVM's real code, and the oracle had its own reviewer.

| Severity | First audit | This audit |
|---|---|---|
| Critical | 0 | 0 |
| High | 4 | 5 |
| Medium | 14 | 13 |
| Low | 15 | 32 |
| Informational | 14 | 19 |

Numbers go on where the first audit stopped, so H-5 is this audit's first High finding. Only test deployments exist, and their tokens have no value, so no user funds are at risk today.

### High and Medium findings

"One validator" means one of any weight.

| ID | Severity | Who | Finding |
|---|---|---|---|
| [H-5](#h-5) | High | Over 25% of the weight; an outsider for about $1,800, which come back | A quarter of the weight locks the bridge for good |
| [H-6](#h-6) | High | One messenger | It can block every validator-set update |
| [H-7](#h-7) | High | Anyone, with about 20 STEEM | Once 20 members of the set have left, no set update can start |
| [H-8](#h-8) | High | Anyone, with a few STEEM | *Oracle:* returns to a system account stop every oracle, the alarm included |
| [H-9](#h-9) | High | One RPC provider, also by accident | *Oracle:* one outdated provider switches off the alarm without a trace |
| [M-15](#m-15) | Medium | Thief with 67% of the keys | Stolen keys can stop their own replacement for good |
| [M-16](#m-16) | Medium | The deployer, once | Hidden rights can be left behind |
| [M-17](#m-17) | Medium | 75%, by mistake | A faulty release of `BridgeMinter` can never be repaired |
| [M-18](#m-18) | Medium | Growth, or anyone | From about 90 validators on, a set update doesn't fit in a transaction |
| [M-19](#m-19) | Medium | Anyone, with patience | Validators that were never bonded make set updates dearer |
| [M-20](#m-20) | Medium | Anyone | *Oracle:* cheap transfers use up the messengers' daily gas budget |
| [M-21](#m-21) | Medium | Holder of a stolen key | A bridge key without STEEM can't vote to pause |
| [M-22](#m-22) | Medium | One RPC provider | *Oracle:* one answer can end the whole oracle |
| [M-23](#m-23) | Medium | After any real theft | *Oracle:* the alarm can't be cleared |
| [M-24](#m-24) | Medium | 25% changing keys together | *Oracle:* replaced keys can't sign the update that brings them in |
| [M-25](#m-25) | Medium | One validator | *Oracle:* a vote can disguise itself on other operators' screens |
| [M-26](#m-26) | Medium | One RPC provider | *Oracle:* it can be its own second witness |
| [M-27](#m-27) | Medium | Thief with 75% of the keys | Votes for lying RPC providers outlive a pause and new keys |
| L-16 to L-47 | Low | | [See below](#low) |
| I-15 to I-33 | Info | | [See below](#informational) |

## Compared with the first audit

| | 23 December | 24 December |
|---|---|---|
| Contracts | 2,570 lines, 12 files, not upgradable | 3,300 lines, 16 files, upgradable, with fees and a dollar minimum |
| Go oracle | Read where the contracts depend on it | Every file, with its own reviewer, fuzz tests and race detector |
| Real SteemVM code | One payout on a private network | Staking, prices, SBD and system accounts on the real app; one attack on five running oracles |
| Live contracts | Not checked | Both proxies, their code and all three tokens on BNB testnet, byte for byte |
| Upgrades, build, supply chain, economics | Partly or not at all | A reviewer for upgrades with two rehearsals; four builds compared; cost of every attack |
| Reviewers | 5, plus the lead | 9, plus the lead |
| Static analysis | Slither | Slither, Aderyn, Semgrep, Mythril; for Go staticcheck, gosec, errcheck, govulncheck |
| Formal proofs | About 30, a few ran out of time | 48 new ones, all pass, and 34 of the 37 old ones |
| Mutation testing | 1,134 changes; the tests noticed 80%, then 97% | 1,765 changes; the tests noticed 92%, then 97% |
| Fuzzing | Echidna, Medusa and Foundry | The same three, 2.2 million calls, with a harness rewritten for upgrades, fees and the dollar minimum. It caught 29 of 29 planted bugs |

**Are the 47 old findings fixed?** We took the fixes out one by one, where that was possible, and tried a variation of each attack.

| | Fixed | Partly | Still open | No longer applies | Came back in another shape |
|---|---|---|---|---|---|
| High (4) | 4 | | | | |
| Medium (14) | 5 | 4 (M-1, M-9, M-12, M-13) | 1 (M-8) | 2 (M-4, M-14) | 2 (M-5, M-10) |
| Low (15) | 12 | 1 (L-7) | 1 (L-10) | 1 (L-2) | |
| Informational (14) | 1 | 3 (I-7, I-9, I-14) | 10 | | |

- **Six old findings live on in new ones:** M-5 as M-15, M-6 as part of H-6, M-7 as M-27, M-10 as M-17, M-13 as L-33, and L-7 as M-18.
- **M-8 and L-10** only matter once validators vote for limits. There are none at launch.
- **The first list of fixes was too positive in places.** [FIXES.md](../2026-12-23-internal/FIXES.md) now says so.

The [full table](reviews/9-old-findings-and-mutation.md#all-47-old-findings-today) names the evidence and a test for each.

## How it was done

| No. | Reviewer | What |
|---|---|---|
| [1](reviews/1-steemvm-side.md) | SteemVM side | Hub, votes, custody, fees, sets, tokens and RPC list, line by line |
| [2](reviews/2-bnb-side.md) | BNB side | `BridgeMinter`, vault, wrapped tokens and proxy, line by line |
| [3](reviews/3-upgrades.md) | Upgrades | Proxies, storage, votes, and two rehearsals with a made-up next version |
| [4](reviews/4-protocol.md) | Protocol | Both chains as one system, economics, and the specification rule by rule |
| [5](reviews/5-oracle.md) | Oracle | The whole bridge part of the Go oracle |
| [6](reviews/6-deployment-and-chain.md) | Deployment and chain | BNB testnet, builds, libraries, gas, and the contracts inside SteemVM's real code |
| [7](reviews/7-fuzzing.md) | Fuzzing | Echidna, Medusa and Foundry on both chains together |
| [8](reviews/8-static-and-formal.md) | Static analysis and proofs | Slither, Aderyn, Semgrep, Mythril, Halmos, Z3 |
| [9](reviews/9-old-findings-and-mutation.md) | Old findings and tests | The 47 old findings again, and mutation testing |

- **Working apart.** The reviewers didn't see each other's work. The first five weren't given the first audit either.
- **Proofs.** The lead reviewer ran every proof again on a clean copy and settled the severities. Tests for findings are in [`test/audit/`](../../test/audit) and [`proofs/`](proofs). They pass while the problem **exists**, so after a fix they must be turned around.
- **Found more than once.** H-6 and M-15 were found by three reviewers, L-17 by five, H-7, H-8, M-17 and L-18 by two. H-5 and H-9 were found by one.

**Severity** is the same as in the first audit. *Critical:* an outsider causes direct loss of funds. *High:* loss or a permanent freeze that few parties can cause, or a safety function switched off. *Medium:* a temporary freeze, a limit bypassed, or loss
under unlikely conditions. Where reviewers disagreed, the finding says so.

**Accepted by design, and not counted as findings:** validators with 75% of the weight can do anything; 67% can pause; over 33% can block a pause; no limits per transfer or per day at launch; no slashing yet; transfers have no refund.

---

## High

<a id="h-5"></a>
### H-5 A quarter of the weight locks the bridge for good

**Who:** one validator with more than 25% of the weight. An outsider gets there by staking a third of what is bonded today, about 45,300 STEEM ($1,800), and gets it back.
**Where:** `BridgeMinter.sol:285` (`updateValidatorSet`), `:679` (`_verify`); `SvmBridgeHub.sol:264` (`signSet`), `:393` (`confirmSetUpdate`).

Everything that isn't a pause needs 7500 of the set BNB holds **now**. That includes the update that would take somebody out of that set. So a validator with over 25% can only be removed with its own signature.

**Scenario:**
1. An outsider starts a validator and stakes enough for 25.1%. Within about a day the oracles compute, sign and carry the new set by themselves. Nothing raises an alarm, because the set is genuine.
2. The outsider withdraws the stake. There is no slashing, so all of it comes back after 21 days.
3. From then on nothing reaches 7500: no deliveries, returns, set updates, unpausing or upgrades.

SteemVM's side can be repaired by a chain upgrade. **Nobody can repair BNB's side.** Wrapped tokens there could never come back through this contract, and tokens in the vault would be stuck.

It also happens without an attacker, if validators with over 25% stop for good or lose their keys at the same time. The largest validator on mainnet holds 23.8% today, and the two largest hold 46%.

**Proof:** `test_P1_aQuarterOfTheWeightLocksTheBridgeForGood`. After a 25.4% validator leaves, a year of monthly tries with every other signature gives 7463 of the 7500 needed.

**Fix:** a second, slower way for set updates only: signed by 50 to 67%, with a wait of 14 to 30 days that a pause can cancel. Also a limit on the weight one validator can hold or gain per update, and operators' approval for large changes.

<a id="h-6"></a>
### H-6 One messenger can block every validator-set update

**Who:** any listed messenger. A validator of any weight becomes one automatically if it's bonded and holds 0.005 BNB.
**Where:** `SvmBridgeHub.sol:410` (`startSetUpdate`), `SvmBridgeSets.sol:70, 101`; oracle `runner.go:427`, `decide.go:184`.

The hub computes a new set in the middle of a block, and oracles compare it with the state at the end of blocks. A messenger can make the two differ:
- register another bridge key, call `startSetUpdate`, and register the first key again, all in one block, or
- delegate 0.6% more stake before the call and take it back right after.

No honest oracle signs such a set, but it still blocks a new one for 24 hours. The messenger repeats this every day in the first second allowed; honest oracles wait 5 seconds longer.

While this lasts, **stolen bridge keys can't be replaced,** validators that left keep their weight, and new ones get none. No vote can remove a messenger that is bonded and not jailed; only new contract code or a new oracle release helps.

**Rating:** two of the three reviewers who found it said Medium, because no funds move. We rate it High: it switches off the cure for stolen keys, and one tiny validator is enough.

**Proof:** `test_SVM1_oneMessengerBlocksEverySetUpdate` (five days in a row), `test_P3_oneMessengerBlocksEverySetUpdate` (30 days), `test_M6_open_sandwichedStake`, and in Go `TestSVM1_…` and `TestAudit2_P3_…` with the oracle's real check.

**Fix:** oracles accept a key if it belongs to that operator (`operatorOfKey`). The hub counts a new key only from the next block on, lets any validator start again after an hour if the set isn't signed, and lets 75% remove a messenger.

<a id="h-7"></a>
### H-7 Once 20 members of the set have left, no set update can start

**Who:** anyone, with about 20 STEEM that come back and linked Steem names. **Where:** `SvmBridgeSets.sol:175-192` (`stakesNow`).

SteemVM allows 20 calls to its built-in contracts in one transaction. `stakesNow` makes one for the list of bonded validators and one more for every member of the set that is no longer bonded. With 20 of those, `startSetUpdate` always fails. They
stay in the set until an update removes them, and no update can start, so this doesn't end by itself.

**Scenario:** someone creates 20 validators with 1 STEEM each. On mainnet 13 of 100 places are used, so all of them are bonded at once. The next automatic update takes them in. Then they leave, or are jailed for being offline.
From then on the effects are those of H-6. The way out is a vote for new code (75% and 48 hours).

**Rating:** one reviewer said Medium, because no funds move and a vote can repair it. High, because an outsider can do it for almost nothing.

**Proof:** `TestAudit2SetUpdatesStopWhenTwentyMembersLeave` and `TestSVM2_…`, both with the compiled contracts inside SteemVM's real app: with 19 leavers it works, with 20 it gives `max calls to precompiles (20) reached`.
Our test chain in Foundry has no such limit, which is why nobody noticed before.

**Fix:** read the members that are leaving with one more list call, or look up at most 10 of them and count the others as gone. Consider a minimum stake for a place in the set.

<a id="h-8"></a>
### H-8 Returns to a system account stop every oracle, the alarm included

**Who:** anyone, for a few STEEM. **Where:** oracle `runner.go:1023-1079` (`payReturns`), `hub.go:487-533`; `SvmBridgeCustody.sol:281-285`, `BridgeMinter.sol:584-600`.

A return from BNB can name any recipient. SteemVM refuses to credit its own system accounts, such as the fee collector, but only when the transaction is saved. So the trial run succeeds, the real payout fails without a receipt, and the oracle waits
45 seconds for it. That happens in the same loop that watches BNB for theft, votes to pause, signs and confirms. Every oracle does it, and tries again for ever.

- About 80 such returns (80 STEEM, about $3) would keep that loop busy without end. This number is calculated from the 45 seconds and the longest pause between tries, one hour.
- 300 unpayable returns end automatic payouts for everybody, because the oracle looks at the 300 oldest open ones.

**Proof on a private test network with five real nodes and oracles:** a normal return was paid after 35 seconds. Then four returns of 1 STEEM went to the fee collector. One oracle did no bridge work for 100 seconds, and the next
normal return waited **5 minutes and 14 seconds**. Tests: `TestAudit2_O7_…` (three, one of them on SteemVM's real app) and `test_O7_aReturnToAModuleAccountIsAccepted`.

**Rating:** another reviewer saw only the lost gas and said Low. High, because it slows or stops the alarm on all validators together.

**Fix:** pay out in a separate loop with its own time limit, count such failures, and move hopeless returns out of the way. Refuse system accounts as recipients, or let a vote mark a return as unpayable.

<a id="h-9"></a>
### H-9 One outdated RPC provider switches off the alarm without a trace

**Who:** one provider on the shared BNB list, also an honest one whose node got stuck. **Where:** oracle `snapshot.go:150-254`, `decide.go:90-101`, `runner.go:719-745`.

Every oracle reads BNB from two providers and asks a third only if two records contradict each other. If one provider is merely behind, there is no contradiction and no agreement. The oracle then sees nothing, takes that for a valid
reading, and writes nothing to the log. It notices no fake delivery, no strange validator set and no missing backing, and it confirms no returns.

One provider is among the first two of 68% of the validators if the list has 3 providers, 52% with 4, 41% with 5 and 34% with 6. So with up to 5, one provider can stop both the pause (6700) and the returns (7500).

**Rating:** losing funds also needs a theft at the same time, but a frozen node is common, and nobody would notice that the alarm is off.

**Proof:** `TestAudit2_O1_OneStaleProviderSwitchesTheAlarmOff` (50 readings of a robbed bridge, no alarm, nothing logged), `TestAudit2_O1_OneRevertingProviderBlindsTheOracle`, `TestAudit2_O1_HowManyValidatorsOneProviderReaches`.

**Fix:** ask a third provider whenever two differ in any way, refuse answers whose latest final block is minutes old, and warn when there was no agreement for a minute.

---

## Medium

<a id="m-15"></a>
### M-15 Stolen keys with 67% can stop their own replacement for good
**A thief with 67% of the bridge keys, which is less than minting needs.** `BridgeMinter.sol:285, 436-449`.
After a theft the validators pause, register new keys and send the new set to BNB, where it waits 6 hours. The thief can sign a new pause with the stolen keys at any time, and a pause deletes the waiting set. The same goes for a waiting upgrade. So BNB stays
paused for as long as the thief likes, although the owners still hold all their keys. That 67% can pause is accepted; that nobody can end it isn't.
Three reviewers found this separately.
*Proof:* `test_P2_…`, `test_BNB01_…` (four tests; 120 tries in 30 days, all deleted), `test_M5_open_…`. *Fix:* a set signed by 90% survives a pause (tried: it works). The owners can always reach that, a thief with 67 to 89% can't.

<a id="m-16"></a>
### M-16 Whoever deploys the contracts can leave hidden rights behind
**The deployer, once, or whoever stole that key.** `BridgeProxy.sol:18-33`, `BridgeMinter.sol:206`.
A proxy runs the code it's given while it's created. That can be other code, which approves the deployer for unlimited tokens and then puts the released code in place. A second hidden upgrader works too. Afterwards all code hashes and settings look right, and
nothing in the oracle or the commands shows it.
**The contracts on BNB testnet are clean:** their creation transactions contain exactly the released code.
*Proof:* `test_U01_…` (three), `test_BNB07_vaultWithAnotherUpgraderIsAccepted`. *Fix:* a command `bridge verify-deployment` that anyone can run and that compares the creation transactions; views for who may upgrade. Until then, use the
[checklist](reviews/6-deployment-and-chain.md#checklist-verifying-a-mainnet-deployment-as-an-outsider) before the first transfer on mainnet.

<a id="m-17"></a>
### M-17 A faulty release of `BridgeMinter` can never be repaired
**75%, by mistake.** `BridgeProxy.sol:36-44`, `BridgeMinter.sol:363-389`.
On BNB, `BridgeMinter` decides about its own upgrades. If a new version can't check signatures correctly, no later upgrade is possible. SteemVM has a way out through a chain upgrade, BNB has none, and the specification doesn't say so.
One of two reviewers said Low, because of the checks before a release.
*Proof:* `test_U02_brokenMinterCantBeRepaired`, `test_M10_open_…`. *Fix:* before switching, the old code checks that the set, domain and waits are unchanged and that a trial signature check works. Rehearse every release on a copy, with one more upgrade after it.

<a id="m-18"></a>
### M-18 From about 90 validators on, a set update doesn't fit in a transaction
**Growth, or anyone who fills the free places with 1 STEEM each.** `SvmBridgeSets.sol:101, 173, 221, 244`.
SteemVM allows 16,777,216 gas per transaction. Measured on the real chain code: 1.8 million with 13 validators, 7.7 with 50, 15.8 to 16.7 with 90, and over the limit with 95 to 100. The effects are those of H-6. The first audit had this as L-7, as a matter of growth;
new is that an outsider can cause it.
*Proof:* `TestAudit2SetUpdatesStopWhenAllSlotsAreTaken`, `TestSVM3_…`, `test_P9_…`. *Fix:* limit the set to the largest 50 or so, store less, and avoid the double loop.

<a id="m-19"></a>
### M-19 Validators that were never bonded make set updates dearer
**Anyone, with patience.** `SvmBridgeSets.sol:174-175`.
The chain reads the record of every validator that exists, bonded or not. With long descriptions, 1,400 extra ones push a set update over the limit. Each needs a linked Steem name, so it's slow work and easy to notice. New contract code doesn't help as long as it uses this call.
*Proof:* `TestAudit2UnbondedValidatorsMakeSetUpdatesDearer`. *Fix:* read the list in parts, or let the chain serve it (planned for `v0.0.9b`).

<a id="m-20"></a>
### M-20 Cheap transfers use up the messengers' daily gas budget
**Anyone; busy days do it as well.** Oracle `messenger.go:431, 1175`, `store.go:135`.
Only pauses are free from the limit of 0.01 BNB a day. Transfers, new validator sets, unpausing and upgrades share it. About 510 small transfers use it up at 0.05 gwei, or 26 at 1 gwei. The sender pays their fees, about 0.011 BNB per messenger, and gets the
money back. Then that messenger carries nothing until midnight UTC, but keeps its turn, so others wait for it.
*Proof:* `TestAudit2_P7_SpamStopsSetUpdatesToo`, `TestAudit2_O13_SpentBudgetKeepsItsTurn`. *Fix:* a separate budget for everything except transfers, and don't count what a transfer's own fee pays for.

<a id="m-21"></a>
### M-21 A bridge key without STEEM can't vote to pause
**Whoever holds a stolen bridge key.** `SvmBridgeHub.sol:272-285`, oracle `runner.go:808-846`.
The hub takes a signature only from the signing address itself, which must pay the gas. A thief can first send that address's STEEM away. The owner's oracle then can't vote to pause, and doesn't use the operator address instead. A thief with 75% can take unlocked funds at once anyway;
this removes the defence against what takes longer.
*Proof:* `TestAudit2_O2_…`, `test_O2_…` (two). *Fix:* let anybody hand in a validator's signature. Until then, refill the key from the operator address during an alarm.

<a id="m-22"></a>
### M-22 One provider's answer can end the whole oracle
**One hostile or broken RPC provider.** Oracle `remote.go:111, 173-195`.
Answers have no size limit. One of 254 KB, compressed, took 1.3 GB of memory, and a 3 MB one ended the process in a container with 1 GB. Price votes, Steem attestations and svm.bank's signer run in the same process, and missed duties count towards slashing.
*Proof:* `TestAudit2_O3_OneAnswerFillsTheMemory`. *Fix:* a limit of about 5 MB after unpacking, and the bridge as its own process.

<a id="m-23"></a>
### M-23 After a real theft the alarm can't be cleared
**Follows from any real alarm, on all validators.** Oracle `runner.go:235-243, 690-773`, `store.go:75`.
The stolen delivery stays in BNB's records, so after `bridge clear-alarm` the alarm is back within three readings. During an alarm the oracle doesn't register new keys and doesn't sign set updates. So the recovery the specification describes needs a new oracle release first.
*Proof:* `TestAudit2_O5_…` (two), `TestAudit2_P8_AlarmCantBeCleared`. *Fix:* remember what the operator accepted, and keep key replacement working while the bridge is paused.

<a id="m-24"></a>
### M-24 Replaced bridge keys can't sign the update that brings them in
**Validators with over 25% that change keys at about the same time.** Oracle `runner.go:251-313, 409-425`.
A new set needs 7500 of the *old* one. An oracle knows only one key, so after the change it can't sign with the old one. If over 25% of the weight does that together, for example after a leak, the update never gets enough signatures.
*Proof:* `TestAudit2_O6_ReplacedKeysCantSignTheirOwnUpdate`. *Fix:* keep the old key for signing only, until the new one is in the set.

<a id="m-25"></a>
### M-25 A vote can disguise itself on other operators' screens
**One validator.** Oracle `cli.go:136-147, 379-468`, `tokens.go:58`, `upgrade.go:224`.
Names in votes are printed as they are, with control characters. A proposal for a new RPC provider can look like `set-min-usd $5` with many votes already, and `bridge approve` votes without asking. It still needs 75% to pass, but the approvers think they vote for something else.
*Proof:* `TestAudit2_O9_AVoteCanDisguiseItself`, `test_O9_controlCodesAreAccepted`. *Fix:* print only plain characters, and show the vote and ask before voting.

<a id="m-26"></a>
### M-26 One provider can be its own second witness
**One RPC provider.** Oracle `snapshot.go:127-131, 178-203`, `runner.go:945-973`.
To confirm that a vote reached BNB, the oracle counts entries instead of providers. A provider that lists the same vote twice counts as two. If enough validators ask it first, SteemVM records a pause as carried although BNB isn't paused, and no messenger carries it any more. Fuzzing found this one.
*Proof:* `TestAudit2_O19_OneProviderIsItsOwnSecondWitness`. *Fix:* one entry per vote and provider.

<a id="m-27"></a>
### M-27 Votes for lying RPC providers outlive a pause and new keys
**A thief with 75% of the keys, if operators overlook the votes.** `SvmBridgeVotes.sol:223-232` (`_counts`); oracle `messenger.go:335-358`.
A pause ends every raise and upgrade proposed before it, but not three other votes that wait 48 hours: a new RPC address, the bridge fee, and the messengers' minimum balance. A thief can pass votes for its own RPC addresses before the pause. The validators pause, replace
their keys and think they are safe. Two days later an honest messenger puts those votes into effect by itself. Two lying providers can then make oracles confirm returns that never happened, which would pay out custody.
*Proof:* `test_M7_open_lyingProvidersOutliveThePauseAndTheKeys`, `test_M7_open_otherWaitingVotesSurviveAPause`. The false returns at the end were read, not run. *Fix:* a pause ends these three kinds too, one line in `_counts` (tried: it works).

---

<a id="low"></a>
## Low

| ID | Who | Finding | Proof | Fix |
|---|---|---|---|---|
| L-16 | Anyone | The $5 minimum can be switched off for one's own transfer, with 20 calls to built-in contracts before it. The small fixed minimum and both fees still apply (`SvmBridgeTokens.sol:184-209`) | `TestSVM4_…`, `TestAudit2DollarMinimumCanBeSkipped` | Refuse the transfer if the price call itself fails |
| L-17 | Bad timing | A vote that BNB can no longer accept stays open on SteemVM, for example a repair proposed between the two sides' pauses. The same proposal is refused for up to 21 days (`SvmBridgeVotes.sol:110, 200`). Five reviewers found it | `test_SVM5_…`, `test_U04_…`, `test_P4_…`, `test_BNB02_…` (two) | Close such votes after 14 days, and let a new proposal replace one nobody carried |
| L-18 | 14 days without a messenger | An unpause that never reached BNB can't be proposed again; the bridge has to be paused once more first | `test_SVM6_…` | Allow it if the last one wasn't carried |
| L-19 | 33.5% to 50% | The messenger fee has no upper limit. Half of the reporting weight can set it so high that nobody can send (`SvmBridgeFees.sol:92`) | `test_SVM7_…` | A highest fee, or at most a doubling per hour |
| L-20 | One validator | It can put a raised limit into effect on SteemVM before BNB has it. Larger transfers then wait | `test_SVM8_…` | Require that BNB has it |
| L-21 | 28 tokens or more | The signature that completes a pause can run out of gas once, which costs one or two blocks | `test_SVM9_…` | More spare gas in the oracle |
| L-22 | About 51 validators | Oracles look for the open pause vote among the last 1,000 votes only | By reading | A view that returns its number |
| L-23 | One validator | A pause that was lifted before it reached BNB can still pause BNB for two days | `test_BNB03_…` | Let an unpause count there in advance |
| L-24 | One messenger | A signed validator set never gets too old. An outdated one can take the place of the new one for a day | `test_BNB04_…`, `test_P6_…` | Sign the creation time as well |
| L-25 | 75%, by mistake | A daily limit below the minimum also closes the way home (I-7 of the first audit was close to this) | `test_BNB05_…` | Refuse such a limit |
| L-26 | 75%, voting late | A cancelling vote that passes after the upgrade took effect becomes a rollback onto changed storage | `test_U03_…` (two) | A cancel names the vote it cancels |
| L-27 | 75%, by mistake | BNB has one waiting place for upgrades. One for the vault drops a waiting one for `BridgeMinter` | `test_U05_…` | One place per contract |
| L-28 | 75%, by mistake | A release that is skipped leaves its storage step undone, and nothing says so | `test_U06_…` (two) | Every release checks which version it follows |
| L-29 | Any messenger | Messengers still apply an upgrade on BNB that SteemVM has already ended | `TestU07…` | Check again before applying |
| L-30 | One RPC provider | It can keep most validators from approving or cancelling an upgrade on BNB | `TestU11…` | Ask a third provider |
| L-31 | The release maker | `check-storage.sh` misses changed enums, vote kinds and keys. One such change paid out 1,000 STEEM for 1,000 SHERPA in a test | `test_U12_…`, [`storage-variants.sh`](scripts/storage-variants.sh) | Compare those too; a test that upgrades a filled bridge |
| L-32 | Bad timing | A pause voted during a set change can be too light for BNB, and no oracle adds the missing signature | `test_P5_…`, `TestAudit2_P5_…` | Alarmed oracles always sign |
| L-33 | Anyone | Many small returns delay everyone's and the alarm, and use up the STEEM kept for pause votes | `TestAudit2_P10_…`, `TestAudit2_O8_…`, `TestAudit2M13Open…` | Keep the reserve in every send; a loop of its own for BNB |
| L-34 | A replaced key | It may still start set updates | `test_P3_replacedKeyStillStartsSetUpdates` | Accept only the current key |
| L-35 | The deployer | Transfers open on SteemVM before BNB's side exists, and no program checks what was deployed there | `test_audit2_transfersOpenBeforeTheOtherSideExists` | Start paused; the oracle checks both sides before it signs |
| L-36 | The deployer | The deployment tool saves nothing until the end, checks nothing afterwards, and can't deploy to mainnet | By reading | See [review 6](reviews/6-deployment-and-chain.md) |
| L-37 | One RPC provider | It can keep a messenger from sending, also a pause. Others carry it | `TestAudit2_O4_…` | For a pause, use each provider's answer by itself |
| L-38 | One provider, after a 75% vote | Look-alike names and redirects let one provider count as two | `TestAudit2_O10_…` (two) | Plain names only, no redirects |
| L-39 | One RPC provider | A wrong BNB price can push the messenger fee to almost nothing, and messengers deliver at a loss | `TestAudit2_O11_…` | Three answers, take the middle one |
| L-40 | Slow providers | Messengers can send in each other's turn, and one of them pays for nothing | `TestAudit2_O12_…` | Check the turn right before sending |
| L-41 | The own node | A node that accepts requests but never answers stops the bridge without a log line | `TestAudit2_O14_…` | A time limit |
| L-42 | The operator | An API key inside an RPC address appears in the log | `TestAudit2_O15_…` | Log only the host name |
| L-43 | A crash or a full disk | A half-written key file keeps the whole oracle from starting, price votes too | `TestAudit2_O16_…` | Write to a temporary file first |
| L-44 | Chance | A node that is stuck for 16 to 30 seconds sets off a false alarm on one validator | `TestAudit2_O17_…`, `TestAudit2M12Open…` | Require a newer block first |
| L-45 | One validator, in a rare order of events | The mark for "last pause lifted" can go down again when two unpause votes pass in the wrong order. An old pause vote then counts again, and BNB refuses it. Voting once more works (`SvmBridgeVotes.sol:133`) | `test_M1_open_liftedCanGoDown` | Only let it go up (tried: it works) |
| L-46 | The deployer, by mistake | The four waiting times aren't checked at set-up. With zeros, H-4 of the first audit is back | `test_I9_open_delaysAreNotChecked` | Refuse values below fixed minimums |
| L-47 | Thief with 75% of the keys and a messenger | A pause deletes the thief's waiting validator set, but the same signatures queue it again at once, and it keeps the validators' own set out until the next pause. The oracles already pause again each time; if they missed 6 hours, the thief's set would count (`BridgeMinter.sol:285-306`) | `test_FS1_…` | The messenger sends the validators' own set right behind the pause, in one transaction; correct the specification |

<a id="informational"></a>
## Informational

| ID | Note |
|---|---|
| I-15 | *Oracle:* nothing catches a panic. An absurd price from the price website ends the whole process |
| I-16 | *Oracle:* `-` is read as the amount 0 in commands |
| I-17 | Released code that is deployed without its constructor can be set up by anyone. This does no harm today |
| I-18 | An ordinary account that delegates to released code (EIP-7702) is accepted as new code. The oracle's hash check refuses it |
| I-19 | *Oracle:* it keeps announcing an upgrade that was cancelled, every hour for up to three weeks |
| I-20 | The wrapped token's code is inside two contracts on two chains. A release that changes the token, the compiler or its settings must replace both, and nothing checks that |
| I-21 | Raises and upgrades that wait on BNB never expire |
| I-22 | "Only one messenger sends at a time" is a habit of the oracles, not a rule of the contracts |
| I-23 | Only STEEM can be claimed later if a recipient can't receive it. SBD and other tokens then stay locked. Tokens that change after listing (fees, freezes) can strand funds |
| I-24 | The stand-ins in the Foundry tests hide real limits of the chain: 20 built-in calls per transaction, refused system accounts, gas for unbonded validators. H-7, H-8, M-18, M-19 and L-16 weren't visible there |
| I-25 | Images and Go versions are pinned by tag, and releases have no signature or checksum. Build with Go 1.26.12 and `golang.org/x/net` 0.64.0, which fix known problems in network code the oracle uses |
| I-26 | Two low-rated optimizer bugs in solc 0.8.28 can't be ruled out by reading (I-1 of the first audit). No sign of them in any test. 0.8.39 fixes one |
| I-27 | The validators' share of the fees is split by the weights when somebody claims, not when the fee was paid |
| I-28 | Pausing only BNB doesn't stop users from locking funds on SteemVM, which then wait |
| I-29 | The dollar minimum can end up above a daily limit, and then no transfer to BNB is possible. An unpause for a pause only BNB knows counts as a normal proposal |
| I-30 | Some statements in the first audit's `FIXES.md` were wrong or outdated. They are corrected now |
| I-31 | Several important rules had no test, for example that one validator alone can't confirm a delivery. The code was right each time, and the tests exist now |
| I-32 | Smaller points about comments, commands and memory use, in the reviews |
| I-33 | 75% can sign an unpause that names a pause that never existed. Nobody can then pause for the rest of that second. The next try works (`test_FUZZ3_…`) |

---

## What the bridge can hold safely

This isn't a finding, but everyone should know it. Numbers from mainnet on 24 December 2026: 135,756 STEEM bonded, worth about $5,300, with 13 validators and 21 days to unbond.

| Weight | New stake an outsider needs | What it allows |
|---|---|---|
| Over 25% | 45,300 STEEM, about $1,800 | Lock the bridge for good (H-5) |
| Over 33.3% | 67,900 STEEM, about $2,700 | Block a pause as well |
| 67% | 275,600 STEEM, about $10,800 | Pause for as long as it likes |
| 75% | 407,300 STEEM, about $16,000 | Take everything in the bridge |

- **The stake isn't lost.** Without slashing, the attacker gets it back after 21 days. The real cost is the price risk in between.
- **So there should never be more in the bridge than such an attack costs.** The protocol reviewer suggests keeping locked funds and trading pools together below about $1,500 at first, with a daily limit of about $300, and letting both grow with the stake.
  The contracts can do this today with a vote. The current decision is to launch without limits; we advise against that.
- **Users should be told** that the validators are trusted, how much stake that is, that nothing can be refunded, and that the bridge can stop for good. The [protocol review](reviews/4-protocol.md) has a text for this.
- **The messenger fee** is really about 26% above the middle gas price, not the 10% in the specification, because both the fee and the messengers start from 115% of it.

## Tool results

### Contracts inside SteemVM's real code
Go tests put the compiled contracts into SteemVM's own app with its real staking, price and SBD functions. That is how H-7, M-18, M-19 and L-16 were found or confirmed, and part of H-8.

### Private test network
Five nodes with five oracles, connected to a local test chain in place of BNB. Four returns to a system account held up a normal one for 5 minutes and 14 seconds instead of 35 seconds (H-8).

### BNB testnet and the build
- The two proxies, the code behind them and the three wrapped tokens are byte for byte what this source gives. The history shows no other code, the bare code is locked, and the deployer has no rights left.
- Four builds in fresh containers gave the same bytes. The libraries and the compiler match their official releases.
- Gas on BNB with 100 validators: 830,000 for a delivery and 906,000 for a validator set, far below the limit of 16.8 million.
- SteemVM's side of that testnet runs on a private network and wasn't checked.

### Fuzzing
**No rule was broken.** A new harness drives both sides of the bridge with 48 actions of users, validators, messengers and thieves, now with fees, the dollar minimum and upgrades. After every action it checks 24 rules, such as
"what is minted equals what is locked", and from random states whether honest validators can still pause, repair and pay out.

| Tool | Calls in all runs | Longest run |
|---|---|---|
| Medusa | 650,000 | 45 minutes |
| Echidna | 140,000 | 45 minutes |
| Foundry, same harness | 900,000 | 30 minutes |
| Foundry, the project's own test | 500,000 | 12 minutes |

- **Does it notice bugs?** 29 were planted, one at a time. Medusa caught all 29, after the harness was improved for the six it missed at first. Echidna, which is slower here, caught 5 of the 6 it was given.
- **Reached:** 98% of the contracts' lines.
- **New from this:** I-33. It also found L-17 and L-18 again. The oracle's own fuzz tests found M-26 and I-16.
- **Not covered:** two real chains, the real staking and price functions, and the Go oracle. [More](reviews/7-fuzzing.md)

### Static analysis
No tool found a real problem. Every result was looked at.

| Tool | Results |
|---|---|
| Slither 0.11.6 | 124: 60 false, 64 accepted ([reasons](raw/slither-triage.md)). Its upgrade check finds nothing on any of the nine contracts |
| Aderyn 0.6.8 | 20 kinds, none real |
| Semgrep with the Decurity rules | 246, most of them gas advice |
| Mythril | 95 on six smaller contracts, none real. It never finished, and didn't run on the large ones |
| Go: vet, staticcheck, gosec, errcheck, race detector | Nothing beyond the findings above. No race |

### Formal proofs
- **48 new proofs with Halmos, all pass.** They cover who may replace code, the one-time set-up, every waiting time on both chains, vote numbers, fees, the dollar minimum, "no limit", and claims.
- **50 bugs were planted against them, and all 50 were caught.**
- **Of the first audit's 37 proofs, 34 pass,** now also the daily limit at any second. One passes in part and two run out of time (weights of two or more validators; tested by brute force instead). None fails.
- They prove the source without the optimizer, with at most three validators. The hub is too large for them.

### Mutation testing
| | First audit | This audit |
|---|---|---|
| Valid changes tried | 1,134 | 1,765 |
| Noticed by the project's tests | 903 (80%) | 1,625 (92%) |
| With the new tests | 1,099 (97%) | 1,707 (97%) |

82 changes showed a missing test, and those are written now. None showed a mistake in a contract. The other 58 make no difference or can't be seen with stand-ins. [Each one](raw/survivors.md)

### Coverage
98 to 100% of the lines of every contract, before the tests from this audit.

## Specification
The [protocol review](reviews/4-protocol.md#5-spec-conformance) lists 16 places where `SPEC.md` and the code differ or something is missing. The most important: stolen keys can be replaced while paused (not against M-15 or H-6), a handover can't get stuck when over 25% have
left (it can, H-5), and an operator can clear the alarm (not after a theft, M-23).

## Checked, no problem found
- Signatures: malleability, zero address, order, duplicates, wrong set, replay between chains, contracts, sets, kinds and versions. All hashes were rebuilt from the specification with a separate script
- Paying a return or delivering a transfer twice; reentrancy through recipients, tokens and upgrades
- Accounting of locked funds, fees and unclaimed STEEM; the shares always add up to the fee
- Upgrades: who may do them, waiting times, cancelling by a pause, storage, and transfers that are under way during an upgrade (two rehearsals)
- Taking over the set-up, the code behind the proxies, or the gov address
- A stolen bridge key alone: it can't register another key or redirect fees
- Prices: no overflow, and old, future, zero or missing prices count as none

## What this audit does not cover
- **It is not independent,** as said at the top.
- The Python and JavaScript oracles (they have no bridge part yet), svm.bank and the rest of the chain, and OpenZeppelin's own code.
- SteemVM's side of any live deployment, and anything on BNB mainnet. The tool can't deploy to mainnet yet, so that procedure couldn't be checked.
- H-5, H-6 and H-7 were not carried out on running oracles. H-7 ran on the real chain code; H-5 and H-6 in Foundry and against the oracle's own checks.
- Most suggested fixes weren't built. The ones marked "tried" were tried on a scratch copy only.

## Suggested order of fixes
1. **H-8 and H-9,** in the oracle only: payouts in their own loop, a third provider whenever two differ, and a warning. No contract change.
2. **H-7 and M-18:** read leaving members with one call, and limit the size of the set.
3. **H-6:** oracles accept a key by its operator, a stuck set can be started again after an hour, and 75% can remove a messenger.
4. **H-5 and M-15 together,** because both change who may replace the validator set: a slow way with less weight, and a fast one with 90%. They need a decision first, since they change the rules on BNB.
5. **M-16 and L-35:** a command that checks a deployment, a start in paused state, and oracles that sign only after their own check.
6. **M-21 to M-26** in the oracle, **M-17, M-19, M-20 and M-27** after that, then Low.
7. Decide about a cap and a daily limit for launch.
8. An independent audit, before mainnet.

## Files
| Folder | Content |
|---|---|
| [`reviews/`](reviews) | The reviews. Their own numbers (SVM-1, P-3, …) are in the test names. Severities there are each reviewer's own and may differ from this report |
| [`proofs/`](proofs) | Go tests for the main repository, as text |
| [`../../test/audit/`](../../test/audit) | Contract tests |
| [`fuzz/`](fuzz), [`scripts/`](scripts), [`raw/`](raw) | Fuzzing harness, scripts and original output of the tools |
