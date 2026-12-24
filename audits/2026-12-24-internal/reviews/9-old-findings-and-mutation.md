# Fix verification and mutation testing

**Code:** contracts at commit `5e6043c` (`src/` as in `18073cc`), specification draft 6, Go oracle at main repository commit `0d8cffa`.
**Date:** 24 December 2026. **By:** an AI reviewer working alone, without seeing the other reviewers' work.

**Question 1:** are the 47 findings of the [audit of 23 December](../../2026-12-23-internal/README.md) really fixed in today's code?
**Question 2:** how good are the contract tests?

## Summary

| Old findings | Fixed | Partly fixed | Still open | Gone | Changed shape |
|---|---|---|---|---|---|
| High (4) | 4 | | | | |
| Medium (14) | 5 | 4 (M-1, M-9, M-12, M-13) | 1 (M-8) | 2 (M-4, M-14) | 2 (M-5, M-10) |
| Low (15) | 12 | 1 (L-7) | 1 (L-10) | 1 (L-2) | |
| Informational (14) | 1 | 3 (I-7, I-9, I-14) | 10 | | |

M-6 and M-7 are counted as fixed for what the report described, but each leaves a way around (RT-3, RT-2).

**All four High findings are fixed,** and every attack on those fixes failed. Removing a fix makes at least one test fail, for each of them.

New or remaining problems:

| ID | Severity | Who | Problem |
|---|---|---|---|
| [RT-1](#rt-1) | Medium | A thief with 67% of the keys | Stolen keys can't be replaced on BNB: the thief's pause deletes the new validator set every time |
| [RT-2](#rt-2) | Medium | A thief with 75% of the keys | Votes for lying RPC providers outlive the pause and the key change, and honest messengers put them into effect |
| [RT-3](#rt-3) | Medium | A messenger, or whoever gets transactions in around a messenger's, with about 0.5 to 1% of the stake | Stake moved within one block still blocks a set update, a day at a time |
| [RT-4](#rt-4) | Low | One validator, in a rare order of events | A stray pause vote can come alive again and BNB refuses it |
| [RT-5](#rt-5) | Low | 75%, by mistake | A faulty new `BridgeMinter` shuts BNB for good |
| [RT-6](#rt-6) | Low | Anyone with a little STEEM on BNB | Many small returns delay the oracle's alarm by about a minute |
| [RT-7](#rt-7) | Low | By chance | A node up to 30 seconds behind can still set off the alarm |
| [RT-8](#rt-8) | Low | Whoever deploys, by mistake | The four waiting times aren't checked |
| [RT-9](#rt-9) | Low | Growth | A set update no longer fits in one transaction from somewhere between 70 and 100 validators |
| [RT-10](#rt-10) | Informational | | Smaller points, among them the dollar minimum above a daily limit |
| [RT-11](#rt-11) | Informational | | `FIXES.md` says a few things that aren't true (any more) |
| [RT-12](#rt-12) | Informational | | What the tests didn't notice |

No Critical or High problem was found in this part of the audit.

**Mutation testing:** all 1,794 changes were tried. Of the 1,765 valid ones, the existing tests notice 1,625 (92.1%). 82 showed a missing test; those are written now. The other 58 make no difference or can't be seen in these tests. None showed a mistake in a contract.

## Findings

Proof tests are in `contracts/evm-bridge/test/audit/Retest.t.sol` and `oracle/go/evmbridge/audit2_retest_test.go`. A name with `open` shows a problem that is still there:
the test passes today and has to be turned around after a fix. All pass on the unchanged code, with the real compiler settings (329 contract tests in total, 0 failures).

<a id="rt-1"></a>
### RT-1 Stolen keys can't be replaced on BNB while the thief keeps pausing
**Medium.** Old M-5 in another shape. **Who:** a thief with copies of keys worth 67%. **Where:** `BridgeMinter.sol:443-445` (`pause` deletes `nextSet` and `nextUpgrade`), `:285-297` (6-hour wait).

Set updates now work while paused, so that owners can replace stolen keys (SPEC §3.1). But a new set waits 6 hours on BNB, and *any* pause deletes it, also a pause the thief signs. The thief
signs one with the stolen copies, outside the hub, and may carry it itself with one of those keys.

**Scenario:** keys worth 75% are stolen. The oracles pause, the owners register new keys, and all validators sign the new set. A messenger queues it. Five hours later the thief sends a pause, and the set is gone.
This repeats for as long as the thief pays the gas on BNB. The thief can't win either (the owners delete its set the same way), so BNB stays paused, and tokens in the BNB vault stay locked. New code waits 48 hours and is deleted the same way.
On BNB there's no gov address that could step in. What's locked on SteemVM can still be saved by a chain upgrade.

**Proof:** `test_M5_open_thiefDeletesTheReplacementSet` (20 rounds; the set was signed by 9,999 of 10,000). Passes.

**Why not High:** it needs 67% of the keys, and funds are frozen, not taken. **Is it known?** SPEC §9 accepts that 67% can pause, but §3.1 and the table in §9 promise that stolen keys can be replaced.

**Fix:** let a pause leave a waiting set alone if keys with 9,000 weight signed it. That much can already unpause at once, so it gives nobody new power within 48 hours. Tried on a scratch copy: the proof then fails and all H-4 tests still pass.
It doesn't help if the thief has over 10% of the keys *exclusively*. If this isn't changed, the specification should say it.

<a id="rt-2"></a>
### RT-2 Lying RPC providers outlive the pause and the new keys
**Medium.** Around the fix for M-7. **Who:** a thief with 75% of the keys, plus operators who overlook it. **Where:** `SvmBridgeVotes.sol:228-230` (`_counts`), `:146-150`; oracle `messenger.go:335-358` (`applyVotes`).

A pause ends every raise and every upgrade that was proposed before it. The three other votes that wait 48 hours go on: a new RPC address, the bridge fee, and the messengers' minimum balance. A passed vote needs nobody's keys any more,
and there's no vote that stops it (`REMOVE_RPC` is refused until the address is in). It even takes effect during a pause.

**Scenario:** before the pause, the thief describes three addresses of its own under three provider names and passes the votes. The validators pause, replace all keys and believe they are safe. After 48 hours an **honest messenger applies the three
votes by itself**, as it does with every passed vote. From then on half of the providers are the thief's, more if it added more. An oracle believes two providers that agree (`snapshot.go:150`). If the right ones are asked first in oracles with 75% of the weight, returns that never
happened are confirmed and paid from custody.

**Proof:** `test_M7_open_lyingProvidersOutliveThePauseAndTheKeys` and `test_M7_open_otherWaitingVotesSurviveAPause`. **Not proven:** the forged returns at the end. How often each oracle asks which provider first was read, not run.

**Doubt about the rating:** the votes and the RPC list are public, and operators can vote the addresses out at once after they were added. Someone who checks open votes after a theft would see them. It's Medium because the loss would be everything in custody, after a recovery that looked complete.

**Fix:** a pause should end every vote that waits. One line in `_counts`: add `ADD_RPC`, `SET_BRIDGE_FEE` and `SET_MESSENGER_MIN_BALANCE` to `ends`. Tried on a scratch copy: both proofs fail, the other tests for these votes pass.

<a id="rt-3"></a>
### RT-3 Stake moved within one block still blocks a set update
**Medium.** A way around the fix for M-6. **Who:** a listed messenger is best placed; anyone who gets one transaction in just before and one just after `startSetUpdate`. It takes 0.5 to 1% of the bonded stake for one block.
**Where:** `SvmBridgeSets.sol:101-106`, `SvmBridgeHub.sol:410-415`; oracle `runner.go:427-442`, `decide.go:184-199`.

Oracles now allow a difference of 50 points between a proposed set and their own calculation. That covers a small delegation. But they can only read the state at the *end* of blocks: before, after and now. Someone who delegates just before
`startSetUpdate` and withdraws just after it, all in the same block, makes a set that differs from all three. Above 50 points every oracle refuses, and the next try is possible only 24 hours later, whether anybody signed or not.

**Consequence:** the validator set on BNB doesn't change for as long as somebody repeats this daily. Stolen keys stay valid, and validators who left keep their weight.

**Proof:** `test_M6_open_sandwichedStake` (three days in a row; contract side, with a stand-in for the staking precompile) and `TestAudit2M6OpenSandwichedStakeIsRefused` (oracle side: 0.5% accepted, 1% refused).

**Not proven:** the order of transactions on a real node. Undelegated stake is also locked for the unbonding time, so repeating this for weeks ties up more money, but doesn't cost it.

**Fix:** let `startSetUpdate` run again after, say, an hour if the waiting set hasn't reached 7,500. The attacker then has to win every hour, not once a day. Or two steps: announce in one block, compute in a later one that the caller can't choose.

<a id="rt-4"></a>
### RT-4 `lifted` can go down, and an old pause vote comes alive
**Low.** M-1 in another shape. **Who:** nobody can force it alone; needs a pause that only BNB knows. **Where:** `SvmBridgeVotes.sol:133` (`lifted = a.value`).

Two unpause votes may be open at once if they name different pauses. If the one with the higher value passes first and the other one later, `lifted` drops again. A pause vote from between the two then counts again. It's the only pause vote the hub
allows for up to a day. When everybody joins it, SteemVM pauses and BNB answers `StaleNonce`.

**What limits it:** the oracle compares both sides and votes again, and a second pause by hand works (shown in the proof).

**Proof:** `test_M1_open_liftedCanGoDown`. **Fix:** `if (a.value > lifted) lifted = a.value;`. Tried: the proof then fails.

<a id="rt-5"></a>
### RT-5 A faulty new `BridgeMinter` shuts BNB for good
**Low.** M-10 in the shape it has with upgrades. **Who:** 75%, by mistake. **Where:** `BridgeMinter.sol:363-389`, `BridgeProxy.sol:47-51`.

New code is accepted if it answers `bridgePart()` with the right name. Nothing checks that it can still do its work. `BridgeMinter` is the only one that can replace its own code and the vault's. If the new version can't, nobody can repair BNB: its proxies have
no gov address, unlike those on SteemVM.

**Why Low and not Medium as before:** the oracle's command refuses code that isn't published with the release, the storage check runs before a release, and there are 48 hours to notice. A plain wrong address is now refused.

**Proof:** `test_M10_open_faultyMinterCantBeReplaced` (tokens in the vault stay there).
**Fix:** after an upgrade of itself, `applyUpgrade` asks the new code for `setHash()` and reverts if it isn't the same as before. Tried: the faulty code is refused and real upgrades still work. It catches gross mistakes only.

<a id="rt-6"></a>
### RT-6 Many small returns delay the alarm
**Low.** What is left of M-13. **Who:** anyone who has some wSTEEM. **Where:** oracle `runner.go:1023-1079` (`payReturns`), `hub.go:515-531`, `runner.go:59`.

The way from BNB is free (at least 1 STEEM per return, and the sender gets it back). Each oracle pays up to ten returns in one pass, one after the other, and waits for each to be mined. Nothing else runs meanwhile: no look at BNB, no alarm, no vote to pause.
With blocks of 6 seconds that is about a minute instead of a few seconds. A thief can send a few hundred returns first and then has more time.

**Proof:** `TestAudit2M13OpenPayoutsHoldUpTheAlarm`: ten payouts, each waiting for its own block (0.65 seconds in the test), took over 6.5 seconds in one call. The effect on a running network was calculated, not measured.
**Why Low:** without limits a thief takes everything in one transaction anyway; the delay matters only once limits are voted.
**Fix:** at most one or two payouts per pass, or pay in a separate loop.

<a id="rt-7"></a>
### RT-7 A node slightly behind can still set off the alarm
**Low.** What is left of M-12. **Who:** by chance. **Where:** oracle `decide.go:33` (`nodeNotSecure = 30 s`), `runner.go:697`.

A node less than 30 seconds behind may accuse BNB. Three readings take about 10 seconds. If a transfer was requested, signed and delivered within the time the node lags, the oracle sees a delivery "never requested", stops, and stays stopped until its operator clears it. In practice a
transfer rarely takes under 30 seconds, so this is a narrow window.

**Proof:** `TestAudit2M12OpenSlightlyBehind` (29 seconds behind). **Fix:** ask for about 10 seconds, or require that the node's block is newer than the BNB block of the delivery.

<a id="rt-8"></a>
### RT-8 The waiting times aren't checked
**Low.** I-9, only partly fixed. **Who:** whoever deploys, by mistake; validators check the settings before they start. **Where:** `BridgeMinter.sol:195-219`, `SvmBridgeVotes.sol:80-90`, `SvmBridgeHub.sol:179-193`, `SvmBridgeCustody.sol:78`.

`init` accepts zero for the raise, unpause, upgrade and set delays. The four are a plain list of numbers, so a wrong order isn't noticed either. With zeros, H-4 is back: a thief's set counts in the same block. There's no vote to change a delay later, only an upgrade.
The set delay must also be longer than the hour of clock difference BNB allows, or a pause dated ahead could block the owners' pause for the whole wait (6 hours is fine).

**Proof:** `test_I9_open_delaysAreNotChecked`. **Fix:** refuse delays below fixed minimums in each `init`. Tried for `BridgeMinter`.

<a id="rt-9"></a>
### RT-9 A set update needs too much gas from about 80 to 90 validators
**Low.** L-7, half fixed. **Where:** `SvmBridgeSets.sol:173-260`.

| Validators | Gas for `startSetUpdate` (real compiler settings, stand-in for the staking precompile) |
|---|---|
| 13 | 2.1 million |
| 70 | 13.4 million |
| 100 | 21.3 million: over the 16.8 million (2^24) one transaction may have |

The real precompile may cost more, so these are lower bounds. The oracle's gas margin is fixed. The storage is as before. 100 is the chain's maximum, 13 are active today. **Proof:** `test_L7_setUpdateGas` (three sizes).
**Fix:** pack signer and weight in one slot, or store only the hash, before there are 70.

<a id="rt-10"></a>
### RT-10 Smaller points
**Informational.**
- **The dollar minimum can be above the daily limit.** Then no transfer to BNB is possible: too small or over the limit. The fixed minimum is checked when it's voted on; the dollar minimum, the price and a limit lowered later aren't. `test_I7_open_minimumAboveTheLimit`.
- **An unpause that names a pause only BNB knows counts as a proposal,** so somebody out of proposals can't open it. Any other validator can. `test_H2_open_unpauseForBnbOnlyCountsAsAProposal`. The specification says pausing and unpausing are always possible.
- **An unpause carried more than 14 days late** leaves BNB paused and SteemVM open, and the same vote can't be repeated. Pausing and unpausing once more works. `test_H3_unpauseCarriedTooLate`.
- **Code a thief votes in through the hub isn't an alarm,** only an hourly warning in the log (`runner.go:478-503`). The specification says so. An alarm for code that isn't in the oracle's own list of published code would be better.

<a id="rt-11"></a>
### RT-11 What `FIXES.md` gets wrong
**Informational.** The file says itself that the contracts became upgradable later. Still, somebody who reads only the tables is misled:

| It says | True today |
|---|---|
| M-5 "Fixed: set updates work while paused" | They do, but a thief can stop them (RT-1) |
| M-6 "Fixed" | Not against stake moved within a block (RT-3) |
| M-7 "Fixed" | For raises and upgrades. Other waiting votes survive (RT-2) |
| M-10, M-14, L-2, L-6 describe migrations; L-6: "a test migrates all of them in one transaction" | There are no migrations any more, and no such test |
| "Pausing and unpausing are always possible" (H-2) | Except an unpause for a pause that only BNB knows (RT-10) |
| I-9 "Fixed: constructors check their settings" | The delays aren't checked (RT-8) |
| "The hub now has 3,026 bytes free. `BridgeMinter` is the tight one, with 888" | Hub 2,472, `BridgeMinter` 3,384 (measured). The hub is the tight one |
| M-9: "for a chain upgrade to return" | A voted upgrade can do it too |

The test for M-1 named there doesn't test the fix: `test_M1_strayPauseVoteIsHarmless` passes without it, because the stray vote has simply run out. `test_M1_strayVoteOlderThanTheLiftedPause` does.
`KnownLimits.t.sol` still describes M-8, M-9 and L-10 correctly.

<a id="rt-12"></a>
### RT-12 What the tests didn't notice
**Informational.** None of these is a mistake in the contracts. Each was a change that broke something important while every contract test still passed:
- one validator alone could confirm a delivery (and so say who gets the fees), or that a vote was carried to BNB;
- BNB kept a validator set as "waiting" after it took effect, so no second update could follow;
- fee reports older than a day still counted;
- the 48-hour wait began again when somebody signed a pause late;
- on BNB, an old approval could bring back a removed messenger;
- describing an RPC address in use switched it off;
- the snapshot didn't show a waiting validator set, which is how oracles notice a theft;
- in the oracle, the alarm for an unknown validator set (H-4) could be taken out.

`test/audit/Missing.t.sol` (47 tests) and two of the new Go tests now cover them.

## All 47 old findings today

"Without the fix" names a test that fails when the fix is taken out (raw list: `raw/old-findings-fix-removed.md`). **New** = written for this report. Paths are under `contracts/evm-bridge/src/` or, for `.go`, `oracle/go/evmbridge/`.

| ID | State | Evidence | Variation tried | Without the fix |
|---|---|---|---|---|
| H-1 | **Fixed** | `SvmBridgeCustody.sol:148-181`: 100,000 gas, unclaimed, `claim`; `hub.go:420-440`, `runner.go:1066-1069` | Fee payee that burns gas; recipient that calls back in; payer who sends too little gas | `test_H1_hostileRecipientCostsLittle`; **new** `test_H1_payeeThatBurnsGas`, `test_H1_payerCantMakeTheRecipientGiveUp`; `TestPayoutGasIsBounded`, `TestFailedPayoutsStop` |
| H-2 | **Fixed** | `BridgeMinter.sol:654-677`, `SvmBridgeVotes.sol:103-114, 249-254` | A month of junk by every route at once, then pause, upgrades on both chains, unpause | `test_H2_junkVotesDontStopRealOnes`, **new** `test_H2_safetyFunctionsAfterTheJunk` |
| H-3 | **Fixed** | `SvmBridgeVotes.sol:226-227`, `BridgeMinter.sol:453-473` | Hub and votes contract replaced in mid-pause; unpause carried too late | `test_H3_unpauseOnlyLiftsWhatItNames`, **new** `test_H3_votesUpgradedWhilePaused` |
| H-4 | **Fixed** | `BridgeMinter.sol:285-306, 436-449` | New code instead of a new set; thief queues again while paused, five times | `test_H4_stolenKeysCantReplaceTheSetAtOnce`, **new** `test_H4_stolenKeysCantReplaceTheCodeAtOnce`; `TestMemberCarriesAPause`, **new** `TestAudit2H4UnknownSetRaisesTheAlarm` |
| M-1 | **Partly** | `SvmBridgeVotes.sol:226`, `BridgeMinter.sol:442`. RT-4 | Two unpause votes in the wrong order | **New** `test_M1_strayVoteOlderThanTheLiftedPause`, `test_pauseThatWasLiftedBeforeItArrived` |
| M-2 | **Fixed** | `SvmBridgeVotes.sol:103-114`: proposed first, signed later | The same proposal just before mine: I join it | No single line to take out; `test_M2_twoProposalsInOneBlock`, **new** `test_M2_sameProposalFirst` |
| M-3 | **Fixed** | `SvmBridgeRpcs.sol:76-81`: only addresses in use | 300 descriptions among other junk | `test_M3_rpcListOnlyHoldsWhatIsInUse` |
| M-4 | **Gone** | No reward for messenger changes; they count as proposals (`SvmBridgeVotes.sol:119-122`) | | `test_M4_cyclingEarnsNothing` |
| M-5 | **Changed shape** | `SvmBridgeHub.sol:410`. RT-1 | Thief pauses again and again | `test_M5_keyRotationWhilePaused` |
| M-6 | **Fixed as described** | `decide.go:184-199`. RT-3 | Stake that comes and goes within the block | `TestCheckWeights`, **new** `TestAudit2M6OpenSandwichedStakeIsRefused` |
| M-7 | **Fixed as described** | `BridgeMinter.sol:349-351, 396`, `SvmBridgeVotes.sol:228-230`, `SvmBridgeCustody.sol:225-233`. RT-2 | Raise back to "none"; the votes that aren't raises | `test_M7_pauseEndsEveryRaise`, **new** `test_M7_raiseToNoneIsCancelledToo` |
| M-8 | **Still open** (said so) | `BridgeMinter.sol:272-274`. Matters once limits are voted; the first limit after "none" catches everything on its way, a cap too | From "none", by limit and by cap | Shown by `test_M8_open_firstLimitHoldsWhatIsOnItsWay` (**new**) |
| M-9 | **Partly** (said so) | `BridgeMinter.sol:269` refuses zero. With 75% of the keys, 1 wei still uses up a number, also one nobody was given yet; its later owner is hit after the thief is gone | Numbers of the future | `test_M9_zeroDeliveryRefused`; open part: `test_M9_open_futureNumbersCanBeUsedUp` (**new**) |
| M-10 | **Changed shape** | No migration. `BridgeProxy.sol:47-51`. RT-5 | Code that passes the check and can do nothing | `test_wrongCodeRefusedOnBnb`, **new** `test_proxyRefusesOtherCode` |
| M-11 | **Fixed** | `BridgeMinter.sol:663-668` | 40 pauses dated an hour ahead: owners are held up for that hour, less than any wait | `test_M11_nonceFromTheFuture`, **new** `test_M11_pauseFromTheFuture` |
| M-12 | **Partly** | `runner.go:244, 697`, `decide.go:29-33`. RT-7 | A node 29 seconds behind | `TestAlarmNeedsThreeReadings`, `TestStaleNodeDoesNothing` |
| M-13 | **Partly** | Votes limited, reads in batches (`hub.go:75-100`), fee on the way out. RT-6 | Free returns from BNB | `TestReadsAreBatched`, `test_H2_junkVotesDontStopRealOnes` |
| M-14 | **Gone** | No second contract to send a set to | A set that waits while `BridgeMinter` is upgraded: both sides agree afterwards | **New** `test_M14_setWaitsThroughAnUpgrade` |
| L-1 | **Fixed** | `BridgeMinter.sol:437-441` | | `test_L1_strangersCantCarryAPause` |
| L-2 | **Gone** | Upgrades keep the storage | Upgrade with today's limit half used, and while paused | **New** `test_L2_upgradeKeepsPauseAndDailyWindow` |
| L-3 | **Fixed** | `BridgeMinter.sol:345, 618`, `SvmBridgeVotes.sol:273` | | `test_L3_hugeAmountsRefused`, **new** `test_newTokenLimitsOneByOne` |
| L-4, L-5 | **Fixed** | `BridgeMinter.sol:663-667` | | `test_L4_L5_signedActionsExpire` |
| L-6 | **Fixed** | At most 50 tokens on both sides (`BridgeMinter.sol:618`, `SvmBridgeTokens.sol:217`) | BNB alone, without the hub | `test_L6_everyToken`, **new** `test_tokenLimitOnBNB` |
| L-7 | **Partly** | RT-9 | 13, 70 and 100 validators measured | `TestGasLimit` (margin) |
| L-8 | **Fixed** | `BridgeMinter.sol:420` | | `test_H4_emptiedMessengerListCanBeRefilled` |
| L-9 | **Fixed** | `SvmBridgeFees.sol:73-78` | Bridge key goes for the operator's share and the treasury | `test_L9_bridgeKeyCantRedirectFees`, **new** `test_L9_bridgeKeyAndTheSplit` |
| L-10 | **Still open** (said so) | `BridgeMinter.sol:274`. Only once a daily limit is voted | | Shown by `test_L10_fullLimitNeedsAFreeDay` |
| L-11 | **Fixed** | `SvmBridgeFees.sol:109-112`; $5 minimum | | `test_messengerFeeIsRequired` |
| L-12 | **Fixed** | `SvmBridgeHub.sol:401` | A signed set that was overtaken | `test_L12_unsignedSetCantActivateItself`, **new** `test_L12_overtakenSetStaysOut` |
| L-13 | **Fixed** | `SvmBridgeVotes.sol:200-204` | | `test_L13_replacedValueCanReturn` |
| L-14 | **Fixed** | `SvmBridgeSets.sol:195-199` | | `test_L14_graceFromTheFirstBlock` |
| L-15 | **Fixed** | `messenger.go:924-939, 1057`, `remote.go:206-212` | A provider that is really down: the old test didn't notice | `TestOneProviderCantStopAPause`, **new** `TestAudit2L15ProviderDown` |
| I-1 | Open (accepted) | Same compiler version. Not looked at again; without optimizer all tests give the same result | | |
| I-2 | Open, better | Hub 2,472 bytes free, `BridgeMinter` 3,384 | | |
| I-3 | Open | `SvmBridgeSets.sol:175`: 500 validators at most | | |
| I-4, I-5 | Open | As before. I-5 only with a daily limit | | `test_I01_windowBlocksAfterALargeReturn` shows I-5 |
| I-6 | Open | For whoever votes on a listing | | |
| I-7 | Partly | RT-10 | The dollar minimum | `test_malformedActionsRefused` |
| I-8 | Open | `BridgeMinter.sol:590-593`: hub, custody and the token are refused, other bridge contracts aren't | | |
| I-9 | Partly | Addresses and chain ID checked, delays not. RT-8 | A part that belongs to another hub | `test_I9_constructorChecks`, **new** `test_partOfAnotherHubIsRefused` |
| I-10 | Open | As before | | |
| I-11 | Open | `SvmBridgeHub.sol:462-466` | | |
| I-12 | Open | `snapshot.go:148-158`: two of three. See RT-2 | | |
| I-13 | Fixed or gone | A passed messenger vote gets more signatures (`runner.go:514`). No migration | | Not proven by a test here |
| I-14 | Partly | The comment is right now. `install-deps.sh` still compares only the commit, so changed library files go unnoticed | | |

## Mutation testing

**How:** `scripts/mutate.py` makes small changes to `src/`, one at a time, and runs the tests: other comparisons, `&&` for `||`, `+` for `-`, constants one off, a check, a modifier or a statement left out, a condition always true or false.
`emit` lines weren't touched. Every one of the 1,794 mutants was run; the order was shuffled with seed 1.

- Without optimizer and `via_ir`, for speed. Left out: `test_publishedCode` and `DeliveryGas` (they depend on the exact code), Halmos, and the exhaustive weight tests except for mutants in `Apportion.sol`. Fewer fuzz runs than usual (24 per test, 3 invariant runs of 40 steps).
- First pass: the tests keep the types of the unchanged code and deploy the changed code. What survived was run again with everything compiled against the changed code, which is slower and stricter.

| File | Mutants | Not valid Solidity | Noticed by the existing tests | Missing test, now written | Equivalent | Second protection | Can't be seen with the stand-ins |
|---|---|---|---|---|---|---|---|
| `BridgeMinter.sol` | 345 | 5 | 318 | 16 | 4 | 2 | 0 |
| `SvmBridgeHub.sol` | 345 | 1 | 316 | 15 | 5 | 8 | 0 |
| `SvmBridgeVotes.sol` | 280 | 14 | 240 | 24 | 2 | 0 | 0 |
| `SvmBridgeSets.sol` | 173 | 0 | 162 | 1 | 7 | 0 | 3 |
| `SvmBridgeTokens.sol` | 170 | 2 | 157 | 5 | 1 | 3 | 2 |
| `SvmBridgeCustody.sol` | 153 | 2 | 138 | 5 | 1 | 1 | 6 |
| `SvmBridgeFees.sol` | 119 | 0 | 102 | 12 | 5 | 0 | 0 |
| `SvmBridgeRpcs.sol` | 67 | 1 | 62 | 2 | 2 | 0 | 0 |
| `lib/Apportion.sol` | 48 | 0 | 45 | 0 | 1 | 2 | 0 |
| `lib/BridgeTypes.sol` | 24 | 1 | 23 | 0 | 0 | 0 | 0 |
| `BridgeProxy.sol` | 23 | 0 | 21 | 1 | 0 | 1 | 0 |
| `BridgeVault.sol` | 21 | 1 | 17 | 1 | 0 | 2 | 0 |
| `WrappedToken.sol` | 14 | 0 | 14 | 0 | 0 | 0 | 0 |
| `lib/RollingNet.sol` | 11 | 2 | 9 | 0 | 0 | 0 | 0 |
| `Upgradable.sol` | 1 | 0 | 1 | 0 | 0 | 0 | 0 |
| **All** | **1,794** | **29** | **1,625** | **82** | **28** | **19** | **11** |

**The survivors,** one by one in `raw/survivors.md`:

- **82 missing tests.** Some are only a limit that is off by one, others are serious (RT-12). `test/audit/Missing.t.sol` and `Retest.t.sol` now notice all 82.
- **28 equivalent:** the change makes no difference, for example a loop that looks at one empty entry more.
- **19 second protection:** another check catches it. Nine of them are locks against calling back in, where the numbers are already changed before the call goes out.
- **11 can't be seen with the stand-ins:** how the staking precompile pages its answer, and one unit of gas more or less.

**No missing test showed that a contract is wrong.** Compared with the first audit (1,134 mutants of the old code), the tests notice most of what matters, but the newest rules (what an unpause lifts, the snapshot, the group rules for upgrades) were covered least.

## Checked, no problem found

- **Thieves and time:** a set or code signed with stolen keys is always stopped by a pause within its wait, also with an emptied messenger list, also when BNB is paused already, and the same signatures are worthless afterwards.
- **Pauses dated ahead** can't be chained beyond one hour.
- **Payouts and fees:** a recipient or payee that burns gas, refuses, answers with a lot of data, calls back in or checks its gas costs little, is paid once, and loses nothing.
- **A waiting validator set and an upgrade of `BridgeMinter` at the same time** end with both sides agreeing.
- **Upgrades keep** the pause, the daily window and the messenger list.
- **"None" as a limit** is treated as a raise when going back to it, waits 48 hours, and is cancelled by a pause.
- **An overtaken validator set** can't be activated, signed or not.
- **Contract sizes** match the specification (hub 22,104 bytes, `BridgeMinter` 21,192).
- **All existing tests** pass with the real settings, `test_publishedCode` included, and so do all Go tests of the bridge oracle.

## What wasn't checked

- Nothing ran on a real node or a test network. The staking and price precompiles were stand-ins. Transaction order (RT-3), block times (RT-6) and real gas costs (RT-9) are therefore assumptions.
- The forged returns at the end of RT-2 weren't played through.
- The proof tests of the first audit (commit `6f3e5d4`) weren't run again: they don't compile against today's contracts. The variations above were written new. The five detailed reviews of the first audit weren't read, only its report and `FIXES.md`.
- M-2, M-4 and M-14 can't be tested by taking one line out, because the design changed.
- The exhaustive and symbolic tests, fuzzing beyond the project's own, and Slither were left to other reviewers.
- Only the contracts were mutated, not the oracle. For the oracle, 15 fixes were taken out by hand (`scripts/unfix_go.sh`).
- The Python and JS oracles, the operator commands beyond pause and upgrade, and the chain itself.
