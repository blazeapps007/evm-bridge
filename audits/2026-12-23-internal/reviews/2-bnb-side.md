# Audit: BridgeMinter, BridgeVault, WrappedToken and the token list

Contracts at commit b98609c, Go oracle at 9d29a29. Manual line-by-line review plus Foundry proofs in
`contracts/evm-bridge/test/audit/Minter.t.sol` and `MinterChecks.t.sol` (17 tests, all pass on the unchanged contracts; the
existing 89 tests pass too).

| ID | Finding | Severity | Who |
|---|---|---|---|
| M-01 | One validator can make BNB refuse every later vote, including pause | **High** | One validator of any weight |
| M-02 | Stolen 7500 keys lock the real validators out in one transaction, so the limits don't hold | **High** | 75% (stolen keys) |
| M-03 | A raise queued during a pause survives it and applies the moment it ends | Medium | 75% |
| M-04 | The nonce limit can be chained: a pause no hub vote can lift | Medium | 67% + a listed relayer |
| M-05 | Deliveries of zero destroy waiting and future transfers outside the daily limit | Medium | 75% |
| M-06 | `migrate` doesn't check its target; a wrong one can brick everything for good | Medium | 75%, by mistake |
| L-01 | Pausing needs a listed relayer | Low | Listed relayers |
| L-02 | A migration drops the pause, the daily window and waiting raises | Low | 75% |
| L-03 | A daily limit of 2^255 or more stops all deliveries | Low | 75%, by mistake |
| L-04 | A pause lifted on SteemVM before it was carried stays usable for ever | Low | One listed relayer |
| L-05 | Migration gas grows with every token and meets BNB's per-transaction limit at about 90 | Low | — |
| I-01 to I-06 | Informational | Info | — |

---

## M-01 One validator can make BNB refuse every later vote (High)

**Who:** one validator of any weight (proved with 1 of 10000). **Where:** `BridgeMinter.sol:619` with `SvmBridgeHub.sol:289-293, 653-658`.

`BridgeMinter` accepts an action only if its nonce is at most `highestNonce + 256`. `highestNonce` moves only when an action is
*carried* to BNB. The hub takes its nonces from the length of `_actions`, and any member can append to that with `signAction`: there is
no limit per validator, and the vote doesn't have to pass. So the two counters can be driven apart.

**Scenario**
1. A validator with weight 1 signs 257 votes, e.g. `SET_CAP` on asset 0 with 257 different values. This used 71 million gas, about 0.07 to 0.08
   STEEM at the 1 gwei floor.
2. Every new vote now has a nonce more than 256 above BNB's `highestNonce`. `pause`, `unpause`, `migrate`, `addRelayer`,
   `removeRelayer`, `addToken` and `queueSetting` all revert with `StaleNonce`, even with 9999 of 10000 signatures.
3. For 7 days the validators could still pass one of the attacker's own votes to move the window, but the attacker chose what they say
   (such as a cap of 1 wei) and can add more. After 7 days they expire on the hub (`Expired`) and nothing made through the hub can ever
   get through.

SteemVM pauses, BNB doesn't. An attack on BNB can't be stopped, the contract can't be replaced, and relayers can't be changed.
Deliveries, returns and set updates go on.

**Way out:** 7500 sign an action with a nonce inside the window by hand, outside the hub. The contract accepts that, but neither the hub nor
the shipped oracle can do it. That's why this is High and not Critical.

**Without an attacker** the same happens slowly: relayer requests nobody approves, expired votes and votes about SteemVM only (kinds 20 to 23) all
use up nonces without moving `highestNonce`.

**Proof:** `test_M01_oneValidatorDisablesPauseAndEveryAction` PASS, `test_M01b_unapprovedRelayerRequestsUseUpTheWindow` PASS,
`test_M01a_recoveryNeedsSignaturesMadeByHand` PASS (the way out).

**Fix:** on the hub, limit how many open votes one validator may have, and give votes their BNB nonce only when they pass (or keep separate
counters for BNB and hub-only actions). A larger window alone only raises the price. If the numbering stays, let `BridgeMinter` accept
`pause` whatever its distance, with a separate pause counter.

## M-02 Stolen 7500 keys lock the real validators out in one transaction (High)

**Who:** whoever holds copies of bridge keys with 7500 weight. **Where:** `BridgeMinter.sol:272-286`.

