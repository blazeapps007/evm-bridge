# Bridge contracts: static analysis and formal proofs

Code: `contracts/evm-bridge/src` at commit `0d8cffa` of the main repository (24 December 2026), unchanged. Scripts, raw outputs and proofs are in
`contracts/evm-bridge/audits/2026-12-24-internal/{scripts,raw}` and `contracts/evm-bridge/test/audit/{Formal,FormalFindings}.t.sol`.

**Result: nothing Critical, High or Medium. One Low finding and four notes.** None of the four analysers found a real problem (every result was checked).
All 48 new symbolic proofs hold, and each group of proofs fails when a matching bug is planted.

| ID | Severity | Who | Title |
|---|---|---|---|
| FS-1 | Low | 75% (stolen keys) plus one listed messenger | A pause deletes a waiting validator set, but the same signatures queue it again in the same block |
| FS-2 | Informational | Whoever prepares an upgrade | Another compiler or setting changes where BNB puts new wrapped tokens |
| FS-3 | Informational | Nobody today | solc 0.8.28 has two known optimizer bugs that could apply; newer versions fix one |
| FS-4 | Informational | Nobody | A few refusals in the set-up and listing code have no test |
| FS-5 | Informational | Nobody | The hub has 2,472 bytes left |

## Findings

### FS-1 (Low): a pause deletes a waiting validator set, but the same signatures queue it again in the same block

**Who:** 75% of the weight (in practice stolen bridge keys) plus one listed messenger.
**Where:** `src/BridgeMinter.sol:285-298` (`updateValidatorSet`), `300-306` (`applySet`), `436-449` (`pause`).

A pause ends waiting upgrades for good: `queueUpgrade` refuses anything proposed before the pause. `updateValidatorSet` has no such check, and it uses
up no number until the set takes effect. So the signatures of a deleted set stay good. The specification (section 9, "bridge keys with 7500 weight stolen")
says that the pause deletes both the set and the code, which sounds final.

**Scenario**

1. Thieves with 75% sign a set that holds only their key. A messenger queues it. It must wait 6 hours.
2. The validators pause. The waiting set is deleted.
3. In the same block a messenger sends the same call again. The set waits again.
4. The validators' own replacement set is now refused with `AlreadyQueued`, until the next pause.
5. If no pause reaches BNB for 6 hours, `applySet` works, even though the bridge is paused. The thieves then hold the BNB side alone.

**What limits it:** 75% can do anything by design, and the thieves must win for 6 hours without a break. The Go oracle already votes to pause again when a strange set
waits (`pauseWanted` in `oracle/go/evmbridge/decide.go`), and pausing can be repeated without end. What remains is a race that the validators must keep running, and a
replacement set that thieves can keep out by being first after each pause.

