# Bridge protocol audit: both chains as one system

Contracts: `contracts/evm-bridge` at b98609c. Oracle: `oracle/go/evmbridge` at 9d29a29. Contracts unchanged.
Proofs: `contracts/evm-bridge/test/audit/Protocol.t.sol` (22 tests, all pass; the 89 existing tests still pass) and
`oracle/go/evmbridge/audit_test.go` (3 tests, all pass).

Figures used: SteemVM gas price floor 1 gwei (genesis), oracle pays 1.25 gwei, 2^24 gas per transaction (EIP-7825, active), node `eth_call` cap 25M gas,
at most 100 validators. "One validator" always means any weight, tested with weight 1 of 10000. Every validator gets at least weight 1,
so anyone with an active Steem name, some self-stake and a free validator slot can be one from the next set update on.

| ID | Severity | Who | Title |
|---|---|---|---|
| P-01 | High | one validator | 257 junk votes disable pausing, and every other vote, on BNB |
| P-03 | High | one validator, or a late operator command | A stray pause vote makes the next pause fail on BNB |
| P-04 | High | 67% + 75% in normal use | A second pause can leave the bridge paused for good |
| P-05 | High | anyone | A hostile payout recipient empties the oracles' gas keys |
| P-02 | Medium | one validator | Taking the next vote number stops new votes, also a pause |
| P-06 | Medium | stolen 7500 | Stolen keys replace the validator set first; the pause and "one daily limit" no longer hold |
| P-07 | Medium | any relayer / one validator | A pause doesn't cancel raises that passed but aren't waiting yet |
| P-08 | Medium | one validator | Leaving and joining in a loop drains the reward pool |
| P-09 | Medium | one validator | The shared RPC list can be made unreadable for good |
| P-10 | Medium | 75% (a normal protective vote) | Lowering a daily limit strands larger transfers on their way |
| P-14 | Medium | design | Keys can't be replaced while the bridge is paused |
| P-16 | Medium | anyone with many small validators, or growth | Set updates exceed SteemVM's gas cap from about 70 validators |
| P-11 | Low | anyone | 1 STEEM a day keeps a full-limit transfer waiting |
| P-12 | Low | anyone with the cap in funds | Free transfers fill the cap at once |
| P-13 | Low | migration | A replacement contract starts unpaused, with an empty daily window |
| P-15 | Low | 75% of stake in one block | The hub activates a set nobody signed |
| P-17 | Low | one stolen bridge key | The bridge key can redirect and take relay fees |
| P-18 | Low | 75% | An overtaken vote blocks its exact value forever |
| O-1 | Medium (oracle) | anyone, by chance | A node that is catching up sets off the permanent alarm |
| O-2 | Low (oracle) | one RPC provider | One provider, or the gas budget, can stop a relayer from carrying a pause |
| O-3..O-7 | Low / Info (oracle) | | See below |

---

## High

