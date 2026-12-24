# Audit: the BNB Chain side and the tokens

Date: 24 December 2026. Method: manual line-by-line review of `BridgeMinter`, `BridgeVault`, `WrappedToken`, `BridgeProxy`, `Upgradable`, `BridgeTypes`,
`RollingNet`, and of `SvmBridgeTokens`, `SvmBridgeVotes` and `SvmBridgeSets` where they must agree with the minter. Contracts at commit 5e6043c (`src/` as in 18073cc).

Tests: `contracts/evm-bridge/test/audit/BnbSide.t.sol`, 20 tests, all pass on the unchanged code with the real compiler settings. `test_BNB…` prove findings,
`test_ok_…` are checks that found nothing. Run: `forge test --match-contract BnbSideTest -vv`.

**Result:** nothing that lets an outsider, a messenger or a minority of validators take or create funds. One Medium, five Low, six Informational.

| ID | Title | Severity | Who |
|---|---|---|---|
| BNB-01 | Stolen keys with 6700 weight stop every key change and every repair on BNB, for good | Medium | 67% (stolen bridge keys) |
| BNB-02 | A vote BNB can never accept anymore still blocks the same vote on SteemVM | Low | Nobody needed; happens by timing |
| BNB-03 | A pause lifted before it reached BNB can still pause BNB for two days | Low | One validator of any weight, or any messenger |
| BNB-04 | A signed validator set never gets too old, and an outdated one can take the new one's place | Low | Any messenger |
| BNB-05 | A daily limit below the minimum also closes the way home | Low | 75%, by mistake |
| BNB-07 | `init` accepts a vault that somebody else can upgrade, and no view shows it | Low | The deployer, once |
| BNB-06 | Raises and upgrades waiting on BNB never expire | Informational | Any messenger |
| BNB-08 | Messenger turns aren't enforced on chain | Informational | Any messenger |
| BNB-09 | A token that only BNB listed can never be listed again | Informational | Follows from a wrong release |
| BNB-10 | Tokens that change after listing | Informational | The token's owner |
| BNB-11 | Queued upgrades share one place | Informational | Any messenger |
| BNB-12 | Outdated comment | Informational | |

## BNB-01 Stolen keys with 6700 weight stop every key change and every repair on BNB, for good

**Medium.** Who: whoever holds bridge keys with 6700 weight. They don't need 7500, so they can't mint.
Where: `BridgeMinter.sol:436-449` (`pause` deletes `nextSet` and `nextUpgrade`), `:285-297` (`updateValidatorSet`: one place, first come), `:363-380`.

That 67% can pause is known. This is more: the spec gives the cure for stolen keys, "Set updates work while paused, so stolen bridge keys can be replaced: register new keys, update the set,
then unpause" (§3.1), and that cure doesn't work while the thief is active.

- A new set waits 6 hours, and every pause deletes it. A pause on BNB needs only signatures: no proposal on SteemVM, no place on the messenger list (any key in the set may send it).
- The validators still have all their keys, but even 10000 weight can't put the new set in: `setDelay` and the deletion apply whatever weight signed.
- The same pause deletes a waiting upgrade, so the contract can't be repaired either.
- With the nonce dated one hour ahead, the pause can't even be lifted by all validators until that hour is over (`unpause` refuses a pause from the future).
- With 7500 the thief can also put its own set in the only place in the queue, and keep honest messengers off the list for an hour at a time with nonces dated ahead. The validators then have to pause again within every
  6 hours, forever; one lapse and the thief's set is in force.

Scenario: keys of validators with 7499 weight leak. The validators pause, register new keys, sign the new set with 100% and queue it. Five hours later the thief sends a pause from one of the stolen
keys. The set is gone. Repeat. SteemVM can be saved by a chain upgrade; BNB can't. All wrapped tokens on BNB can't be returned, and tokens in the vault stay locked, until the thief stops.

