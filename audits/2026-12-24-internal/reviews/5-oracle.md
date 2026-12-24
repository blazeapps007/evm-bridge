# Bridge oracle (Go): second audit

Scope: `oracle/go/evmbridge` (every file), `oracle/go/evmbridge.go`, `oracle/evmbridge` (ABIs, `code.json`, vectors), and how `main.go` and the `relayer` packages start the bridge and share keys, account sequence and prices with it. The contracts were read where the oracle depends on them. All tests ran locally on the unchanged code. No live chain was used.

File names without a folder are in `oracle/go/evmbridge/`. Go tests are in `audit2_oracle_test.go` there, unless noted.

"One provider" means one BNB RPC provider on the shared list, or whoever controls its answers.

| ID | Finding | Severity | Who can do it | How many validators |
|---|---|---|---|---|
| O-7 | A few dollars of returns to a module account stop every oracle's loop, alarm included, and all payouts | High | Anyone | All at once |
| O-1 | One stale or lying provider switches the alarm off and stops return confirmations | High | One provider, also an honest one that froze | Every one with it in its first two (typically 2/n) |
| O-2 | An emptied bridge key can't vote to pause | Medium | Holder of stolen bridge keys | Each stolen key |
| O-3 | One provider's answer ends the whole oracle process, price votes included | Medium | One provider | All at once |
| O-5 | After a real theft the alarm can't be cleared, so keys can't be replaced | Medium | Follows from any real alarm | All at once |
| O-6 | Replaced bridge keys can't sign the update that brings them in | Medium | Follows from replacing keys of more than 25% weight | All that replaced theirs |
| O-9 | A vote can disguise itself on other operators' screens | Medium | One validator of any weight | All that use the CLI |
| O-19 | One provider can be its own second witness that a vote is on BNB | Medium | One provider | Every one with it in its first two |
| O-4 | One provider can hold back a pause and other sends | Low (Medium together with O-10) | One provider | Each messenger with it in its first two |
| O-8 | Payouts and confirmations share one loop with the alarm | Low | Anyone | All at once |
| O-10 | Look-alike provider names and redirects break the two-provider rule | Low | One validator, but the listing needs 75% | All at once |
| O-11 | One provider sets the reported messenger fee to almost nothing | Low | One provider | Those with it in their first two |
| O-12 | Slow providers make messengers send in another's turn | Low | One provider | One messenger |
| O-13 | A spent budget keeps its turn and also skips set updates | Low | Anyone, for fees | One messenger at a time |
| O-14 | No time limit on requests to the own node | Low | The validator's own node | One |
| O-15 | An API key in an RPC address reaches the log | Low | Nobody needed | One |
| O-16 | A half-written key file ends the whole oracle | Low | Crash or full disk | One |
| O-17 | A node that is stuck for 16 to 30 s raises a false alarm | Low | Nobody needed | One |
| O-18 | No `recover`: a nonsense price ends the whole oracle | Informational | The price website | All that use it |
| O-20 | `-` is read as the amount 0 | Informational | The operator, by typing error | One |

---

## High

### O-7 Returns to a module account stop every oracle's loop and all payouts

**Who:** anyone, for a few dollars. **Where:** `runner.go:1023-1079` (`payReturns`), `hub.go:431-440`, `hub.go:487-533` (`sendOnce`), `runner.go:209-276` (`pass`), `BridgeMinter.sol:584-600` (`_toSvm`).

On BNB, a return may name any recipient except zero and the bridge's own addresses. SteemVM refuses to credit its module accounts (for example `fee_collector`), in two different ways:

- **STEEM.** Inside the EVM the transfer works, so the gas estimate succeeds and the custody's `Unclaimed` fallback isn't used. The transaction then fails when the state is written (`failed to commit stateDB … is not allowed to receive funds`). The node leaves such transactions out of its Ethereum index (`TxSucessOrExpectedFailure` in cosmos/evm), so there is never a receipt. The oracle waits the full 45 s for each one.
- **SBD.** The token at `0x…0901` refuses at once, so the gas estimate fails.

