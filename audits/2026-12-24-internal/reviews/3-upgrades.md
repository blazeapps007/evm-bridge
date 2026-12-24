# Audit: the upgrade system of the SteemVM–BNB bridge

Scope: `src/BridgeProxy.sol`, `src/Upgradable.sol`, every `init` and `onUpgrade`, the upgrade votes on both chains, the deployment
tool, `check-storage.sh`, `export-abi.sh` and `code.json`, and the upgrade parts of the Go oracle. Paths below are relative to
`contracts/evm-bridge/` unless they start with `oracle/` or `docs/`.

## Result

No way was found for an outsider, a messenger, or any group below 75% of the weight to replace code or move funds through the
upgrade system. There are two Medium findings:

- The deployer can leave hidden rights behind that the end state doesn't show (U-01).
- On BNB, a faulty `BridgeMinter` release can never be repaired (U-02).

The rest are Low or Informational.

| ID | Severity | Who | Title |
|---|---|---|---|
| U-01 | Medium | The deployer, or whoever holds the deployer's key | Hidden rights can be planted during deployment |
| U-02 | Medium | 75%, by mistake (a faulty release) | A broken `BridgeMinter` can never be repaired |
| U-03 | Low | 75% voting late, then any member or messenger | A late "cancel" becomes a rollback on migrated storage |
| U-04 | Low | 75%, by bad timing | A repair proposed before the pause reaches BNB is refused there and blocks itself |
| U-05 | Low | 75%, by mistake | A second BNB upgrade, or a cancel for the other contract, drops the first |
| U-06 | Low | 75%, by mistake | A skipped release leaves its storage step undone, without any sign |
| U-07 | Low | Any messenger (automatic) | Messengers still apply a BNB upgrade that SteemVM has already ended |
| U-08 | Informational | Anyone | Released code deployed without its constructor can be set up by anyone |
| U-09 | Informational | 75% | An EIP-7702 account is accepted as code |
| U-10 | Informational | None needed | Oracles keep announcing an upgrade that was cancelled |
| U-11 | Low | One RPC provider | One bad provider stops most validators from approving or cancelling BNB upgrades |
| U-12 | Low | The release maker, by mistake | `check-storage.sh` misses several dangerous changes |
| U-13 | Informational | The release maker, by mistake | Wrapped token code and EIP-712 domain are tied to releases without a check (not tested) |

## Findings

### U-01 Hidden rights can be planted during deployment

- **Severity:** Medium. The loss would be total, but it needs a dishonest deployer or a stolen deployer key.
- **Who:** the deployer.
- **Where:** `src/BridgeProxy.sol:28-33`; `docs/evm-bridge/SPEC.md` §2.3 and §12 ("the deployer has no rights").

**Description.** The proxy's constructor runs whatever `code` and `init` it is given, as the proxy. It doesn't have to be the released
code. The end state doesn't show what ran.

**Scenario.**
1. The deployer creates custody's proxy with their own code. That code does the official `init`, approves the deployer for unlimited
   SHERPA and SBD, and then writes the address of the released code into the ERC-1967 slot.
2. The proxy now has the normal code hash, runs the released code and has all the right settings. The hub accepts it.
3. Once users have locked tokens, the deployer calls `transferFrom` on the tokens and takes everything. No vote or wait applies.

The same works for the vault on BNB and the tokens locked there. A second variant sets a non-zero `_gov` on BNB: a second upgrader with
no wait. `_gov` and `_upgrader` have no getters, the proxy isn't in `code.json`, and neither the oracle nor the CLI checks them.

Step 5 of SPEC §12 (check source, code hashes, set, settings) finds the second variant only if someone compares the proxy's
immutables, and doesn't find the first at all. The only traces are the creation transaction, the `Approval` events and the first
`Upgraded` event. The oracle's shortfall alarm compares accounting (`locked`), not real balances, so it wouldn't fire after the theft.

**Proof.** `UpgradeAudit.t.sol`, all pass on the unchanged code: `test_U01_deployerPlantsApprovalsBehindTheReleasedCode`,
`test_U01_sameForTheVault`, `test_U01_hiddenSecondUpgraderOnBnb`.

**Fix.** Add a `bridge verify-deployment` command that anyone can run. For all nine proxies it rebuilds the creation input (released
`BridgeProxy` creation code plus the expected arguments) and compares it with the creation transaction, or recreates the deployment
locally. It also checks that the first `Upgraded` event names the released code. Add getters for `_upgrader` and `_gov`, and publish
the proxy's hash in `code.json`. Make it a required step before `start`. Optionally let the oracle's alarm compare real balances.