### P-01 257 junk votes disable pausing on BNB
**One validator.** `BridgeMinter.sol:619`, `SvmBridgeHub.sol:285-293, 628-658`.
BNB refuses an action whose number is more than 256 above the highest one it has *carried*. The hub lets any member open unlimited votes, and
kinds 20-23 can never be carried. So 257 junk votes (for example "set relay reward" with different amounts) push every later vote out of BNB's window.
**Scenario:** cost about 71M gas, 0.07-0.09 STEEM, once. The next PAUSE passes on SteemVM with 100% of the weight; BNB answers `StaleNonce`. SteemVM shows
"paused" while stolen keys go on minting on BNB every day. Unpause, migrate, add/remove relayer, limits and listings fail too.
**Way out:** 75% sign, outside the hub and with a tool that doesn't exist, an action using a number the hub gave to something else.
**Proof:** `test_P01_oneValidatorDisablesPauseOnBNB`; control with 255 votes `test_P01b_control`.
**Fix:** count BNB-bound actions separately from hub-only ones, and allow each validator only a few open votes it created. On BNB, bound the number
per group (for example against the group's last number, with a much larger jump), or exempt PAUSE and let it only ever be lifted by a later number.

### P-03 A stray pause vote makes the next pause fail on BNB
**One validator, or by accident.** `SvmBridgeHub.sol:629-631, 649-650`, `BridgeMinter.sol:600, 619`.
A PAUSE vote can be opened while already paused. UNPAUSE then gets a higher number and is carried. The stray vote stays open for 7 days from its
creation; the hub allows only one open PAUSE, so in the next emergency everybody (oracles and CLI) joins it. It passes on SteemVM, and BNB
refuses it because PAUSE and UNPAUSE share one group.
**Scenario:** pause (n), stray PAUSE (n+1), unpause (n+2). Keys are stolen within the 7 days. SteemVM pauses, BNB doesn't, and the oracles don't vote again because
`votePause` stops when the hub is paused (`runner.go:667`). An operator who types `bridge pause` seconds too late causes the same.
**Proof:** `test_P03_strayPauseVoteBlocksNextPauseOnBNB`; control `test_P03b_control`.
**Fix:** when an UNPAUSE takes effect, void all older PAUSE votes (refuse to sign or count them); let a new PAUSE open when the open one is older than the last unpause.

### P-04 A second pause can leave the bridge paused for good
**Normal use, no attacker needed.** `SvmBridgeHub.sol:329, 649-650, 661-665`.
An UNPAUSE vote made before the latest pause is refused by `applyVote` (`Expired`). But a vote that passed and isn't applied counts as open forever, and only one
open UNPAUSE is allowed. So nobody can vote to unpause again, ever. BNB refuses the old number as well.
**Scenario:** pause; 75% vote to unpause and wait the 48 hours, as designed; something new shows up and 67% pause again. Both sides stay paused: locked funds, wrapped tokens and
transfers on their way are frozen. One signature on the old UNPAUSE is enough to prepare it: `bridge unpause` makes the others join that vote, which then passes (P-04b).
**Way out:** a chain upgrade, or 75% *falsely* confirm that BNB carried the dead vote, with a custom call.
**Proof:** `test_P04_secondPauseMakesThePauseFinal`, `test_P04b_oneOldUnpauseVoteIsEnough` (both also show the false-confirmation way out).
The existing `test_repauseRestartsTheWait` stops one step before this.
**Fix:** in `_open`, treat an UNPAUSE with `createdAt < pausedAt` as closed, and refuse signatures on it.

### P-05 A hostile payout recipient empties the oracles' gas keys
**Anyone.** `SvmBridgeCustody.sol:245-248` (called by `SvmBridgeHub.payOut`), oracle `runner.go:859-899`, `hub.go:319-337`.
The payout forwards all gas to the recipient. `eth_estimateGas` runs with gas price 0, so a contract can accept the money in the estimate and burn everything and revert
in the real transaction. The payout stays unpaid, so **every** validator tries, after 30 s, 60 s, 120 s ... then hourly, without end.
**Scenario:** return 1 wSTEEM to such a contract. Measured: 15.8M gas = 0.0197 STEEM per try and validator, inside the 2^24 cap. SPEC §11 suggests 1 STEEM per key: 50 tries.
Ten such returns (10 STEEM) use that up in about an hour on all validators; smaller burns take the rest. Without gas no oracle can sign, confirm **or vote to pause**.
**Proof:** `test_P05_hostileRecipientDrainsOracleKeys` (cost per try and "still unpaid"). The time is calculated from the retry schedule, not run on a live chain.
The estimate's gas price of 0 was checked in cosmos/evm v0.7.5's source.
**Fix:** send STEEM with a fixed gas allowance (for example 50,000) and, if it fails, keep the amount claimable by the recipient alone. In the oracle: cap payout gas, stop after a few failed tries,
and keep a reserve for pause votes.

## Medium

### P-02 Taking the next vote number stops new votes
**One validator.** `SvmBridgeHub.sol:290-295`. A signature contains the vote's number, and the hub accepts a new vote only under the next free one. A member that gets one junk vote in
first makes everybody else's signature invalid (`BadAction`). It must win the ordering each time (higher gas price); about 0.0003 STEEM per block. An open PAUSE vote can still be joined, so
one success beats it. **Proof:** `test_P02_oneValidatorStopsNewVotes` (50 blocks; the ordering is assumed). **Fix:** the per-validator limit of P-01; and give pauses a number of their own.

### P-06 Stolen keys replace the validator set first
**7500 of stolen keys.** `BridgeMinter.sol:272-286, 375-384`. This is more than the accepted "75% can do anything within the daily limits": SPEC §9 says the thief gets at most one daily limit
before the oracles pause, and can't lift that for 48 hours. But the thief lists itself as a relayer, then installs a set with only its own key, at once. From then on the real validators' pause is
refused on BNB (`WrongSet`). After 48 hours it raises the limits and mints any amount. `test_attackDrill` doesn't try this.
**Proof:** `test_P06_stolenKeysReplaceTheSetAndCannotBePaused` (mints 10^9 wSTEEM with nothing locked). **Fix:** let the previous set pause (6700) for some days after a change, and give set updates on BNB
a delay in which a pause cancels them. Correct §9.

### P-07 A pause doesn't cancel raises that passed but aren't waiting yet
`BridgeMinter.sol:311-333, 365`, `SvmBridgeHub.sol:336-341`. SPEC §6: "A pause cancels every raise that is waiting."
- **a) Any relayer, also honest ones.** `queueSetting` works while paused. Relayers send the pause first, then the raise, which now counts as newer than the pause. It uses up its 48 hours during the pause
  and applies right after the unpause. **Proof:** `test_P07a_raiseSurvivesPauseOnBNB`.