**What follows, first part (STEEM):** `payReturns` runs in the same loop that reads BNB, watches for theft, votes to pause, signs transfers and confirms returns. Failed payouts don't count toward the limit of 10 per pass, and "not mined" isn't counted as lost gas, so `maxLost` never applies. Each one is retried with a wait of at most an hour. So 80 such returns (80 × 45 s = 1 hour) keep the loop busy for good. The smallest return is 1 STEEM, about $0.04. The oracle then looks at BNB about once an hour, and the alarm needs three readings. No transfer to BNB is signed and no return confirmed in the meantime. Every validator reaches this state, because each one tries every payout after its turn. Fewer returns delay in proportion: 10 of them cost 7.5 minutes per round.

**Second part (either asset):** only the 300 oldest open returns are looked at (`firstN(…, manyOpen)`), and one that can never be paid stays in that list. 300 of them (30 SBD in total at the minimum of 0.1) end automatic payouts for everybody. Recipients who hold STEEM for gas can still call `payOut` themselves.

It ends only with a new oracle release, or once each bridge key has used its STEEM down to the 0.1 reserve.

**Proof:**
- `TestAudit2_O7_PayoutsToAModuleAccountFail` in `app/audit2_oracle_test.go`, on the real app: SBD refused; STEEM passes the trial run and fails for real, directly and from inside a contract. Pass.
- `TestAudit2_O7_PayoutsWithoutReceiptStopTheLoop`: 3 such returns hold one step for 2 min 16 s. Pass.
- `TestAudit2_O7_PoisonedReturnsStopEveryPayout`: 300 unpayable returns, and a normal one behind them is never paid. Pass.
- Foundry `test_O7_aReturnToAModuleAccountIsAccepted` in `contracts/evm-bridge/test/audit/Oracle.t.sol`: BNB accepts such a return at 0.1 SBD. Pass.

**Limits of the proof:** I didn't run a full node. That no receipt appears comes from the app test (the error) and from cosmos/evm's code (the index rule, also checked in the test). The "80 returns" figure is calculated from the measured 45 s and the one-hour limit on retries.

**Fix:** run payouts in their own goroutine with their own time limit per pass. Count "not mined" and refused payouts toward both the limit per pass and `maxLost`. Move returns that keep failing out of the first 300. Refuse SteemVM's module accounts as recipients, or let the hub mark a return as unpayable after a vote.

### O-1 One stale or lying provider switches the alarm off and stops return confirmations

**Who:** one provider. An honest one whose node froze is enough. **Where:** `snapshot.go:150-165` (`snapshot`), `snapshot.go:167-219` (`combine`), `snapshot.go:254` (`pick`), `decide.go:90-101` (`view`), `runner.go:719-745`, `remote.go:242-254`.

Each validator reads BNB from the first two providers in its own fixed order. A third is asked only when two records in the same position differ. If one provider just has fewer records, or an old state, `pick` reports neither agreement nor a contradiction. The result is then an empty but valid reading:

- `view()` is nil, so strange validator sets, upgrades and unpauses aren't checked.
- The supply check needs two providers over the limit and has one.
- `Recent` keeps only what both show, so an unrequested delivery isn't seen.
- `Returns` stays empty, so no return is confirmed.

The stale provider counts as good, is never benched, and nothing is logged. There is no check of how old its finalized block is. A provider that answers "execution reverted" has the same effect: that counts as an answer, the whole read fails, and the provider is marked as working. (This case does log a failed step.)

One provider is in the first two for about 2 of n validators: 68% with 3 providers, 52% with 4, 41% with 5, 34% with 6 (measured over many random keys). At 68% neither 6700 for a pause nor 7500 for a return can be reached. With 4 or 5 it blocks 7500, and also the 6700 needed for a pause. With 6 it's at the edge. SPEC §8 says a third provider is asked when two contradict each other; here that doesn't happen.

