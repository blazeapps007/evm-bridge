# Audit of the SteemVM to BNB bridge contracts: static analysis, symbolic tests and mutation testing

Contracts at commit b98609c, main repository at 9d29a29. Work done on a private copy, with no transactions or calls to a live chain.
No contract and no existing test was changed. Severity levels follow the rules of this audit.

## Summary

| ID | Severity | Who | Finding |
|---|---|---|---|
| F-1 | High | One validator of any weight | 256 junk votes stop BNB from accepting any action, including pause, unpause and migration |
| F-1b | Medium | One validator of any weight | A junk vote sent first makes every attempt to start a pause fail |
| F-6 | Medium | One validator of any weight | The shared RPC list can be made too large to read, and nothing can be removed from it |
| F-2 | Low | 75%, then one relayer | A raise carried to BNB during a pause isn't cancelled, although the hub refuses the same thing |
| F-3 | Low | One relayer, after a passed pause | A pause that was never carried stays usable for ever |
| F-4 | Low | One relayer, after weights change | A vote that failed and expired on the hub can still pass on BNB later |
| F-5 | Low | 75%, by mistake | A daily limit of 2^255 or more stops all payouts instead of allowing them |
| I-1 to I-7 | Informational | | See below |

All proofs are in `contracts/evm-bridge/test/audit/Findings.t.sol`. They pass on the unchanged contracts, so a pass means the problem
exists. They were run with the real build settings, with an unoptimized build and with solc 0.8.39 (187 of 187 tests pass).

I found no way for an outsider to mint, release or move tokens, and none for signatures below the threshold to pass.

## Findings

### F-1 One validator can stop BNB from accepting any action (High)

- **Who:** one validator of any weight, tested with weight 1 of 10,000.
- **Where:** `BridgeMinter.sol:619` (`nonce > highestNonce + MAX_NONCE_JUMP`), `SvmBridgeHub.sol:285-311` (`signAction`) and `628-651`
  (`_checkNewAction`).
- **Cause:** all actions share one sequence of numbers. BNB refuses a number more than 256 above the highest one it has seen. The hub lets
  any validator create as many actions as it likes, and only prevents two open actions with the same kind, target and value.
- **Scenario:**
  1. The attacker creates 256 votes, for example `SET_MIN_AMOUNT` with 256 different values. This costs about 75 million gas, or about
     0.075 STEEM at 1 gwei.
  2. The next vote has a number BNB refuses. A pause signed by all validators reverts with `StaleNonce`. So do unpause, migrate, settings
     and relayer changes.
  3. Only the attacker's own votes have numbers BNB still accepts. Honest validators could pass one of them as a stepping stone, but the
     attacker chooses what they contain (such as migrations to its own addresses). The hub stops taking signatures for them after 7 days.
- **Effect:** the bridge can't be paused on BNB, which is the main defence against stolen keys. If BNB is already paused, it can't be
  unpaused and the tokens can't be migrated: the wrapped tokens stay frozen, and so does what is locked for them. Deliveries and
  validator set updates use other numbers and aren't affected.
- **It can also happen without an attacker,** after 256 votes in a row that never reach BNB (expired votes, RPC and relay reward votes).
- **The oracle hides it.** `oracle/go/evmbridge/relay.go:799-801` treats `StaleNonce` on a pause as "another relayer's pause was first"
  and reports no error (from reading the code, not run).
- **Proof:** `test_F1_oneValidatorBlocksEveryActionOnBNB`, `test_F1_oneValidatorMakesAPausePermanent`.
- **Fix:** give each kind of action its own sequence, so that PAUSE and UNPAUSE can't be pushed out by others. Alternatives are a BNB number
  given only when a vote passes, or a small limit on open votes per validator (which only makes the attack slower). The relayer should
  report `StaleNonce` when BNB isn't paused afterwards.

### F-1b One validator can delay the start of a pause (Medium)

- **Who:** one validator of any weight that gets its transaction in first.
- **Where:** `SvmBridgeHub.sol:290-295`.
- **Cause:** creating a vote needs the exact next number, and the signature covers that number. If another vote takes the number first, the
  pause reverts with `BadAction`.
- **Scenario:** the attacker sends one junk vote per block, with a higher fee than the others. Every attempt to create the pause in those
  blocks fails and must be signed again.