- **b) One validator.** If BNB's raise was cancelled but the hub's wasn't applied yet, any member can still call `applyVote` after the unpause. SteemVM then accepts 10,000 while BNB stays at 5,000, and BNB can't be
  given the old vote again. A transfer of 8,000 is locked and can't be delivered until a new 75% vote plus 48 hours. The oracle avoids this (`relay.go:315`); the contract doesn't.
  **Proof:** `test_P07b_oneValidatorMakesLimitsDiffer`.

**Fix:** refuse raises while paused on BNB; on the hub refuse a raise with `passedAt <= pausedAt`; require `carried` before a hub raise of a token from SteemVM.

### P-08 Leaving and joining in a loop drains the reward pool
**One validator.** `SvmBridgeHub.sol:402-413, 453-473, 687-691`. Oracles approve joining and leaving without an operator, both pay the carrier, and a relayer can carry both itself, ignoring turns. Two rewards per round, no waiting time.
**Proof:** `test_P08_relayerCyclingDrainsRewards`: 100 STEEM in 25 rounds. Each round also costs every validator four reports. It needs the minimum BNB balance.
**Fix:** no reward for relayer actions, and a waiting time (for example a day) between leaving and joining.

### P-09 The shared RPC list can be made unreadable for good
**One validator.** `SvmBridgeRpcs.sol:94, 111-116, 119-131`, `SvmBridgeHub.sol:359`. `describeRpc` adds entries without limit and nothing removes them. `list()` reads them all.
**Proof:** `test_P09_oneValidatorBreaksTheRpcList`: 1,500 entries (286M gas, about 0.3-0.4 STEEM) make `list()` need 41.5M gas, over the node's 25M cap. Running oracles keep their old list; a restarted one can't read BNB at all.
`canSet` for removing a provider costs 7.5M gas at that size and grows, so a bad provider can't be voted out at a few thousand entries (calculated).
The hub can't be changed; the workaround is `ORACLE_EVM_RPCS_56` on every validator.
**Fix:** a small limit per validator, a separate list of active entries, paged reads.