I rate it High because it disables a safety function without a trace. Losing funds also needs a theft at the same time. The return freeze needs nothing more, and ends when the provider recovers or is voted off the list.

**Proof:** `TestAudit2_O1_OneStaleProviderSwitchesTheAlarmOff` (50 readings of a robbed bridge: no alarm, third and fourth provider never asked, nothing logged; the control raises the alarm), `TestAudit2_O1_OneRevertingProviderBlindsTheOracle`, `TestAudit2_O1_HowManyValidatorsOneProviderReaches`. All pass.

**Fix:** ask a third provider whenever two readings differ in any way. Refuse a reading whose finalized block is older than a few minutes, and bench that provider. Treat a revert as one opinion that needs a second. Log and count readings without agreement, and warn the operator after a minute.

---

## Medium

### O-2 An emptied bridge key can't vote to pause

**Who:** whoever holds stolen bridge keys. **Where:** `SvmBridgeHub.sol:272-285, 563-565`, `runner.go:808-846`, `hub.go:487-514`.

The hub accepts a signature only from the signing address itself, so the bridge key must hold STEEM on SteemVM. A thief with the key can first send that STEEM away, and can also keep using up its nonces. The validator still has the key, but its oracle can't send the pause vote. It doesn't use the operator address, which usually has STEEM. On BNB there is a refill from the operator (`fuel`), on SteemVM there isn't.

I don't rate it High because a thief needs 7500 of weight for a theft, and with that much can already take everything unlocked at once. That is accepted by design. The pause matters for what takes time: the 48-hour wait for new code, the wait for a new set, and daily limits once voted in. In those cases this removes the defence.

**Proof:** `TestAudit2_O2_EmptiedBridgeKeyCantVoteToPause` (5 votes refused, nothing sent from the operator address), Foundry `test_O2_nobodyElseCanHandInAPauseSignature` and `test_O2_theHolderOfABridgeKeyCanEmptyIt`. All pass.

**Fix:** let the hub take the signer from the signature, so anyone can hand it in. Until then, refill the bridge key from the operator address when an alarm is on.

### O-3 One provider's answer ends the whole oracle process

**Who:** one provider. **Where:** `remote.go:111` (HTTP client without a size limit), `remote.go:173-195` (`GasPrice` asks every provider).

Answers are read without a size limit, and compressed answers are unpacked. A 254 KB answer took 1,281 MB of memory. With 1 GB available, one 3 MB answer to an ordinary balance request ended the process (exit code 137, killed by the kernel). The bridge runs in the same process as the Steem attestations, the price votes and the svm.bank signer, so all of them stop. Docker restarts it, and the next answer ends it again. Because `GasPrice` asks all providers, one bad provider reaches every validator, whatever its order. Missed price votes and attestations count toward slashing.

It needs a hostile or broken provider on the list, so it's Medium. A machine with much free memory needs a larger or several answers.

**Proof:** `TestAudit2_O3_OneAnswerFillsTheMemory`: pass. The kill was shown by the same test with `AUDIT2_OOM=1` in a container with 1 GB.

**Fix:** wrap the HTTP transport so that an answer over about 5 MB after unpacking is an error. Consider running the bridge as its own process.

### O-5 After a real theft the alarm can't be cleared

**Who:** follows from any real alarm. All validators at once. **Where:** `runner.go:235-243`, `runner.go:690-773`, `store.go:75`, `runner.go:1086-1106`.

A stolen delivery stays in BNB's history, and the missing backing stays too. After `clear-alarm` and a restart, the alarm is back after three readings. While it is on, the oracle doesn't register a new bridge key and doesn't sign or confirm set updates. The recovery in SPEC §3.1 and §9 (replace the keys, then a set update while paused) therefore can't run without a new oracle release.