### U-02 A broken `BridgeMinter` can never be repaired

- **Severity:** Medium. It is a permanent freeze, but needs a faulty release that 75% approve.
- **Who:** 75% of the weight, by mistake.
- **Where:** `src/BridgeProxy.sol:36-44`, `src/BridgeMinter.sol:363-389`.

**Description.** `BridgeMinter` is its own upgrader and the vault's only upgrader, and there is no gov address on BNB. The rules for
the next upgrade are in the code being replaced. If a release has a fault in signature checks, the stored set, the stored domain or
`queueUpgrade`, no later upgrade is possible. SPEC §2.3 describes a way out for a faulty hub (a chain upgrade), but doesn't say that
BNB has none.

**Scenario.** A release passes the hash and `bridgePart` checks but can no longer verify the set. After `applyUpgrade`, every signed
action is refused, the vault's tokens stay locked, and wrapped tokens can't return.

**Proof.** `test_U02_brokenMinterCantBeRepaired`, passes.

**Fix.** Either or both:
- After `upgradeCode`, let `applyUpgrade` (the old code, still running) check that the set hash, domain, delay and pause state are
  unchanged and that a dry run of the new signature check works; otherwise revert. This catches the likely mistakes, not all.
- Give the proxy a small fixed recovery path, such as a return to the previous code within some days, signed by the set stored in the
  proxy. This adds code that can't be changed, so it needs its own review.

In any case, require a rehearsal of every BNB release on a fork, including one further upgrade after it, and state the limit in the
SPEC.

### U-03 A late "cancel" becomes a rollback on migrated storage

- **Severity:** Low. **Who:** 75% who vote late; any member or messenger decides the race.
- **Where:** `src/SvmBridgeVotes.sol:139-161`, `src/SvmBridgeHub.sol:319-323`, `src/BridgeMinter.sol:375`,
  `oracle/go/evmbridge/upgrade.go:134-135`.

**Description.** Cancelling is a vote for the code in use. "In use" is judged when the vote takes effect, not when it was proposed. If
the upgrade is applied first, the same vote names the old code, so it waits 48 h and then rolls back, applied automatically by the
oracles. The CLI told voters "this only stops an upgrade that waits".

**Scenario.** A cancel is proposed an hour before the upgrade is ready and passes an hour after it. Two days later the old code runs
on storage the new release has already converted. A second attempt at the release then can't run its step again, because
`reinitializer(n)` is used up. A pause, or another vote, stops the rollback during the 48 h.

**Proof.** `test_U03_lateCancelRollsBack_SteemVM`, `test_U03_lateCancelRollsBack_BNB`, both pass.

**Fix.** Give cancelling its own meaning: value 0, or the number of the vote to cancel. A vote for the code in use should do nothing if
that code is no longer in use.

### U-04 A repair proposed before the pause reaches BNB blocks itself

- **Severity:** Low. **Who:** 75%, by bad timing.
- **Where:** `src/BridgeMinter.sol:372` and `:447`, `src/SvmBridgeVotes.sol:109-110`.

**Description.** BNB compares the vote's creation time with the time the pause was mined on BNB, which is later than the pause on
SteemVM. A repair proposed in between counts on SteemVM but is refused on BNB (`Expired`). It stays open on SteemVM for up to 21 days,
and until then the same contract and code can't be proposed again (`AlreadyDone`). Actions that can no longer be carried to BNB (day 14
to 21) block a repeat in the same way.

**Scenario.** In an emergency, validators pause and propose the repair at once, before a messenger has carried the pause. The repair is
lost. The way round it is to deploy the same code at a second address and vote for that, which nothing explains.

**Proof.** `test_U04_repairProposedBeforeThePauseReachesBnb`, passes.

**Fix.** Let the CLI refuse or warn when proposing a BNB upgrade before BNB shows the pause. Let `propose` replace a BNB vote that can no
longer be carried, or close it when it is reported as refused.

### U-05 A second BNB upgrade drops the first

- **Severity:** Low. **Who:** 75%, by mistake.
- **Where:** `src/BridgeMinter.sol:374-377`, `src/SvmBridgeVotes.sol:235-240`; SPEC §6 ("cancels a waiting upgrade of that contract").

**Description.** Only one upgrade waits on BNB, for `BridgeMinter` and the vault together. A signed upgrade of the vault deletes a
waiting one of `BridgeMinter`, and so does a cancel meant for the other contract. The SPEC sentence is therefore wrong for BNB. SteemVM
marks both votes as carried when they are queued and never learns which was applied. So the two can't be upgraded together, and a
release that changes both must work in every mixed state for at least 48 h.