Known and accepted: 75% can do anything *within the daily limits*. This goes beyond that and contradicts SPEC §9 ("The thief gets
at most one daily limit per token and direction before the oracles pause; can't unpause for 48 hours"). That relies on the owners,
who still have the same keys, being able to pause. But `updateValidatorSet` takes effect at once, for any set.

**Scenario**
1. The thief adds itself as relayer (`addRelayer` lets the new relayer carry its own approval).
2. It calls `updateValidatorSet` with a set of one: its own new key, weight 10000.
3. The owners vote to pause. BNB answers `WrongSet`, now and for ever: they can't pause, migrate or change anything again.
4. It takes one daily limit a day, and after 48 hours any limit it likes: the whole vault and unlimited unbacked wrapped tokens.

What's locked on SteemVM stays protected by the hub's own set and custody's limits. The BNB vault and every holder of wrapped tokens lose everything.
The existing `test_attackDrill` covers only a thief who doesn't do this.

A slower variant: a migration signed outside the hub. It takes 7 days, a pause doesn't stop it, and the oracle wouldn't notice, because it only
asks BNB about nonces it knows from the hub and has no alarm for an unknown set or action (`checkHealth` in `runner.go`; read, not tested).

**Proof:** `test_M02_setTakeoverLocksValidatorsOut` PASS: five daily limits of a BNB token taken at once and 1e12 wSTEEM minted, with 9999 of the
real weight unable to pause.

**Fix:** let the previous set keep the right to pause for a few days after a set update, and refuse a further set update for some time after one. Make the
oracle raise the alarm at once when BNB shows a set hash, a waiting action or a relayer that SteemVM doesn't know. If this is accepted instead, correct
SPEC §9, since the limits then don't bound a key theft.

Related: while paused, BNB refuses set updates, so stolen keys can only be replaced by first lifting the pause that keeps the thief out.

## M-03 A raise queued during a pause survives it (Medium)

**Who:** 75%. **Where:** `BridgeMinter.sol:311-333, 365`.

`queueSetting` doesn't look at `paused`. A raise queued after the pause gets `queuedAt > pausedAt`, so the check in `applySetting` doesn't
cancel it, and its 48 hours run while the bridge is paused. The pause also takes 48 hours, so both end together. SPEC §9
says pausing stops raises, and the hub does refuse them (`SvmBridgeHub.sol:337, 340`).

**Scenario:** the owners pause. The thief queues a cap and a daily limit 200 times higher one second later. 48 hours after that it lifts the pause, applies both
and delivers, all in one block. The owners never have a moment to react to the higher limit, unless they paused again in time.

**Proof:** `test_M03_raiseQueuedDuringPauseAppliesAtUnpause` PASS: 1,000,000 unbacked wSTEEM instead of 5,000.

**Fix:** revert with `IsPaused` in `queueSetting` if it is a raise and the contract is paused.

## M-04 The nonce limit can be chained (Medium)

**Who:** 67% together with a listed relayer. **Where:** `BridgeMinter.sol:617-623`.

The comment and SPEC §6 say a signed action with a huge nonce can't block its subject, "such as a pause nobody could ever lift". The limit applies to
one step only. Each carried action raises `highestNonce`, so the next may be 256 higher again.

**Scenario:** 40 transactions put the last pause more than 10,000 nonces ahead of the hub. Every `UNPAUSE` made on the hub has a small nonce and is
refused as stale, even with 9999 weight. The hub path only leads out through a migration: at least 7 days.
With 75%, the same trick works for every subject, for example to keep the hub from replacing a malicious migration or removing the
thief's relayer.

**Proof:** `test_M04_chainedJumpsMakeAPauseUnliftable` PASS (it also shows the migration working).

**Fix:** together with M-01. For example: `unpause` with 9000, or 7500 after the wait, names the pause it lifts (`pausedAt` or the pause's nonce) and doesn't
compete with it for nonces; or limit how far `highestNonce` may move per day.

## M-05 Deliveries of zero destroy transfers outside the daily limit (Medium)

**Who:** 75%. **Where:** `BridgeMinter.sol:249-269`.

`deliver` accepts an amount of 0 and any id. A delivered id is used up for good, also for every replacement contract
(`delivered` asks `previous`), and SteemVM has no refund. So the daily limit doesn't bound this damage.

**Scenario:** a thief signs `Deliver(id, 0, thief, 0)` for every waiting transfer and for the next thousands of ids. All waiting transfers are
lost for their users, up to the full cap, and so is each later one until the counter has passed the used ids. One wei works as well as zero.
The money stays locked in custody and only a chain upgrade could free it.

**Proof:** `test_M05_zeroDeliveriesDestroyWaitingTransfers` PASS: 20,000 STEEM (four daily limits) stuck, `netMinted` still 0.

**Fix:** store amount and recipient with the delivery (they are already in `_deliveries`) and give the hub a way to resolve an id whose
delivery doesn't match the request, by a vote with a wait. Refusing zero amounts is right but not enough. At least describe the recovery in the spec.

## M-06 `migrate` doesn't check its target (Medium)

**Who:** 75%, by mistake. **Where:** `BridgeMinter.sol:343, 357-364`; the CLI checks only the address format (`oracle/go/evmbridge/cli.go:225-232`).

`migrate` only asks for code at the address. The real check is `adopt()`, seven days later, and that is only as good as the target: a
contract whose fallback accepts any call passes it. WBNB's does, and so do some wallets and proxies. All wrapped tokens
and the vault then belong to a contract that can't use them. Nothing can undo that: the old contract answers `Migrated`.
There is also no way to cancel a waiting migration: a pause doesn't stop it, and a newer vote must name another contract. Someone
trying to cancel by naming a harmless contract could cause exactly this.

A wrong target that does refuse `adopt()` costs another 7 days, which matters if the reason was a fault.

**Proof:** `test_M06_migrationToAPermissiveContractBricksEverything` PASS (with a pause in between).

**Fix:** in `migrate`, and again after `adopt()`, require `BridgeMinter(newMinter).previous() == address(this)` and
`vault() == vault`, and that the new `setHash()` equals the current one. Let `MIGRATE` with the contract's own address mean "cancel". Have the CLI compare the
target's code and constructor values before voting.

---

## Low

**L-01 Pausing needs a listed relayer.** `BridgeMinter.sol:405-407`. The signatures alone prove the decision, yet `pause` also has `onlyRelayer`. If the listed
relayers are offline, out of BNB or unwilling (there may be one or two at launch), 67% can't pause. Adding a relayer needs 7500, so between 6700 and
7499 there's no way at all. *Proof:* `test_L01_noPauseWithoutARelayer` PASS. *Fix:* let anyone carry a pause.

**L-02 A migration drops the pause, the daily window and waiting raises.** `adopt`, `BridgeMinter.sol:199-213`. The new contract starts unpaused with
an empty 24-hour window, while the hub is still paused and the oracles don't vote for a pause because the hub is paused already (`votePause`). Raises
waiting on BNB are lost although the hub counts them as carried, so SteemVM may later accept transfers BNB refuses. *Proof:*
`test_L02_migrationDropsPauseWindowAndRaises` PASS: two daily limits delivered within an hour. *Fix:* take over `paused` and `pausedAt`, and start the
window with the old `netMinted`; or describe it.

**L-03 A daily limit of 2^255 or more stops all deliveries.** `BridgeMinter.sol:263`, also `SvmBridgeCustody.sol:133`. `int256(dailyLimit)` turns
negative. Voting for "no limit" with the largest number does the opposite. `describe` limits the cap to 2^128, `SET_CAP` and `SET_DAILY_LIMIT` don't.
A lower limit repairs it at once. *Proof:* `test_L03_hugeDailyLimitStopsDeliveries` PASS. *Fix:* refuse values above 2^128 - 1 in
`queueSetting` and on the hub.

**L-04 A pause lifted on SteemVM before it was carried stays usable.** If 9000 lift a pause within minutes and no relayer had carried it yet, BNB refuses the
unpause (`NotPaused`), so the pause is never outdated. Any listed relayer can carry it at any later time and stop BNB, for 48 hours or until 9000 react.
*Proof:* `test_L04_uncarriedPauseCanBeUsedLater` PASS, a year later. *Fix:* let `unpause` use up its nonce when nothing is paused.

**L-05 Migration gas grows with the token list.** `applySetting` and `adopt` write every token again: measured 0.78 million gas for 3 tokens and about 179,000 for
each further one. Since the Osaka/Mendel fork (April 2026) BNB Chain refuses transactions above 16,777,216 gas (BEP-652), which is reached at about 90
tokens, fewer with many relayers. Tokens can't be taken off, so past that point the contract can never be replaced. *Proof:* `test_L05_migrationGas`
PASS (up to 43 tokens; the 90 is calculated). *Fix:* a maximum number of tokens, or a migration in several steps.

## Informational

- **I-01 The window can block for up to a day after a large return.** Returns make room for more deliveries; when they drop out of the 24 hours first, the net is above the limit
  and everything waits. It errs on the safe side. `test_I01_windowBlocksAfterALargeReturn` PASS.
- **I-02 Tokens with a freeze list.** Delivering a token from BNB to a frozen address reverts for ever, and its wrapped tokens are already burned. It blocks only
  itself. If the issuer freezes the vault, all of that token is stuck. Add this to "Check before voting" in SPEC §2.2.
- **I-03 Few checks on settings.** `queueSetting` accepts a minimum above the daily limit and a daily limit of 0, which close the way home, and any value other than 1 as "closed".
- **I-04 Recipients on SteemVM.** `returnTokens` refuses the hub, custody and the token itself, but not the token list, sets, RPC list, other listed tokens or, for a
  token from BNB, its wrapped contract on SteemVM. Tokens sent there are lost to the sender.
- **I-05 Constructor.** Nothing checks the hub, custody, SteemVM chain ID or delays, also for a replacement. Zero delays are possible. Compare them before voting.
- **I-06 Permit label.** For names over 31 bytes the permit domain uses the symbol. Apps that build the domain from `name()` instead of `eip712Domain()` will get a refused
  signature. No funds at risk; worth a line in the docs.

## Checked, no problem found

- **Signatures:** low `s` only (the constant is right), `v`, zero address, unsorted, repeated and out-of-range signers, changed weights
  (`test_ok_signatureChecks` PASS). Type hashes, array encoding and domains match SPEC §10; the existing vectors pass.
- **Replay:** other chain, other contract, old contract after a migration, hub domain against minter domain, one action kind as another.
- **Validator set:** stored hash covers nonce, signers and weights; next nonce only; sorted, no zero weights, sum exactly 10000.
- **Order of actions:** an older raise can't replace a newer or lower value; add/remove relayer and pause/unpause share a group.
- **Migration:** only `previous` can call `adopt`; before that the new contract accepts nothing; the old one can't mint, release, burn or lock afterwards, nor use up
  ids; a second waiting migration goes stale; tokens listed meanwhile move along; ids delivered before stay delivered over several generations.
- **Amounts:** the casts are safe for real amounts, because the cap (wrapped) or the locked amount (vault) stops anything near 2^255.
- **Vault:** fee-on-transfer refused; tokens without return values work; calls back into `depositTokens` and `returnTokens` are refused by the guard
  (`test_ok_oddTokens` PASS); only the controller can call it; nobody else can reach its CREATE2 salts.
- **Token list and minter agree:** `wrappedAt`, `remoteVault` (nonce 1 of the first minter, unchanged by migrations), ids, decimals, names up to 64 bytes; a token can't be
  listed twice, nor a wrapped token of this bridge, even if described before the wrapped one was listed.
- **Relayer list:** removal keeps the indexes right, also for the last one; an empty list can be refilled with 7500.
- **BNB blocks and reorgs:** several blocks with the same time don't break the pause check (it cancels on equal times); records carry their block number so oracles can wait for finality.
- **WrappedToken:** ERC-20 and ERC-2612 as in OpenZeppelin 5.7; a permit works once, on one token, until its deadline (`test_ok_permit` PASS).

## Not checked

- No formal proof and no long fuzzing here. OpenZeppelin's code was taken as correct.
- Hub, custody and set logic only where they meet the BNB side. The Go oracle only by reading the parts named above; not run.
- No test on a real BNB node: reorgs, mempool behaviour and the gas limit come from reasoning and BNB Chain's published fork notes.
- The deployed testnet contracts weren't compared with this source.
- L-05's gas was measured inside one test transaction, with the contracts' addresses made cold again, so a real one can differ a little.
- The severity of M-02, M-03 and M-05 depends on how far "75% is trusted" is meant to go. They are listed because they pass the daily limits.