**Proof:** `TestAudit2_O5_ClearedAlarmComesBack`, `TestAudit2_O5_AlarmedOracleDoesNotReplaceKeys`. Both pass.

**Fix:** remember what the operator acknowledged (these delivery numbers, this shortfall) and raise the alarm only for something new. Keep key registration and set updates working during an alarm while the bridge is paused.

### O-6 Replaced bridge keys can't sign the update that brings them in

**Who:** follows from replacing keys. **Where:** `runner.go:251-265, 280-313, 409-425`, `hub.go:147-152`.

A set update must be signed by 7500 of the old set. The oracle knows one bridge key and registers it on start. After a change to a new key it isn't in the active set, so it stays idle. If more than 25% of the weight changes keys at about the same time, for example after a leak, the update that would bring them in can't get 7500. Putting the old key back registers that old, possibly stolen, key again. The CLI has no command to sign a set. A single validator that changes its key is only idle until the next update.

**Proof:** `TestAudit2_O6_ReplacedKeysCantSignTheirOwnUpdate`. Pass.

**Fix:** keep the previous key as a second, sign-only key until the new one is in the active set. Register only the new one.

### O-9 A vote can disguise itself on other operators' screens

**Who:** one validator of any weight. **Where:** `cli.go:379-468`, `cli.go:136-147`, `tokens.go:58`, `upgrade.go:224`.

Provider names and addresses, token names and symbols, and price feed names are printed as they are. The contract accepts control characters in them. With a carriage return and terminal codes, a proposal for a new RPC provider can appear in `bridge votes` as `set-min-usd $5` with a high weight. `bridge approve <number>` votes at once and prints the same disguised text, without asking. Error texts from providers reach the log the same way.

The attacker still needs 7500 of weight to approve, but the approvers believe they vote for something else. It can bring in a hostile provider, for O-1, O-3, O-4 and O-19.

**Proof:** `TestAudit2_O9_AVoteCanDisguiseItself` (shows the line as a terminal would), Foundry `test_O9_controlCodesAreAccepted`. Both pass.

**Fix:** print all text from the chain or from providers with `%q`, or drop everything but printable ASCII. Let `approve` show the vote in plain fields (kind, target, value) and ask before voting.

### O-19 One provider can be its own second witness that a vote is on BNB

**Who:** one provider. **Where:** `snapshot.go:178-203` (`combine`), `snapshot.go:127-131`, `runner.go:945-973`.

Agreement on carried votes counts entries, not providers. A provider that lists the same vote twice in one answer is counted as two witnesses. The validator then confirms to the hub that this vote is on BNB. At 7500 the hub marks it as carried, and no messenger carries it any more. For a pause this means BNB is not paused; for a removed messenger or a lower limit, the two sides differ. A new token isn't affected, because `checkAdded` asks for two providers.

It takes 7500 of weight that has this provider in its first two. With 3 providers the average is 68%, so depending on the keys it can be reached. With a chosen name (O-10) it always is. Fuzzing found this one, not reading.

**Proof:** `TestAudit2_O19_OneProviderIsItsOwnSecondWitness`: said once, nothing is sent; said twice, the validator confirms. Pass. First found by `FuzzAudit2Agreement`.

**Fix:** keep one entry per nonce and provider, and drop entries nobody asked for.

---

## Low

### O-4 One provider can hold back a pause and other sends

**Where:** `messenger.go:1117-1170` (`sendRemote`), `messenger.go:1076-1100` (`fuel`), `remote.go:290-302`, `remote.go:242-254`.

For each send, the oracle takes the highest nonce, gas amount and (for a pause) gas price of two answers, and one refusal of the trial run ends it. A provider that gives a high nonce, an absurd price or gas amount, or refuses the trial, keeps that messenger from sending. SPEC §7 says one provider alone can't stop a pause. Messengers and validators with other providers still carry it, so it is a delay. With 1 to 3 messengers, or a name chosen as in O-10, all sends can stop, a pause included.