**Proof.** `test_U05_secondBnbUpgradeDropsTheFirst`, passes.

**Fix.** Refuse a new upgrade while one for the other contract waits, or keep one slot per contract. Show the waiting upgrade in the
CLI before a vote. Correct the SPEC. A waiting upgrade also never expires on BNB; give it an end, for example 14 days after `readyAt`.

### U-06 A skipped release leaves its storage step undone

- **Severity:** Low. **Who:** 75%, by mistake.
- **Where:** `src/Upgradable.sol:19-21`, `src/BridgeProxy.sol:39`.

**Description.** Each release may change storage in `onUpgrade` with `reinitializer(n)`. Going from release 1 straight to 3 runs only
release 3's step, and nothing notices that step 2 is missing. It can't be done afterwards, because the version number has moved on.
This is the kind of mistake behind Ronin 2024. Two related points:
- If a later release is deployed fresh, `init` sets version 1, so anyone can call `onUpgrade` afterwards. It must be safe in that case.
- `onUpgrade` takes no values, so anything that differs per deployment must be worked out from storage.

**Proof.** `test_U06_skippedReleaseLeavesItsStepUndone`, `test_U06_onUpgradeIsOpenAfterAFreshDeployment`, both pass.

**Fix.** Let every release name the version it follows, and let its `onUpgrade` revert unless the stored version is exactly that one.
Let `init` of release n use `reinitializer(n)`. Refuse an empty `init` in the proxy's constructor.

### U-07 Messengers apply a BNB upgrade that SteemVM has already ended

- **Severity:** Low. **Who:** any messenger, automatically.
- **Where:** `oracle/go/evmbridge/messenger.go:674-696`.

**Description.** Before applying, a messenger checks that the waiting code was voted for. It doesn't check that SteemVM has since paused
or passed a newer upgrade vote. If the wait ends while the pause or cancel is on its way to BNB, honest messengers put the unwanted
code into effect.

**Proof.** `TestU07MessengerAppliesAnUpgradeSteemVMEnded` (Go), passes.

**Fix.** Skip the job if SteemVM is paused after the vote was created, or a newer `UPGRADE_REMOTE` vote has passed. The contract still
lets a dishonest messenger do it, so pauses must be carried in good time.

### U-08 Released code deployed without its constructor can be set up by anyone

- **Severity:** Informational. **Who:** anyone.
- **Where:** `src/Upgradable.sol:12-14`; `tool/main.go:515`.

The published hash covers the runtime code only. If the code is deployed without its constructor, as the tool's `code … test` command
does, its initialisers aren't locked, but the hash still matches. Anyone can then call `init` on the code's own address. This does no
harm today: the proxy's storage is separate and the released code has no `delegatecall` or `selfdestruct`.

**Proof.** `test_U08_releasedCodeWithoutItsConstructor`, passes.

**Fix.** Let the oracle also check the initialiser slot of the code's address (it must be the maximum version).

### U-09 An EIP-7702 account is accepted as code

- **Severity:** Informational. **Who:** 75%, who can replace code anyway; it matters if they are deceived.
- **Where:** `src/BridgeProxy.sol:47-51`.

An ordinary account that delegates to released code passes `acceptsCode`. Its key holder could later point it at other code, with no
vote. The oracle's hash check refuses such an address, because its code is the 23-byte marker; only `--unpublished` gets past it.
cosmos/evm v0.7.5 switches Prague on by default, so this applies to SteemVM too.

**Proof.** `test_U09_delegatedAccountAcceptedAsCode`, passes.

**Fix.** Refuse code that starts with `0xef01`. Optionally include the code hash in the vote.

### U-10 Oracles keep announcing an upgrade that was cancelled

- **Severity:** Informational. **Who:** nobody has to do anything wrong.
- **Where:** `oracle/go/evmbridge/runner.go:480-494`.

After a SteemVM upgrade was cancelled or replaced, oracles log "BRIDGE UPGRADE: … vote now: bridge pause" every hour, for up to about
three weeks. It could lead to a needless pause, and teaches operators to ignore the most important warning.

**Proof.** `TestU10CancelledUpgradeStillAnnounced` (Go), passes.

**Fix.** Ask `isOpen` for the vote first.

### U-11 One bad RPC provider stops most validators from voting on BNB upgrades