Proof (all pass):
- `test_BNB01_stolenPauseKeysStopKeyRotationForever`: 30 days, 120 attempts signed by all validators, all deleted by keys with 7499. Control: without a pause the same set takes effect.
- `test_BNB01_stolenPauseKeysStopRepairsToo`: the same for an upgrade, over 18 days.
- `test_BNB01_futurePauseStopsEvenAFullUnpause`
- `test_BNB01_thiefsSetTakesThePlaceInTheQueue`

Suggested fix: let a set signed with `FAST_UNPAUSE_THRESHOLD` (9000) take effect at once and replace a waiting one. The validators keep their own copies of stolen keys, so they can always reach that; a thief with 67% to 89% can't.
Refuse a pause nonce dated ahead by more than a few minutes, or let a 9000 unpause accept it. This changes who can do what with 9000 weight, so it needs a decision. I didn't build or test the fix.

## BNB-02 A vote BNB can never accept anymore still blocks the same vote on SteemVM

**Low.** Where: `SvmBridgeVotes.sol:108-110` and `:200-235` against `BridgeMinter.sol:351`, `:372` and `_action`.

The two sides end a vote at different moments. BNB refuses an upgrade or raise proposed before BNB's own pause, and any action over 14 days old. SteemVM compares with its own, earlier pause and allows 21 days. In between, the vote is
dead on BNB but "open" on SteemVM, and `propose` refuses the same change with `AlreadyDone`.

- SteemVM is paused at 12:00, BNB at 12:10. A repair of the minter proposed at 12:05 passes, but BNB refuses it for good, and the same repair can't be proposed for 21 days. Way out: deploy the same code at another address, or pause SteemVM once more.
- A token closed on SteemVM whose vote reached BNB after 14 days: BNB stays open, and a new vote is refused with `NoChange`. Way out: vote to open, then to close.
- The same for `ADD_TOKEN` between day 14 and 21 (by reading, not tested). Way out: describe the token again, under a new number.

Proof: `test_BNB02_deadVoteBlocksTheSameVote`, `test_BNB02_closeThatMissedBnbCantBeRepeated` (pass).

Fix: treat a vote carried by nobody as closed after 14 days, and allow a second proposal of a vote that passed but wasn't carried (its nonce is higher, so it wins on BNB). For kinds BNB also has, drop the `NoChange` check, or skip it when the last such vote wasn't carried.

## BNB-03 A pause lifted before it reached BNB can still pause BNB for two days