**Proof:** `TestAudit2_O4_OneProviderHoldsAPauseBack` (nonce, gas price, gas, trial run; the control passes). Pass. **Fix:** for a pause, try each provider's answer on its own. Cap the gas price and gas amount. Take the lower nonce if a send with the higher one isn't mined.

### O-8 Payouts and confirmations share one loop with the alarm

**Where:** `runner.go:234-276`, `runner.go:1023-1079`.

Even without O-7, up to 10 normal payouts per pass each wait for their own block. That is a minute or more between two looks at BNB, so three readings take minutes instead of about 30 s. Small returns make this cheap to cause. Confirmations are also limited to a few batches per pass.

**Proof:** `TestAudit2_O8_PayoutsHoldTheAlarmUp`: one step took 14 blocks. Pass. **Fix:** as for O-7; watch BNB in a loop of its own.

### O-10 Look-alike names and redirects break the two-provider rule

**Where:** `remote.go:49-128`, `cli.go:120-147` (no check in `approve`).

Providers are told apart by name, byte for byte. A name with invisible characters looks the same as an existing one and counts as a different company. The order depends only on the public bridge keys and the name, so a name can be searched for that is among the first two for all 13 validators. That took 378,939 tries. The HTTP client also follows redirects, so one provider can send its requests to another's server and count as a second opinion. The chain ID of a provider is checked only by the operator who proposes it, not by `approve` and not while running. In an operator's own list, addresses are grouped by domain, so several domains of one company count as several providers. The listing needs 7500, so this mostly makes other findings stronger.

**Proof:** `TestAudit2_O10_LookalikeProviderIsFirstForEverybody`, `TestAudit2_O10_RedirectMakesOneAnswerTwoOpinions`. Both pass. **Fix:** allow only lower-case ASCII letters, digits, dots and hyphens in names. Refuse redirects. Check the chain ID when loading and in `approve`. Mix a secret or a changing value into the order.

### O-11 One provider sets the reported messenger fee to almost nothing

**Where:** `price.go:62-82`, `fees.go:150-190`.

Each oracle uses the lower of two BNB price answers. A provider that reports a tiny price made validators with 6155 of 10000 weight report 0.001 STEEM instead of more than 0.4. The weighted middle follows them. Messengers then deliver at a loss, up to their daily budget. SPEC §4.1 and §9 say one provider hardly moves the fee. In the other direction, with only two gas answers the higher one counts, so a liar plus one provider that's down gives a very high fee, and nobody can send.

**Proof:** `TestAudit2_O11_OneProviderMakesDeliveriesFree`. Pass. **Fix:** ask three and take the middle, as for the gas price, or ask a third when two differ by more than 5%. Refuse prices far from the last one.

### O-12 Slow providers make messengers send in another's turn

**Where:** `messenger.go:886-978`. The turn is worked out before several requests that can take up to 12 s each. The test sent 1.3 turns after the start, when the next messenger had begun. One of the two transactions fails and costs gas. **Proof:** `TestAudit2_O12_SlowProviderMakesMessengersCollide`. Pass. **Fix:** check the turn again right before sending.

### O-13 A spent budget keeps its turn and also skips set updates

**Where:** `messenger.go:426-434`, `messenger.go:981-990`, `messenger.go:1174`, `messenger.go:1196-1229`.

A messenger over its daily budget stays in the order, so every transfer waits through its turn. It also skips all jobs after the first refused one, set updates and upgrades included. About 511 transfers use up one messenger's day; the fees for that are about 220 STEEM, and the sent amounts can be reused. A transaction that is mined after the wait isn't counted in the budget. **Proof:** `TestAudit2_O13_SpentBudgetKeepsItsTurn`. Pass. **Fix:** keep a separate budget for set updates and votes, go on with other jobs, and book late transactions.

### O-14 No time limit on requests to the own node