- **Severity:** Low. **Who:** one RPC provider in the voted list.
- **Where:** `oracle/go/evmbridge/upgrade.go:106-123`; compare `snapshot.go:149-165` and SPEC §8.

**Description.** `codeOf` reads the code from two providers and gives up if they differ. SPEC §8 says that a third is asked, and the main
snapshot does so. With one lying provider out of four, 59 of 100 simulated validators could neither approve nor cancel a BNB upgrade.
Cancelling needs the same check. The reads also use the latest block, not a finalized one. An operator can get round it with their own
RPC setting (`ORACLE_EVM_RPCS_<chain>`), and the provider can be voted out.

**Proof.** `TestU11OneProviderBlocksApprovals` (Go), passes.

**Fix.** Use the 2-then-3 rule of `snapshot`, and read a finalized block.

### U-12 `check-storage.sh` misses several dangerous changes

- **Severity:** Low. **Who:** the release maker, by mistake; 75% would then approve it.
- **Where:** `check-storage.sh:18-28`.

**Description.** The script was run on deliberately broken versions (`audit/storage-variants.sh`):

| Change | Result |
|---|---|
| Variable added in the middle, or inside a packed slot; two swapped; `uint64` to `int64`; member added inside a struct in an array | Caught |
| New variable at the end | Passes, correct |
| Member added at the end of a struct in a mapping | Reported, though safe |
| Enum order changed, or a member inserted | **Missed** |
| Fields changed in a namespaced (ERC-7201) struct | **Missed** |
| Vote kinds renumbered | **Missed** |
| Meaning of a mapping key changed (hour to half hour, or the formula in `_group`) | **Missed** |
| Source changed but not rebuilt: it reads the old `out/` | **Missed** |

With one enum member inserted in custody, a return of 1,000 SHERPA pays out 1,000 STEEM after the upgrade. The script isn't run in CI,
nothing ties `storage/*.txt` to the code in use on chain, and the wrapped token and the proxy aren't covered.

**Proof.** `audit/storage-variants.sh` for the table; `test_U12_enumChangePassesTheStorageCheck` for the wrong payout, passes.

**Fix.** Include enum members and constants for vote kinds in the comparison, build first, run it in CI, and record which deployed code
hash each baseline belongs to. Add a test per release that upgrades a filled bridge and completes old transfers. No layout tool finds a
changed key formula; only such a test does.

### U-13 Two more ties between releases that nothing checks

- **Severity:** Informational. From reading the code only; not tested.
- **Wrapped tokens.** The wrapped token's creation code is inside both the vault (BNB) and the token list (SteemVM), which must work out
  the same address. A release that changes the token or the compiler settings must replace both. Otherwise a token added later gets an
  address SteemVM doesn't expect and can't be listed.
- **EIP-712 domain.** `BridgeMinter` stores its domain, while the hub works it out from a library constant. If a release changes the
  version text in one and not the other, BNB refuses everything, pauses included, until the hub is rolled back.

**Fix.** A test that compares the token creation code and the domain on both sides with those of the last release.

## Two upgrade rehearsals

`UpgradeRehearsal.t.sol` builds a new hub and a new `BridgeMinter`. Both change the signed delivery message, add storage and need
`reinitializer(2)`. Both runs pass.

**BNB first, then the hub** (`test_rehearsal_minterFirst`). This works. A signed transfer, a half-signed one, a half-confirmed return, an
open vote and a waiting validator set all survive. A signature from an old oracle for a new transfer is refused. It takes about 99 hours
from the first vote to the end.

**Both at once** (`test_rehearsal_bothAtOnceSplitsTheBridge`). The hub always switches first, because its 48 h start when the vote
passes, and BNB's only when it is carried. Oracles apply it on their own, so an operator can't hold it back. New transfers can't be
delivered in the gap, and a pause in the gap deletes the BNB half. Voting again while paused repairs it. Nothing was lost.

What an operator has to do:
1. Write the new `BridgeMinter` so that it accepts old and new messages.
2. Never skip a release. Run `check-storage.sh` after a fresh build, and review what it can't see (U-12).
3. Release an oracle that understands both versions, and wait until at least 75% of the weight runs it.
4. Deploy the code normally, with its constructor, and check its hash.
5. Vote on BNB's upgrade, wait until BNB runs it, and only then propose the hub's.

What the design doesn't support:
- Switching two contracts at the same moment, even on SteemVM. Each vote is applied on its own, in any order.
- Values passed to the storage step, or a choice of activation time.
- Converting every transfer in one step: transactions are limited to 16,777,216 gas. Convert each record when it's next used.
- SteemVM knowing which code BNB really runs.