- **Limits:** the attacker must be first in each block. Once one validator gets the pause created, the others can sign it normally.
- **Proof:** `test_F1b_oneValidatorCanDelayTheStartOfAPause` (20 blocks in a row).
- **Fix:** the separate pause sequence from F-1 also solves this.

### F-6 The shared RPC list can be made unreadable (Medium, close to Low)

- **Who:** one validator of any weight.
- **Where:** `SvmBridgeRpcs.sol:36-38` (`describe`), `53-58` (`list`), `61-73` (`providersWithout`).
- **Cause:** any validator can describe any number of RPC addresses. Entries are never removed, and `list()` returns all of them at once.
- **Scenario:** 1,000 descriptions cost about 170 million gas (about 0.17 STEEM at 1 gwei). `list()` then needs 25.2 million gas, more than the
  25 million in `Instructions/app.toml.example` (`gas-cap`).
- **Effect:** from reading `oracle/go/evmbridge/runner.go`, running oracles keep the list they have, but one that restarts can't load it and
  doesn't serve the bridge until its operator sets `ORACLE_EVM_RPCS_56` or raises `gas-cap`. Votes to remove an RPC get more expensive too.
- **Proof:** `test_F6_oneValidatorMakesTheRpcListUnreadable`. It measures the gas; I didn't run an oracle against it.
- **Fix:** read the list in pages, return only active entries, or limit the number of inactive entries per validator.

### F-2 A raise carried to BNB during a pause isn't cancelled (Low)

- **Who:** 75% must have passed the raise; then any one relayer.
- **Where:** `BridgeMinter.sol:311-334` (`queueSetting`, no check of `paused`), `352-372` (`applySetting`).
- **Scenario:** a raise passes and the bridge is paused. A relayer carries the raise to BNB after the pause. `applySetting` only refuses raises
  queued up to the moment of the pause, so this one applies as soon as the pause ends, if its 48 hours are over. The hub refuses the same raise while
  paused, and the spec says a pause stops raises (§9).
- **Proof:** `test_F2_raiseQueuedDuringPauseSurvivesIt`.
- **Fix:** refuse raises in `queueSetting` while paused, or compare with the time of the unpause.

### F-3 A pause that was never carried stays usable for ever (Low)

- **Who:** one relayer, if a pause passed on the hub and didn't reach BNB.
- **Where:** `BridgeMinter.sol:406-434`.
- **Scenario:** a pause passes, nobody carries it, and the validators unpause the hub. BNB refuses the unpause because it isn't paused, so nothing
  makes the old pause invalid. A relayer can carry it months later and stop the BNB side for at least the time of an unpause vote.
- **Limits:** relayers carry pauses at once, so this needs a failure first. A later pause that does get carried makes the old one invalid.
- **Proof:** `test_F3_uncarriedPauseCanBeUsedMuchLater` (200 days later).
- **Fix:** put an end time in the signed action, or let BNB accept an unpause while not paused, only to use up older numbers.

### F-4 An expired vote can still pass on BNB (Low)

- **Who:** any relayer, once the validators who signed have gained enough weight.
- **Where:** `BridgeMinter.sol:607-645`. The signed action has no end time.
- **Scenario:** a vote gets 50% and expires on the hub. Its signatures are public. Later the same validators hold 75% (or 67% for a pause), and
  a relayer carries the old vote to BNB, where it takes effect. The hub never applies it. The spec says votes must pass within 7 days (§6).
- **Limits:** the signers must still be in the set with the same keys, and no newer action of the same subject may have been carried.
- **Proof:** `test_F4_expiredVoteCarriedAfterWeightsChange`.
- **Fix:** put an end time in the signed action. This also fixes F-3.

### F-5 A very high daily limit stops all payouts (Low)

- **Who:** 75%, by mistake.
- **Where:** `SvmBridgeCustody.sol:133`, `BridgeMinter.sol:263` (`int256(dailyLimit)`).
- **Scenario:** validators vote for `2^256 - 1`, meaning "no limit". Converted to a signed number this is -1, so every payout and delivery reverts
  with `DailyLimitExceeded`. Lowering the limit fixes it at once, but needs another vote. New tokens are safe: their cap is at most `uint128`.
- **Proof:** `test_F5_hugeDailyLimitStopsThePayouts`.
- **Fix:** refuse values above `type(uint128).max` in both places, as for new tokens.

### Informational