### P-10 Lowering a daily limit strands larger transfers
**75%.** `BridgeMinter.sol:263`, `SvmBridgeCustody.sol:133`. SPEC §4 says a transfer over a limit waits. One larger than the *new* limit never fits (unless enough flows the other way), and there is no refund. This holds for
transfers out and for returns already burned. Lowering limits is the natural reaction to trouble. **Proof:** `test_P10_lowerLimitStrandsTransfers` (30 days, both directions).
**Fix:** let a transfer over the limit go when the window is otherwise empty (net flow at or below zero), or deliver in parts. Until then warn in `bridge set-daily-limit`.

### P-14 Keys can't be replaced while paused
**Design.** `SvmBridgeHub.sol:442`, `BridgeMinter.sol:277`; `adopt` also copies the old set (`:202`). After a key theft validators pause, but then neither a set update nor a migration can remove the stolen keys. They must unpause
first, with those keys still valid. This matters mainly when 75% or close to it is stolen. **Proof:** `test_P14_noKeyRotationWhilePaused` (SteemVM half; BNB's half is in the existing `test_pauseStopsEverythingButRecording`).
**Fix:** allow set updates while paused, with a delay.

### P-16 Set updates exceed SteemVM's gas cap from about 70 validators
**Natural growth, or an outsider with many tiny validators.** `SvmBridgeSets.sol:416-507`, `Apportion.sol`. `startSetUpdate` costs, without the staking stand-in: 3.7M gas at 30 validators, 8.5M at 60, 11.8M at 78, 16.5M at 100. The oracle asks for
1.5 times that plus 250,000, which passes 2^24 between 68 and 78 validators; then every update fails. A manual call with an exact limit works up to roughly 100. The set then stays frozen: leavers keep weight, stolen keys stay valid.
`start()` has the same problem at launch. **Proof:** `test_P16_setUpdateGasWith100Validators`. The real precompile's own gas isn't included. I don't know today's number of validators.
**Fix:** ask for less spare gas in the oracle (now), and store the set packed or split the work over several calls.

### O-1 (oracle) A node that is catching up sets off the permanent alarm
`runner.go:589-606`. The supply check needs three bad readings; the "never requested" check needs one, and nothing checks that the validator's own node is in sync. A node a few minutes behind doesn't know a transfer that BNB already delivered.
The oracle stops signing, stays stopped after a restart and tries to pause. If over 25% of the weight restarts nodes while transfers flow, the bridge stops until operators clear it.
**Proof:** `TestAuditNodeBehindRaisesAlarm`. **Fix:** check `eth_syncing` and the age of the newest block first, and need several readings.

## Low

- **P-11, anyone.** `BridgeMinter.sol:263`, `SvmBridgeCustody.sol:133`. There is no queue: any positive net flow blocks a transfer of exactly the daily limit, so 1 STEEM a day holds it back for as long as someone likes. Smaller transfers need more.
  Whoever moves the same amount the other way frees it. `test_P11_dustStarvesALargeTransfer`. Fix: accept at most, say, half the daily limit per transfer.
- **P-12, anyone.** The cap can be filled in one block (25,000 STEEM; 100 SBD for SBD) with fee-0 transfers no relayer takes. Nobody else can send until someone raises those fees. The attacker's money is stuck too, but not lost.
  `test_P12_zeroFeeTransfersFillTheCap`. Fix: a minimum fee on the hub and a daily limit on locking.
- **P-13.** `BridgeMinter.sol:199-213`. `adopt` copies neither the pause nor the daily window. A migration that ends during a pause lifts it on BNB without an unpause vote, and allows a second daily limit that day. `test_P13_migrationLiftsThePause`. Fix: copy both.
- **P-15, 75% of stake in one block.** `SvmBridgeHub.sol:427-436`. The proposed set's own members can activate it on the hub, though the old set never signed it and BNB doesn't hold it. Stake present only in the block of `startSetUpdate` is enough.
  `test_P15_newSetConfirmsItselfUnsigned`. Fix: require that the set's digest reached 7500. In the same way `confirmDeliveries` and `confirmActions` don't check that the item was ever signed or passed.
- **P-17, one stolen bridge key.** `SvmBridgeHub.sol:453-467, 483-492`. It sets itself as payee and takes the fees owed. `test_P17_bridgeKeyTakesRelayFees`. Fix: only the operator key may change the payee.
- **P-18.** Same cause as P-04: a passed vote that a newer one overtook blocks its exact (kind, target, value) forever. `test_P18_overtakenVoteBlocksItsValue`.
- **O-2 (oracle).** `relay.go:761-777`: a relayer drops even an urgent pause when *one* of its two providers claims it's done (`TestAuditOneProviderStopsAPause`). `relay.go:924`: a pause also counts against the daily BNB budget, and
  `relay.go:389` skips it when balances can't be read (from reading the code). Fix: a pause should need neither.
- **O-3 (oracle).** `runner.go:367`: the "signed" mark for a set doesn't include the minter's address, unlike the others. After a migration a waiting set isn't signed for the new contract until a restart or a different set. Read, not run.
- **O-4 (oracle).** `runner.go:462, 667`: votes that passed get no further automatic signatures. If BNB's set differs from the hub's at that moment (a handover), a pause or a relayer change can pass on SteemVM and lack weight on BNB. Read, not run.
- **O-5 (oracle).** `runner.go:285-309, 407-430`: every open transfer and vote is read again, one by one, every 3 seconds. Thousands of fee-0 transfers or junk votes slow all duties. The CLI also looks back only 200 votes, so junk hides an open one. Read, not measured.

## Informational

- **O-6.** With the minimum of three providers, two lying ones are a majority (`TestAuditTwoLyingProvidersWin`) and can forge returns up to the daily limits. "Provider" is a free text name, so voters must check who is behind it.
- **O-7.** `runner.go:791` accepts `migratedTo` from a block that isn't final yet.
- Turns between relayers exist only in the oracle. A listed relayer with its own program can take every transfer.
- `ADD_RPC` and the hub-only raises aren't cancelled by a pause, and a passed `ADD_RPC` can't be called back during its 48 hours (`canSet` refuses the removal vote).
- Passed votes never expire: a member can apply one much later if no newer one exists for that subject.
- A daily limit lowered to 0 also blocks the way home (`_toSvm` checks it). A raised minimum strands smaller balances.
- `SET_CAP` and `SET_DAILY_LIMIT` have no upper bound; a value of 2^255 or more turns negative in the comparison and blocks the token.

---

## Threat model

| Actor | Can gain or break |
|---|---|
| User / outsider | No way found to mint or release without backing. Can empty oracle gas keys (P-05), hold back large transfers (P-11), fill caps (P-12) |
| Relayer | Take all fees by ignoring turns; hold back pauses only if it's the only one; keep a raise alive through a pause (P-07a). Can't change content |
| One validator, any weight | P-01, P-02, P-03, P-07b, P-08, P-09. **The biggest gap: weight protects funds, but not the vote numbers, the RPC list or the rewards** |
| One stolen bridge key | Everything one validator can, plus its relay fees (P-17). Valid until the next set update, about a day, and never replaced while paused (P-14) |
| Over 33% | Blocks a pause (accepted). Over 25% offline stops everything except pausing |
| 67% | Pause, and pause again and again (accepted); with an earlier unpause vote it becomes final (P-04) |
| 75% | Everything, and more than the spec says (P-06). Stake for 75% costs about three times today's (~$15,000 against $5,100) and comes back after 21 days, as there's no slashing |
| Lying RPC provider | One: can't forge, can stop a relayer's pause (O-2). Two of three: can forge (O-6) |
| Deployer | No rights left. The checks in §12 step 5 are what protects against a wrong first set |
| Gov address | Changes custody's controller, retires the hub. Needs a chain upgrade |

| Known failure | Same class here? |
|---|---|
| Ronin, Harmony, Orbit (few keys stolen) | **Yes.** Keys sit on validator servers and weight follows a small stake. P-06 makes it worse than documented |
| Multichain (one party held all keys) | No, if validators are really separate operators; that can't be seen in the code |
| Wormhole (signature check skipped) | No. Set hash, ascending index, `ecrecover` zero address and high `s` are all checked |
| Nomad (empty root accepted) | No. A replacement has set hash 0 and no relayers until adopted; no set hashes to 0 |
| BNB Bridge (forged proof) | No proofs here. The equivalent is lying RPCs (O-6) |

## Backing
Without 7500 weight I found no way to make wrapped supply exceed what's locked. Ids and return numbers work once, conflicting reports count apart, a set change recounts, a rotated key doesn't count twice, a migrated contract knows old deliveries, and old contracts can't mint or release.

## Spec conformance (rules not met, or described wrongly)

| Spec | Reality |
|---|---|
| §4, §9 "a transfer over a limit waits" | May never go through after a limit is lowered (P-10) |
| §5 "a recipient that refuses STEEM only blocks its own payout" | It also costs every oracle gas without end (P-05) |
| §6 "a pause cancels every raise that is waiting" | P-07; hub-only raises never |
| §6 "a raise goes first to the chain that pays out" | Only the oracle does so; the contract lets any member start it on SteemVM |
| §6 "per subject, only higher nonces count" | On the hub a PAUSE with a lower number still counts, on BNB it doesn't (P-03) |
| §6 "at most 256 above ... so a huge nonce can't block its subject" | The same rule lets one validator block all subjects (P-01) |
| §6 unpause after 48 hours | Can become impossible (P-04) |
| §7 "only one relayer may send at any moment" | A convention of the oracle, not enforced |
| §3.1 "the current set must sign with 7500" | Not checked by the hub (P-15) |
| §9 "at most one daily limit ... can't unpause for 48 hours" | Wrong for 7500 stolen keys (P-06) |
| §9 "pausing stops ... raises" | BNB still accepts and times them (P-07a). A pause also stops claiming fees and raising a relay fee, which isn't mentioned |
| §6 migrate "works while paused" | Doesn't say that it lifts the pause (P-13) |
| §2.1 "anything not listed doesn't exist" | Missing: `SvmBridgeSets.start/propose/activate`, `SvmBridgeRpcs.describe/setActive`, `WrappedToken.mint/burn/setMinter` (all restricted correctly) |
| §12 "refuses to deploy unless custody has the same tokens" | Extra tokens in custody go unnoticed; only the listed ones are compared |

Everything else in §2 to §10 matched the code, including the code sizes, thresholds, waits, window length and EIP-712 types.

## Checked, no problem found
Signature checks and replay between chains, contracts and set numbers; two proposals with the same number; handover when the old set left; key registration tricks and the placeholder signer; tally recount; accounting of locked funds, fees and rewards; re-entrancy through payouts;
tokens listed on one side only (the oracle waits, a wrong batch item doesn't block others); returns and deliveries during a migration; the replacement contract before adoption; closing and reopening tokens.

## Not checked
- Nothing ran against a live chain or the five-validator testnet; both sides ran in one Foundry EVM with a staking stand-in. Real precompile gas and jail timing (a set update in the very block of a jailing may skip the grace period) are untested.
- P-02's transaction ordering and P-05's timing are assumptions from the code.
- The deployment tool, the chain binary, the Python and JS clients, OpenZeppelin, and the token contracts themselves.
- No formal proofs or long fuzzing; that's the other auditors' work.