Room left under the 24,576-byte limit: 2,472 bytes for the hub (22,104) and 3,384 for `BridgeMinter` (21,192).

## Comparison with known incidents

| Incident | Applies here? |
|---|---|
| Parity 2017: anyone took over a shared library and destroyed it | No. The code's own address is locked, and has no `selfdestruct` or `delegatecall`. |
| Nomad 2022: an upgrade made the zero root trusted | Not today: a zero set hash or domain is never accepted. A future release could repeat it, and nothing checks the state afterwards (U-02, U-06). |
| Audius 2022: the proxy admin overlapped the initialiser's storage | No. The upgrader is an immutable and the initialiser has its own ERC-7201 slot. |
| Wormhole 2022: uninitialised implementation | No. Only code deployed without its constructor is open, and that is harmless (U-08). |
| Ronin 2024: a skipped initialisation step | **Yes, as a possible mistake** (U-06). |
| Pike 2024: shifted storage made the contract initialisable again | No. The initialiser's slot can't shift. `check-storage.sh` catches shifted variables. |
| UUPS: an upgrade removes the ability to upgrade | **Partly.** `upgradeCode` itself is in the proxy and can't be lost, but on BNB the authorisation is in the replaced code (U-02). |

## Checked, no problem found

- **Function names.** No function of the nine contracts has a selector of the proxy (existing test `test_noNameTwice`).
- **Storage.** The ERC-1967, initialiser and reentrancy slots are namespaced and don't overlap ordinary storage. The guard works although
  its constructor never ran for the proxy (`test_ok_slots`).
- **First set-up.** `init` runs in the proxy's constructor, so nobody can come first. The code's own address refuses `init`.
- **Upgraders.** Seven SteemVM contracts: the hub (for the hub, itself) and the gov address. Vault: `BridgeMinter`. `BridgeMinter`:
  itself. No other caller gets through.
- **The gov address.** A normal governance proposal can't act as it: cosmos/evm v0.7.5 refuses an Ethereum message sent through gov, authz
  or interchain accounts, and has no message for a direct EVM call. Read in the source, not run.
- **Wrong targets.** No code, an ordinary account, a precompile, another part of the bridge and a wrapped token are refused
  (`test_ok_noCodeRefused`). The proxy itself, or another proxy, passes `acceptsCode`, but the upgrade reverts and nothing changes
  (`test_ok_proxyAsCodeFails`).
- **Code that changes later.** Code can't be destroyed and replaced at the same address after EIP-6780, unless created and destroyed in
  one transaction. Only U-09 remains.
- **Waiting and pausing.** The 48 h can't be shortened. A pause ends older upgrades on each chain, and a later one works while paused. A
  storage step that fails leaves the old code in place.
- **Replacing itself.** The hub and the votes contract can replace themselves in the middle of a call (`test_ok_votesReplacesItself`).
- **Coins sent by mistake** are refused (`test_ok_noStrayCoins`).
- **Code hash.** Two clean builds, a build with an extra file and single-file builds gave the same hashes, equal to `code.json`. The
  runtime code contains no deployment-specific values, metadata or library links. The hash is taken from the code address in the vote, so a
  proxy in front can't fool it, and normal code can't change between check and use.

With the project's real compiler settings, all 39 tests in the upgrade suites pass: 18 existing and 21 from this audit. So does the whole Go
package `oracle/go/evmbridge`, including the three tests added here.

## Not checked

- No live chain was used. That EIP-6780 and EIP-7702 behave as described on BNB Chain and SteemVM comes from source code and general
  knowledge.
- The testnet deployments weren't inspected for U-01.
- The complete Foundry suite wasn't confirmed: that run hit a time limit before giving results. Only the upgrade suites were run to the end.
- `tool/main.go` was read, not run. It refuses SteemVM mainnet (chain 81630), so the mainnet deployment procedure doesn't exist yet and
  couldn't be reviewed.
- The tests run both chains in one local EVM with mocked staking and prices. The oracles weren't run end to end through an upgrade.
- The new versions in the rehearsals were generated for this audit; a real release will differ.
- The rest of the oracle (snapshots, payouts, fees) was read only where upgrades touch it.

## Test files

- `test/audit/UpgradeAudit.t.sol`, `test/audit/UpgradeRehearsal.t.sol`, `test/audit/next/`
- `oracle/go/evmbridge/audit2_upgrade_test.go`
- `audit/storage-variants.sh`, `audit/repro.sh`, `audit/make-next.sh`