- **I-1 Two solc 0.8.28 optimizer bugs may apply in theory.** `YulOptimizerKnowledgeBaseStaleBookkeeping` (0.8.19 to 0.8.37) and
  `UnusedStoreEliminatorStaleOverlap` (from 0.8.13), both rated low, affect optimized via-IR code like this. Reading the source can't rule them out.
  As a cross-check, all tests give the same result with the optimized 0.8.28 build, with an unoptimized build and with 0.8.39, which has the first bug
  fixed. That is evidence, not proof. Building the next release with 0.8.39 or later removes the first bug; the second has no fixed release yet (0.9.1 will have it).
- **I-2 The hub is 758 bytes below the size limit,** so fixes there (such as F-1) need space made first. `BridgeMinter` has 3,853 bytes left.
- **I-3 `stakesNow` reads at most 500 bonded validators** (`SvmBridgeSets.sol:168-169`) and ignores the next page. With more, some
  would silently be left out.
- **I-4 The order of two almost equal large stakes can flip by one point** when three or more validators must be raised to the minimum weight
  (`test_note_orderCanFlipByOne`). The sum is still exactly 10,000, and the test vectors shared with the Go client pass.
- **I-5 The net daily limit is really "limit plus what came in during the last 24 hours".** It also starts at zero in a new minter after a migration, and
  the paused state isn't carried over. The existing tests show the second is intended; the spec should say both.
- **I-6 Stale comment in `foundry.toml`.** It says "shanghai keeps the bytecode valid on either", but the setting is `cancun`, which the code needs (`mcopy`).
- **I-7 `install-deps.sh` checks only the commit of each library,** not whether files in it were changed. `git status --porcelain` would.

## 1. Slither

Slither 0.11.6, all detectors, without `lib/` and `test/`: 97 results. **None is a vulnerability:** 43 are false positives and 54 accepted.
`audit/raw/slither-triage.md` gives the verdict and reason for each one. The original output is in `audit/raw/slither.txt`, `slither.json` and
`slither-checklist.md`; the nine printers are in `slither-print-*.txt`.

| Detector | Results | Verdict |
|---|---|---|
| arbitrary-send-erc20 (High) | 2 | False positive: `from` is always the user who called the bridge |
| arbitrary-send-eth (High) | 1 | Accepted: controller only, within the limits |
| incorrect-equality, reentrancy-no-eth, uninitialized-local (Medium) | 17 | False positive |
| unused-return (Medium) | 3 | 2 false positive, 1 accepted (I-3) |
| missing-zero-check | 7 | Accepted: deployment parameters, or governance only |
| calls-loop | 25 | Accepted: batches sized by the caller, or lists that grow by vote. Slither didn't report the RPC list (F-6) |
| reentrancy-benign, reentrancy-events | 12 | 11 false positive, 1 accepted |
| timestamp | 20 | 9 accepted (waits of hours or days), 11 false positive |
| Others | 10 | Accepted: style, gas, one checked assembly block |

`slither-check-erc` on `WrappedToken`: every ERC-20 and ERC-2612 check passes. The only note is the usual one about changing an approval.

## 2. Symbolic tests (Halmos 0.3.3)

`test/audit/Halmos.t.sol`. **These proofs cover the Solidity source compiled without the optimizer, not the deployed via-IR bytecode.** Signature
recovery is treated as an unknown function and keccak as free of collisions. Loop limits were high enough in every proof, except where noted.

| Proven | Check | Limits |
|---|---|---|
| Wrapped token: only the minter changes supply; mint and burn are exact | `WrappedHalmos` (3 checks) | Any state, any caller, one call |
| Custody: only the controller moves funds or changes settings; governance can only change the controller | `CustodyHalmos.check_onlyControllerActs`, `check_govOnlySetsController` | Any stored state, fixed time |
| Custody: a release never exceeds the balance or the daily limit; fees and other assets are untouched | `check_releaseSteem`, `check_lockSteem`, `check_payFee` | Any stored state, native STEEM, one call |
| Custody: a raise never counts before 48 hours; a lower value counts at once; other assets are untouched | `check_setCapNeverEarly`, `check_setDailyLimitNeverEarly`, `check_setCapTouchesNothingElse`, `check_setDailyLimitTouchesNothingElse`, `check_addAssetKeepsTheOthers` | Any stored state |
| Custody: tokens locked then released twice; the limit after a day; a pause cancels raises | `CustodyFlowHalmos` (3 checks) | One token, amounts up to 2^128, fixed sequence |
| Vault: only the controller acts | `VaultHalmos.check_onlyControllerActs` | One token |
| Minter: pause needs 6,700 and delivery 7,500; repeated or descending indices, and a wrong set, never pass | `check_pauseNeeds6700_*`, `check_deliverNeeds7500_*`, `check_noSignatureNoEffect`, `check_wrongSetRefused` | Exactly 3 validators, up to 3 signatures, any weights, addresses and signatures |
| Minter: a new set is always well formed; strangers can't deliver | `check_newSetIsWellFormed`, `check_strangersCantDeliver` | Same |
| Net flow window: two amounts, and every hourly step of a day | `RollingHalmos.check_twoAdds`, `check_countsFor24hourSteps`, `check_hourNumbers` | One or two amounts, hourly steps |
| Weights with one validator | `ApportionHalmos.check_weights1` | n = 1 |