**Proof:** `test_FS1_pausedSetIsQueuedAgainWithTheSameSignatures` (passes on the unchanged code: three pauses, three times queued again, own set refused,
then the thieves' set takes effect while paused).

**Suggested fix:** A check on time alone doesn't help, because thieves can sign again. Better:
- the messenger that carries a pause sends the validators' own set right after it, in one transaction (a small helper contract or a bundle), so nobody gets in between;
- write in the specification that a deleted set can come back, and that the oracles must go on pausing until the validators' own set waits;
- or let a set signed after the last pause replace one signed before it, with the signing time as part of the signed set. That gives the validators a way in, but the thieves too.

### FS-2 (Informational): another compiler or setting changes where BNB puts new wrapped tokens

**Where:** `src/SvmBridgeTokens.sol:244-249` (`wrappedAt`), `src/BridgeVault.sol` (`createWrapped`).

SteemVM works out the address of a new wrapped token from the creation code of `WrappedToken`, and the vault on BNB creates it with its own copy. The
comment there says that the contract may not change on one side alone. The same is true for the **compiler version and settings**: the creation code from 0.8.28 and
from 0.8.39 differs (4,942 and 4,957 bytes). If only one of `SvmBridgeTokens` and `BridgeVault` is upgraded with another compiler, the next
token listed from SteemVM gets another address on BNB than SteemVM shows and checks. Funds aren't at risk, because BNB uses its own address and
transfers go by asset ID. But two rules would guard the wrong address: no transfer *to* the token contract itself, and no listing of a bridge token as a new token from BNB.

**Suggested fix:** add the hash of `WrappedToken`'s creation code to `code.json` and to `test_publishedCode`, and name the compiler in that comment.

### FS-3 (Informational): two known bugs of solc 0.8.28 could apply

The official list names 12 bugs for 0.8.28. For via_ir with the optimizer, two can't be ruled out from the source alone. Both are rated low by the Solidity team:
`YulOptimizerKnowledgeBaseStaleBookkeeping` (fixed in 0.8.38) and `UnusedStoreEliminatorStaleOverlap` (fixed only in 0.9.1). The one rated high,
`TransientStorageClearingHelperCollision` (via_ir and cancun, fixed in 0.8.34), doesn't apply: no contract uses transient storage. The other nine need things the code
doesn't have (recursive structs, ABI coder v1, the old code generator, mutual recursion, `type(C).runtimeCode`, named arguments in `require`, arrays near the end of storage).

**No sign of either bug:** all tests give the same results with 0.8.28 and 0.8.39, each with and without optimizer (see below). That is evidence, not proof.

**Suggested fix:** use 0.8.39 for the next release that changes all contracts anyway (see FS-2). Code size stays the same (hub 22,103 instead of 22,104 bytes) and so does the storage layout.

### FS-4 (Informational): refusals without a test

Coverage is 98 to 100% of lines per contract. What no test reaches (`raw/coverage-missing.txt`), apart from simple reads:
`BridgeMinter.sol:618` (more than 50 tokens, or a cap or limit above the maximum), `SvmBridgeTokens.sol:99` (price rules and tokens of different number), `BridgeVault.sol:30` (no controller),
`SvmBridgeRpcs.sol:34` (an RPC address twice at the start), `Apportion.sol:14` and `32` (nobody or no stake), `BridgeProxy.sol:38` and `SvmBridgeHub.sol:169`, `374`, `557`.
Read by hand, they are right. **Suggested fix:** one test for the first; the others are optional.

### FS-5 (Informational): the hub has 2,472 bytes left

Runtime sizes with the real settings, limit 24,576 bytes: SvmBridgeHub 22,104, BridgeMinter 21,192, SvmBridgeTokens 13,820, SvmBridgeSets 11,279, SvmBridgeVotes 7,896, SvmBridgeCustody 7,045,
BridgeVault 6,868, SvmBridgeFees 5,352, SvmBridgeRpcs 4,167, WrappedToken 3,387, BridgeProxy 1,126. The optimizer already runs for size only. A large fix to the
hub may need code moved to a helper first, which is hard in an emergency. Without the optimizer the hub (42 KB) and the minter (37 KB) can't be deployed at all.

## Checked, no problem found

### 1. Slither 0.11.6

All 102 detectors on `src/`: 124 results, of which 60 false positives and 64 accepted, each with a reason in `raw/slither-triage.md`. The two High ones
(`arbitrary-send-erc20`) are functions that only the hub or the minter can call, with the sender as `from`.
- `slither-check-upgradeability` for all nine contracts behind BridgeProxy: 0 findings from 12 detectors.
- `slither-check-erc` on WrappedToken: ERC-20 and ERC-2612 complete. The only remark is the well-known approval race of every ERC-20.
- Printers (entry points, modifiers, who writes what, function IDs, storage order) were read for functions that change state without a caller check. Only user functions have none (`bridgeOut`, `raiseMessengerFee`, `returnTokens`, `depositTokens`, `claim`, `setPayee`), `pause` on BNB (needs 6700 in signatures) and the empty `onUpgrade`. `reportFee`, `propose`, `describe`, `registerBridgeKey`, `start` and `claimFees` check the caller in their body.
- Own check: BridgeProxy's four functions share no selector with any contract behind it (`raw/selectors.txt`).

### 2. Other analysers

| Tool | Result |
|---|---|
| Aderyn 0.6.8 | 88 detectors, 20 kinds of results, none real (`raw/aderyn-triage.md`). Its makers retired it in November 2026, so it was built from the last public tag |
| Semgrep 1.190.0 with the Decurity rules | 97 rules, 246 results, none real, most of them gas advice (`raw/semgrep-triage.md`) |
| Mythril | Works on the smaller contracts only. Six contracts, 300 seconds and two transactions each: 95 results, none real (`raw/mythril-triage.md`). It never finished its search. The hub, minter, tokens, sets and votes were not run |

### 3. Symbolic proofs (Halmos 0.3.3)

**Existing proofs on the current code** (`raw/halmos-existing.txt`): 37 checks, 420 seconds each, and 900 for the seven that needed another run.
- **34 pass.** One was still open after the first audit: the daily limit covers at least 24 hours, at any second (`check_windowIsAtLeast24h`, 472 seconds).
- **1 passes in part:** `check_weights2` (weights of two validators). Some paths go past 12 loop rounds, and with 40 rounds there was no answer.
- **2 gave no answer in time:** `check_weights2wide` and `check_weights3` (weights of two validators with large stakes, and of three). They were open before too. The tests try every small case (`test_exhaustive2`, `test_exhaustive3`) and random large ones instead.
- None fails.

**New proofs** (`test/audit/Formal.t.sol`, `raw/halmos-new.txt`): 48 checks, **all pass**.

| Subject | Proven |
|---|---|
| BridgeProxy | Only the hub or minter and, on SteemVM, gov change the code; only to code of the same part. `upgradeCode` changes no other storage slot. Nothing in the code behind the proxy can change it (with SvmBridgeFees behind it) |
| Set-up | `init` works once, for all nine contracts, from any stored state. It never works on the code contracts themselves, and no function undoes that (both tried on SvmBridgeFees and BridgeVault) |
| Waits on BNB | Upgrade, validator set and raised limit never take effect early, and strangers can't trigger them. A pause deletes the waiting set and the waiting upgrade, and ends raises queued before it. The first queued set stays. Unpausing needs 48 hours or 9000 |
| Waits on SteemVM | An upgrade never runs early. A pause ends upgrades and raises proposed before it. A newer vote stops an older one. A vote passes once and only within its lifetime |
| Action numbers | A later proposal always has a higher number. Used, old (14 days, 2 days for a pause) and future ones are refused |
| Fees | Fee and arriving amount add up to what was sent; the three shares add up to the fee, and rounding goes to the messenger. The split among validators never gives more than the pool. Everyone is paid once, to the right address. Everything the fee book owes is in custody, and paying it leaves locked funds alone. One validator with less than half of the reported weight can't move the messenger fee past what the others reported |
| Dollar minimum | Never reverts; amounts under the minimum are always refused; a price older than a day, from the future, zero or missing leaves the fixed minimum |
| No limits | "None" (2^128 - 1) never blocks a transfer, and the cap still stops the sum above it. A limit counts at once, and lifting it waits 48 hours |
| `claim()` | Only the recipient, once, no way in again from inside, and a failed claim keeps the right to it |

**Whole-number proofs** (Z3, `scripts/math-proofs.py`) cover what a 256-bit solver can't: rounding never lets an amount under the dollar minimum through and never asks for more than needed;
the split among 1, 3, 13, 50 and 100 validators never exceeds the pool and leaves fewer units than validators; no overflow at the largest inputs allowed.

**Teeth** (`scripts/teeth.py`, `raw/halmos-teeth.txt`): 50 bugs were planted, one at a time, each against the proof that should notice it. **All 50 were caught.** Every
subject in the table has several, but not every single check has its own.

### 4. Tests and coverage

All 254 tests pass with the real settings: 252 that were there and two new ones. Coverage without via_ir (`--ir-minimum` ran out of memory):

| File | Lines | Branches |
|---|---|---|
| BridgeMinter | 98.1% | 98.6% (72/73) |
| BridgeProxy | 100% | 66.7% (2/3) |
| BridgeVault | 100% | 66.7% (2/3) |
| SvmBridgeCustody | 100% | 100% |
| SvmBridgeFees | 98.9% | 100% |
| SvmBridgeHub | 99.2% | 96.7% (88/91) |
| SvmBridgeRpcs | 98.2% | 91.7% (11/12) |
| SvmBridgeSets | 100% | 100% |
| SvmBridgeTokens | 99.2% | 96.2% (25/26) |
| SvmBridgeVotes | 100% | 100% |
| WrappedToken, Upgradable, BridgeTypes, RollingNet | 100% | 100% |
| Apportion | 100% | 60.0% (3/5) |

Coverage says that a line ran, not that its result was checked.

### 5. Compiler

| Build | Tests | Storage layout | `check-storage.sh` |
|---|---|---|---|
| 0.8.28, via_ir, runs 1 (real) | 254 of 254 | | ok, all 9 |
| 0.8.28, no optimizer, no via_ir | 252 of 253 | the same | ok, all 9 |
| 0.8.39, via_ir, runs 1 | 252 of 253 | the same | ok, all 9 |
| 0.8.39, no optimizer, no via_ir | 252 of 253 | the same | ok, all 9 |

(The low-gas test was added after the last three runs.) The one failure is `test_publishedCode`, which compares the code with the published hashes and must fail with any other compiler or setting. The compiler program used has the official checksum.

### 6. Tried and refuted

**Skipping the $5 minimum with too little gas.** If the price call fails, only the small fixed minimum is left, so a sender could try to make it run out of gas. It doesn't work: too little is left for the rest.
`test_ok_lowGasCantSkipTheMinimum` tries 1,700 gas amounts, with a cheap and an expensive price feed.

## Limits of this work, and what was not checked

- Halmos proves the **source** compiled without optimizer, not the deployed bytecode. Loops are followed up to 40 rounds, lists have at most three validators, and signatures are treated as perfect.
- Some proofs use harness contracts that set the starting state directly, fixed numbers where the solver can't multiply (rates, bridge fees, prices), and stand-ins for the other contracts and the price feed.
- Halmos lets the remaining gas be anything. Paths that end in `NotEnoughGas` are left out.
- The bugs that the first audit planted against the 37 existing proofs were not planted again.
- Symbolic work on the hub is missing: it is too large. Its parts are covered one by one, and by the tests.
- The proof "nothing undoes the set-up" ran out of memory for SvmBridgeCustody. It was not tried for the larger contracts.
- Not checked: the Go oracle and command-line tool (only read where FS-1 needed it), deployment scripts, economics, the real precompiles, OpenZeppelin itself, and anything on a live network.
- This was done by an AI working for the project. It doesn't replace an outside audit.