**Where:** `hub.go:40-41`. A node that accepts a connection but never answers stops the bridge without a log line. The test saw 30 s of silence and nothing would end it. **Proof:** `TestAudit2_O14_HangingNodeStopsTheBridgeSilently`. Pass. **Fix:** an HTTP client with a 15 s limit, and a warning when a pass takes longer than a minute.

### O-15 An API key in an RPC address reaches the log

**Where:** `remote.go:248` and every place that logs its error. Go puts the full address into connection errors. Operators who set their own provider with a key in the address, and share logs, publish the key. **Proof:** `TestAudit2_O15_ApiKeyInTheLog`. Pass. **Fix:** cut addresses down to the host in error texts.

### O-16 A half-written key file ends the whole oracle

**Where:** `store.go:86-117`, `store.go:59-73`, `../evmbridge.go:139-142`, `../main.go:201`. The key file is created under its final name and then written. A full disk, or a crash before the sync, leaves it empty or cut off. The next start then ends the whole program, the price votes and attestations too. The state file is renamed into place without a sync, so a power loss can damage it as well; that stops only the bridge. **Proof:** `TestAudit2_O16_HalfWrittenKeyFile`. Pass. **Fix:** write to a temporary file, sync, rename. Let a bridge error stop only the bridge.

### O-17 A node that is stuck for 16 to 30 s raises a false alarm

**Where:** `decide.go:27-34`, `runner.go:697`. The own node may be up to 30 s behind before the oracle stops accusing BNB, but three readings take only about 15 s. If the node stalls for 28 s while others go on, a normal new delivery looks like a theft. The alarm must then be cleared by hand. It is one validator, and 6700 is needed for a pause. **Proof:** `TestAudit2_O17_NodeStuckFor28SecondsRaisesTheAlarm`. Pass. **Fix:** require that the own node's block is newer than the first suspicious reading.

---

## Informational

- **O-18 No `recover` in the oracle.** An absurd price from the price website overflows a decimal and ends the whole process. Test: `TestAudit2_O18_NonsensePricePanics` in `oracle/go/audit2_oracle_test.go`. Pass. Fix: check the range of a price before converting it, and catch panics per duty.
- **O-20 `-` is read as the amount 0** (`runner.go:1220-1230`), also `-0`. A typing error in `set-cap` or `set-daily-limit` proposes 0. Found by `FuzzAudit2Text`, no separate test. Fix: accept digits only.
- `bridge status` names two providers but prints only the first one's state (`cli.go:518-558`).
- Confirmations don't keep the 0.1 STEEM reserve for pause votes, only payouts do. SPEC §5 says "always".
- `bridge unpause` takes the later of two answers for the last pause, so one provider can make that vote useless (`cli.go:304-324`).
- When two of a validator's first three providers work together, they decide what it sees. That is a limit of the design; six independent providers and the 7500 rule contain it.
- `setPayee` uses the operator key while the price votes use it too. A clash of sequence numbers costs one retry.
- `r.done` never shrinks, and old RPC clients aren't closed when the list changes. Both grow slowly.

---

## Tools

| Tool | Result |
|---|---|
| `go vet` | Clean |
| `go test -race` on the existing tests | No race |
| staticcheck | 2 style notes about error texts |
| errcheck | Only unchecked prints to the terminal, and one `Close` of the key file (see O-16) |
| gosec | 5 reports, none a problem: 3 number conversions of contract values that fit, 2 file paths from the operator's own setting |
| govulncheck | Package scan: 19 advisories in packages that are linked in. See below |

Native fuzz tests in `audit2_fuzz_test.go`, about 170 s each with 2 workers:

| Test | Runs | Result |
|---|---|---|
| `FuzzAudit2Digest` | 146,633 | No failure |
| `FuzzAudit2Decode` | 64,532 | No failure |
| `FuzzAudit2Agreement` | 218,858 | Found O-19 after 2 s. That case was then left out, and the full run found nothing more |
| `FuzzAudit2Text` (amounts, percentages, RPC lists, token IDs, price names) | 112,830 | Found O-20 after 2 s, then the same |
| `FuzzAudit2Decisions` | 78,848 | No failure |
| `FuzzAudit2Collect` (signatures) | 24,100 | No failure |

**govulncheck.** The scan that shows which functions are really called didn't fit into the 5 GB allowed here, so the triage is by reading. The advisories for `pion/dtls`, `pion/stun`, `go-jose` and `openpgp` are for parts the oracle's own code doesn't use; they come in with the node's libraries. The ones in Go's own `net/http`, `mime/multipart` and `golang.org/x/net` concern code the oracle does use for its requests, mostly as too much CPU or memory. Build with Go 1.26.12 and `golang.org/x/net` 0.64.0. The `cosmos/evm` advisory GO-2025-3684 is listed without a fixed version; it concerns the node, not the oracle, and should be checked there.

**Final run.** All tests of the three packages were run once more with the race detector: no race, and all passed except `TestAudit2_O3_OneAnswerFillsTheMemory`. Under the race detector unpacking is so slow that the time limit cuts it off at 124 MB, below the 200 MB the test asks for. Without the detector it passes (1,281 MB).

## Checked, no problem found

- **What is signed.** Digests match the contracts and `vectors.json` for transfers, sets, votes and key registration. The domain holds chain ID and contract address, and the nonce holds the time of the proposal, so a signature can't be used again elsewhere.
- **On whose word.** Transfers are signed only from what the own node says, and not when it is more than 2 minutes behind. A set is signed only if the weights equal what the oracle works out from live stake. No vote is signed automatically except adding or removing a messenger, and only the hub itself can create those (`votes.propose` refuses these kinds).
- **Collected signatures.** Only signatures by members of BNB's current set are sent, sorted and without repeats, and no more than needed.
- **Upgrades.** The SHA-256 of the code is compared with `code.json`. Unknown code needs `--unpublished`. Two providers must show the same code.
- **Return confirmations.** Two providers must show the same record in a finalized block. Sum, asset, sender and recipient all count.
- **Payout gas.** A fixed limit of 1,000,000, so a recipient can't raise the cost.
- **Keys.** The key file is made with access for the owner only, is never printed, and must differ from the operator key.
- **State file.** Tied to the hub address. `clear-alarm` works while the oracle runs, and the running process doesn't undo it.
- **Shared list.** https only, and at least two providers.
- **Bad records.** One refused confirmation or signature doesn't block others: batches are split. (Payouts: see O-7.)
- **Alarm rules.** Strange sets, upgrades and unpauses are recognised correctly when two providers agree. One clean reading resets the count.
- **Concurrency.** Shared state is behind one lock. No deadlock found by reading, none under the race detector.

## Not checked

- No run against a real SteemVM node, BNB node or testnet. BNB and SteemVM were fake RPC servers, except for the app test in O-7. anvil was not used.
- The Python and JavaScript clients (they have no bridge part), and the Steem side of the Go client, except where it shares things with the bridge.
- The contracts, beyond what the oracle relies on.
- Several oracles together over a long time. Turn order and fee effects were tested one or two oracles at a time.
- Third-party libraries, apart from the size limit in the RPC client and the known-vulnerability check.
- Windows and macOS.

## Changes to the copy

- `docs/docs.go` is a small stand-in. The copy came without the `docs` package, and the node code doesn't build without it. It changes nothing that was tested.
- New tests: `oracle/go/evmbridge/audit2_oracle_test.go`, `oracle/go/evmbridge/audit2_fuzz_test.go` with two saved inputs in `testdata/fuzz`, `oracle/go/audit2_oracle_test.go`, `app/audit2_oracle_test.go`, `contracts/evm-bridge/test/audit/Oracle.t.sol`.
- Tool output is in `audit/tools/`. No existing source file was changed.