**The proofs can fail.** I broke ten checks one at a time (`audit/raw/halmos-teeth.txt`). Nine were caught by the matching proof.
`check_tokenLimitNextDay` doesn't notice a window one hour too short, because it moves a whole day ahead; `check_twoAdds` does.

**Not proven:**
- `check_windowIsAtLeast24h` (any start and any time in seconds): stopped after 420 s without a result. Replaced by the hourly checks above.
- `check_noRaiseBefore48h`, all settings in one proof: stopped after 90 s. Replaced by the four separate checks above, which pass.
- `ApportionHalmos.check_weights2`: passes for stakes up to 255, but Halmos warns that not all loop paths were explored. `check_weights3` and `check_weights2wide` (any stakes) got no answer in 600 s each. The division is too hard for
  the solver, so I tested weights by brute force instead (`Apportion.t.sol`): every pair of stakes from 1 to 300, every triple from 1 to 46, and 3,000 random
  sets of up to 150 validators. The sum is always 10,000, every weight is at least 1, and each is close to the exact share.
- `BridgeMinter` with more than 3 validators, and the hub as a whole, weren't tested symbolically.

## 3. How good are the 89 existing tests? (mutation testing)

`audit/scripts/mutate.py` makes one small change at a time in the contracts (a removed check, `<` for `<=`, a swapped `&&`, a removed line) and runs the tests. A change that no test notices is a survivor.
There were 1,157 changes, 23 of which don't compile. Tests ran on the unoptimized build, which is 20 times faster. Removed events weren't tried.

| Contract | Changes | Caught by the existing tests | Caught with the new tests |
|---|---|---|---|
| BridgeMinter | 270 | 214 (79%) | 264 (98%) |
| BridgeVault | 22 | 19 (86%) | 20 (91%) |
| SvmBridgeCustody | 106 | 83 (78%) | 106 (100%) |
| SvmBridgeHub | 366 | 275 (75%) | 352 (96%) |
| SvmBridgeRpcs | 47 | 32 (68%) | 46 (98%) |
| SvmBridgeSets | 131 | 108 (82%) | 122 (93%) |
| SvmBridgeTokens | 110 | 98 (89%) | 110 (100%) |
| WrappedToken | 14 | 13 (93%) | 14 (100%) |
| Apportion | 42 | 38 (90%) | 39 (93%) |
| BridgeTypes | 15 | 12 (80%) | 15 (100%) |
| RollingNet | 11 | 11 (100%) | 11 (100%) |
| **Total** | **1,134** | **903 (80%)** | **1,099 (97%)** |

**231 changes survived the existing tests.** `audit/raw/mutation-survivors.md` lists each one with its verdict:

- **196 were missing tests.** The new tests catch all of them: 86 tests in `MissingMinter`, `MissingCustody`, `MissingHub`, `MissingLists` and `MissingEdges`, plus `Apportion.t.sol`.
  I suggest moving them into the main test suite. The contracts were right in every case.
- **24 change nothing that matters,** such as `<` for `<=` where both sides are equal, or one of two identical checks.
- **8 remove a `nonReentrant`** where a second guard, or the order of the writes, still stops the attack. Keep them as a second protection.
- **3 change how the staking list is paged,** which the mock ignores. Only a test against the real precompile can check them.

The most important gaps in the existing tests:

| Could be removed or changed without a failing test | Now tested by |
|---|---|
| All checks of a new validator set (order, zero weights, sum of 10,000), and its number | `test_malformedSetsRefusedEvenIfSigned`, `test_setNumbersFollowEachOther` |
| The signatures needed to remove a relayer on BNB | `test_removeRelayerNeedsSignatures` |
| The cap when minting, on both chains | `test_mintStopsAtTheCap`, `test_wrappedMintStopsAtTheCap` |
| The 48 hours before a higher daily limit counts in custody | `test_dailyLimitRaiseWaits48h` |
| The recount of votes when the weights change | `test_votesAreRecountedAfterASetChange`, `test_repeatedVoteTriggersARecount` |
| The refusal of raises on the hub while paused | `test_raisesRefusedWhilePausedLoweringNot` |
| Every "this hub is retired" check | `test_retiredHubRefusesEveryWrite` |
| The exact window of 256 numbers | `test_nonceWindowIsExactly256` |
| The chain and hub that a bridge key registration is bound to | `test_keyRegistrationDomain` |

## 4. Coverage and sizes

**`forge coverage --ir-minimum` doesn't work on this code:** the compiler stops with "stack too deep" (`audit/raw/coverage-ir-minimum-failed.txt`). I measured with the plain unoptimized compiler instead.

| Contracts in `src/` | Lines | Branches |
|---|---|---|
| 89 existing tests | 97% (1,035 of 1,063) | 74% (208 of 280) |
| With the new tests | 99% (1,055 of 1,063) | 98% (274 of 280) |

Details for each file are in `audit/raw/coverage-existing-tests.txt` and `coverage-with-new-tests.txt`.

| Contract | Runtime size | Left below 24,576 |
|---|---|---|
| SvmBridgeHub | 23,818 | **758** |
| BridgeMinter | 20,723 | 3,853 |
| SvmBridgeTokens | 11,687 | 12,889 |
| SvmBridgeSets | 10,885 | 13,691 |
| BridgeVault | 6,552 | 18,024 |
| SvmBridgeCustody | 5,652 | 18,924 |
| WrappedToken | 3,387 | 21,189 |
| SvmBridgeRpcs | 2,891 | 21,685 |

## 5. Build and dependencies

- **Libraries.** The pinned commits are the official tags: OpenZeppelin v5.7.0 (`cab19933`) and forge-std v1.11.0 (`8e40513d`). Neither copy has changed files.
- **Test runs.** `audit/raw/forge-real-settings-final.txt` and `forge-solc-0.8.39.txt` are the final runs. The older `forge-real-settings.txt` and `forge-solc-newer.txt` show one failure in a new test (`test_wrappedMintStopsAtTheCap`). That was a mistake in the test, not in the contracts: with via-IR, `block.timestamp` inside a loop is read only once, so the second `vm.warp` did nothing. It is fixed.
- **Compiler.** The solc 0.8.28 binary has the SHA-256 from the official list. The Docker image in `forge.sh` is pinned by digest.
- **Known compiler bugs.** The official list has 12 for 0.8.28. Two may apply in theory (I-1). The rest need features this code doesn't use, such as
  transient storage, recursive structs, mutual recursion or `type(C).runtimeCode`, or the old code generator
  (`audit/raw/solc-bugs-0.8.28.txt`). One, about writing storage arrays of extreme size, can't occur in practice.
- **Settings.** `optimizer_runs = 1` only trades gas for size. `bytecode_hash = "none"` with `cbor_metadata = false` makes the bytecode reproducible, but
  the deployed code then holds no hash of its source, so publish exact build settings with each release.
- **Cancun opcodes** (`mcopy`, `push0`): the code needs them. The spec says all target chains have them. I didn't check this on a live chain.

## Checked, no problem found

- Reuse of signatures between chains, contracts and kinds of message; signatures with a high `s`; the zero address as recovered signer.
- Reentrancy through a listed token, through a recipient of STEEM and through a fee payee (tests with hostile contracts).
- Double payment of a return, a delivery, a fee or a reward; counting a vote twice, also after a set change.
- Malformed validator sets, even when correctly signed; skipped or repeated set numbers.
- A retired hub refuses every write, and can't be started.
- Paging, and removing relayers from the middle of the list.

## Not checked

- The deployed contracts, their settings and bytecode on any chain.
- The Go oracle, apart from the lines named in F-1 and F-6; the Python and JavaScript clients; the deployment scripts.
- The real staking precompile: all tests use the mock from the existing test suite.
- The economics: whether limits, fees and rewards are set well.
- Tokens whose balances change on their own or that can freeze accounts; validators must not list them. Tokens with a transfer fee are refused by the contracts.