**Low.** Who: any key in the validator set, even with weight 1, or a messenger. Where: `BridgeMinter.sol:457` (`unpause` needs BNB to be paused, so `lifted` can't be raised in advance), `:441`.

The pause passes on SteemVM, no messenger carries it, and 9000 weight lifts it at once on SteemVM. BNB refuses the unpause with `NotPaused`. For two days after the proposal, one validator can still carry the old pause and
stop BNB. It works once per such pause, and the same 9000 signatures lift it at once. Normally every messenger carries a pause within seconds, which is why this is Low.

Proof: `test_BNB03_liftedPauseStillWorksOnBnb` (pass).

Fix: let `unpause` run while BNB isn't paused, only to raise `lifted`.

## BNB-04 A signed validator set never gets too old, and an outdated one can take the new one's place

**Low.** Who: any messenger. Where: `BridgeTypes.sol` `SET_TYPEHASH` (no time), `BridgeMinter.sol:285-297`.

Actions expire after 14 days, sets don't. If a set was signed but never carried (no messenger, or replaced by a later proposal), it stays valid until BNB moves past its number. A messenger can carry it instead of the new one with the same number. The
new one is then refused, and the next update can start 24 hours later at the earliest. If the new set was to remove a stolen key, that key stays that much longer; weights can be months old. SteemVM's validators
really signed the old set, so the alarm "a set SteemVM never made" has no reason to go off.

Proof: `test_BNB04_outdatedSetIsStillAccepted` (pass; a 90-day-old set with a replaced key wins).

Fix: add the creation time to the signed set and refuse old ones, or let a set with a later creation time replace a waiting one. That changes the signature format, so it's easiest before mainnet.

## BNB-05 A daily limit below the minimum also closes the way home

**Low.** Who: 75%, by mistake. Where: `BridgeMinter.sol:589` (`amount > a.dailyLimit`), `SvmBridgeVotes._check` (checks the minimum against the limit, but not the limit against the minimum).

`returnTokens` refuses less than the minimum and more than the daily limit. If validators lower the limit under the minimum, for example to 0 as a soft stop, no amount passes and nobody can bring wrapped tokens home.
The spec says the way home always goes on (§2.2, about closing). Raising the limit again takes 48 hours. Lowering the minimum works at once, but not if the limit is 0.

Proof: `test_BNB05_lowDailyLimitClosesTheWayHome` (pass).

Fix: in `_check`, refuse a daily limit under the token's minimum. Name closing the token as the way to stop only new transfers.

## BNB-07 `init` accepts a vault that somebody else can upgrade, and no view shows it

**Low.** Who: the deployer, once, before launch. Where: `BridgeMinter.sol:206`, `BridgeProxy.sol:18-19`.

`init` checks `vault.controller()`, but not who may change the vault's code. A deployer can give the vault's proxy its own address as `gov` (or as `upgrader`) and later replace the code without a vote or a wait. The same goes for the
minter's own `gov`. Both addresses are immutables without a view, so the only way to see them is to compare the proxy's constructor arguments or bytecode. The published code hashes cover the code behind the proxies, not the proxies.
The repository's own deploy tool sets both correctly.

Proof: `test_BNB07_vaultWithAnotherUpgraderIsAccepted` (pass: the deployer changes the vault's code at will).

Fix: add views `upgrader()` and `gov()` to `BridgeProxy`, have `BridgeMinter.init` check the vault's, and make the oracle check both proxies before the first signature. Until then, put "compare the constructor arguments of every proxy" on the launch list.

## Informational

**BNB-06 Raises and upgrades waiting on BNB never expire.** `BridgeMinter.sol:382`, `:391`. SteemVM drops a passed vote after 21 days; on BNB a queued raise or upgrade can be applied by any messenger a year later. Oracles apply them at once, so it matters
only if all messengers stopped. `test_BNB06_queuedChangesNeverExpire`. Fix: refuse them some days after `readyAt`.

**BNB-08 Messenger turns aren't enforced on chain.** §7 says "only one messenger may send at any moment". That's how the oracle behaves, not a rule: any listed messenger can copy a waiting delivery, pay more gas and earn its fee, and the other one pays for a
refused transaction. `test_BNB08_turnsAreNotEnforced`. Outsiders can't do it. Say so in the spec; there's no loss for users.

**BNB-09 A token that only BNB listed can never be listed again.** `BridgeMinter.sol:617`. If the vault's `WrappedToken` differs from the one inside `SvmBridgeTokens` after an upgrade of only one of them, BNB creates the token at another address than `wrappedAt`, and the
oracles rightly refuse to confirm it. BNB then refuses the same token under any other number. No release does this today. `test_BNB09_tokenHalfListedStaysSo`. Fix: a release check that both contain the same creation code.

**BNB-10 Tokens that change after listing.** The vault measures what arrives, not what leaves. A token that starts to take a fee on transfers gives the recipient less than was signed. A token that shrinks balances, or charges the sender on top,
leaves the vault short, and the last ones to withdraw wait. A recipient the token has frozen blocks its own transfer for good, with no refund. All of it follows from the token's owner; the spec's list for voters should name these three.

**BNB-11 Queued upgrades share one place.** Documented, but the effect is easy to miss: if votes for the minter and for the vault both passed, a messenger that carries the later one first makes the earlier one invalid (`StaleNonce`), and it needs a new vote.
A release that changes both contracts can't bring them in together: between the two are 48 hours, so each version must work with the other's old one.

**BNB-12 Outdated comment.** `WrappedToken.sol:52` mentions "BridgeMinter's migration", which doesn't exist: nothing in `BridgeMinter` calls `setMinter`.

## Checked, no problem found

- **Signatures.** High `s`, `v` other than 27 or 28, the zero address, repeated, unsorted and out-of-range signers, extra signatures after the threshold, a changed set: all refused or harmless. The set is compared as a hash over number, signers and weights.
- **Hashing.** I rebuilt the four hashes of `vectors.json` (delivery, action, validator set, token) from the text of the spec alone, with a separate script (`audit/eip712.py`): all equal. The domain has the proxy's address, not the code's, because `init` runs through the proxy.
- **Replay** between kinds, targets, contracts, chains, sets and code versions: `test_ok_kindsDontMix`, and by reading: nonces, delivered ids and the domain live in the proxy's storage and survive an upgrade.
- **Nonces.** Age limits exact to the second in both directions for a pause and for the rest (`test_ok_ageLimits`); two votes of one second are ordered by number (`test_ok_twoActionsOfOneSecond`); a skipped older vote can't come back.
- **Pause and unpause.** An unpause can't lift a later pause. A pause older than the last lifted one is refused. A pause ends waiting raises, set and upgrade, and raises and upgrades proposed before it; it doesn't touch messenger changes, lowered limits or signatures, as the spec says.
  Several blocks with the same timestamp (BNB makes one every 0.45 s) don't open a gap: the comparisons include the equal second.
- **Set, setting and upgrade queues.** Replaced raises are refused, cancelled raises can't return, a failed upgrade step changes nothing. Both sides accept any signed set with the next number, so they can't drift apart for good.
- **Limits.** "None" is 2^128 - 1. Amounts of 2^128, 2^255 and 2^256 - 1 are refused; the whole range can be minted and returned three times within a day without overflow (`test_ok_noLimitExtremes`). For tokens from BNB, an amount over 2^255 would turn negative
  in the daily sum, but the vault then refuses it, because it isn't locked.
- **Reentrancy.** A listed token whose code is itself a messenger with valid signatures can't deliver twice or start another delivery from inside one, and what it reads then is already up to date (`test_ok_reentryThroughTheVault`). Deposits and returns use the same guard. The
  guard works behind a proxy although its constructor never ran there.
- **Token agreement.** `wrappedAt` uses the vault's proxy as creator, which is the address that really creates (existing tests compare both). IDs, names up to 64 bytes, decimals and the 50-token limit agree; a wrapped token can't be listed as an original.
- **Tokens.** No return value, hooks, freeze lists: handled. `WrappedToken`: ERC-20 and ERC-2612 as in OpenZeppelin; the permit name is the symbol for long names, which `eip712Domain` reports correctly.
- **Bare code** behind the proxies: no function does anything for a stranger, even with a made-up set and valid signatures (`test_ok_bareCodeIsUseless`). `init` can't be called again, `onUpgrade` does nothing today.
- **Gas.** With 100 validators a delivery costs 1.1 million gas and a set update 1.2 million; with 500, 4.3 and 5.6 million. All under 2^24, a common limit per transaction. SteemVM has 13 validators today.
- **Reorganizations.** Nothing on BNB depends on block numbers or hashes; the contracts only record them. A dropped delivery can simply be sent again.

## Not checked

- The Go oracle, apart from reading when it votes for a pause again. The hub, custody, fees and prices only where they meet the minter.
- Real BNB nodes: nothing was sent to any live chain. BNB's current gas limit per transaction wasn't looked up; 2^24 is an assumption.
- Of the existing tests, the invariant suite and the exhaustive weight suite: a full run hit the time limit on a busy computer. The other 266 tests, mine included, pass.
- No symbolic proof, long fuzzing or storage-layout comparison between releases.
- The real code of USDT, USDC or other tokens on BNB. None is listed at launch.
- The suggested fixes are not built or tested.
