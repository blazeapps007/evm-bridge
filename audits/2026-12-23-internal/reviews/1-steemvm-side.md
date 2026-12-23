# Review of the SteemVM side (hub, custody, sets, tokens, RPC list, libraries)

Code: contracts `b98609c`, Go oracle `9d29a29`. Paths are relative to `contracts/evm-bridge/` or `oracle/go/evmbridge/`.
Proofs: `contracts/evm-bridge/test/audit/HubAudit.t.sol`, on the unchanged contracts. All pass, and so does the existing suite.
In the tests, validator 4 has a weight of 1 out of 10000.

| ID | Severity | Who | Title |
|---|---|---|---|
| H-1 | High | One validator, any weight | Junk votes use up action numbers; BNB then refuses every pause, unpause, migration and setting |
| H-2 | High | 67% (one validator can prepare it) | Pausing again after an unpause vote passed makes unpausing impossible |
| H-3 | High | Anyone | A return to a gas-burning contract empties every validator's bridge key |
| M-1 | Medium | One validator, any weight | A pause vote left open from an earlier pause stops the next pause on BNB |
| M-2 | Medium | One validator, any weight | New votes, pauses too, can be kept from starting by taking the next number first |
| M-3 | Medium | One validator, any weight | The RPC list can be filled until oracles can't read it |
| M-4 | Medium | One validator, any weight | Joining and leaving as a relayer drains the reward pool |
| M-5 | Medium | Holder of 75% stolen keys | A pause blocks replacing stolen keys, which can end the pause themselves |
| M-6 | Medium | Anyone | A small delegation in the same block makes all oracles refuse a set update |
| M-7 | Medium | One validator, after a 75% vote | A raise that passed before a pause survives it |
| M-8 | Medium | Growth, or anyone adding small validators | A set update needs too much gas from about 70 validators |
| L-1 | Low | One relayer | Expired votes still work on BNB |
| L-2 | Low | Chance, or one validator | The last relayer that leaves is locked out |
| L-3 | Low | One stolen bridge key | It takes that relayer's fees |
| L-4 | Low | 75%, by mistake | A daily limit of 2^255 or more stops every payout |
| L-5 | Low | A relayer | A set update in the block of a jailing drops that validator (not tested) |
| L-6 | Low | One validator | Junk votes slow every oracle's loop (not tested) |
| I-1..4 | Info | | See the end |

## H-1. Junk votes use up action numbers

`src/SvmBridgeHub.sol:285-293, 653-658`; `src/BridgeMinter.sol:89, 619`.

Any member can create a vote with the next number; only an identical open vote is refused, so changing `value` is enough. BNB accepts a number only
up to `highestNonce + 256`, and `highestNonce` moves only when a vote is carried. 256 junk votes in a row put every later number out of reach.

Scenario: a validator with weight 1 (or a thief with its bridge key) sends 256 `SET_RELAY_REWARD` votes with different values: under 280,000 gas each,
about 0.07 STEEM in total at 1 gwei. That kind is never carried to BNB, so approving the junk doesn't help. From then on BNB answers `StaleNonce` to pause,
unpause, migrate, settings, tokens and relayer changes. Deliveries and set updates still work. The hub still pauses itself, but stolen keys go on minting on BNB, a
daily limit per day, with no way to stop them. The oracle ignores the refusal: `relay.go:799` reads `StaleNonce` on a pause as "another relayer was first".

Way out today: 75% sign a message with a low enough number outside the hub, with a tool that doesn't exist. The attacker can repeat it.

Proof: `test_H1_oneValidatorDisablesPauseAndMigrationOnBNB`, PASS (three days of forged deliveries after a 100% pause vote).

Fix: give BNB its own numbering, assigned when a vote PASSES and not when it is created. Or drop the shared limit and use a counter per group (BNB:
`nonce == groupNonce + 1`). Also limit open votes per validator, and make the relayer report a refused pause.

## H-2. Pausing again after an unpause vote passed makes unpausing impossible

`src/SvmBridgeHub.sol:329, 649-650, 661-665`.

`applyVote` refuses an unpause vote older than the latest pause (`Expired`). `_open` calls a passed vote open until it is applied or carried, with no time
limit. Such a vote can be neither: the hub refuses it and BNB has seen a higher number. `_checkNewAction` then refuses every new unpause vote (`AlreadyDone`).

Scenario: pause; an unpause vote passes and waits its 48 hours; validators pause again, which the spec offers as the way to restart the wait. Nobody can ever unpause.
All locked funds stay frozen until a chain upgrade. This is likely in a real theft: thieves with 7500 vote to unpause, and validators
pause again to stop them. One validator can prepare it by opening an unpause vote right after the first pause: `bridge unpause` (`cli.go:238`) joins the open vote,
which becomes stuck once it passes.

Way out today: 75% falsely report the dead vote as carried with `confirmActions`. No command does that.

Proofs: `test_H2_repauseMakesUnpauseImpossible` (still stuck after 365 days, and the way out), `test_H2_oneValidatorPreparesIt`, PASS.

The same `_open` rule blocks any passed vote that a newer one replaced, such as the same cap value or migration target, and causes L-2.

Fix: in `_open`, return false for an unpause with `createdAt < pausedAt`, for a passed vote whose number isn't above the last one applied or carried in its
group, and for any passed vote after a time limit.

## H-3. A return to a gas-burning contract empties every validator's bridge key

`src/SvmBridgeCustody.sol:245-248` (all gas forwarded); `hub.go:319-324`; `runner.go:859-899`.

The payout forwards all remaining gas to the recipient. The oracle estimates, adds half and 250,000, and sends. A recipient can behave well during the estimate and
burn everything in the real transaction, for example by the parity of the block number (the estimate runs on block n, the transaction on n+1 or later).
EVERY validator tries every unpaid return: after 30 s, 1, 2, 4 … minutes, then hourly, forever.

Scenario: anyone returns 1 STEEM to such a contract. Measured: 16.6 million gas per try, about 0.16 STEEM per validator in the first hour for one return (8 tries, 1.25
gwei). Seven returns of 1 STEEM empty a key holding the recommended 1 STEEM within that hour. Then no oracle can sign, confirm or vote to pause until its operator tops it up,
and it goes on: more returns cost the attacker little. It is temporary, but it also switches off pausing, so I rate it High.

Proof: `test_H3_recipientBurnsValidatorsGas`, PASS. It proves the contract side; the oracle's gas formula and retry times are taken from its code. I read
cosmos/evm v0.7.5's estimate: it caps at 2^24 gas and has no protection against this. Not run with a live oracle.

Fix: in `_send`, forward a fixed amount of gas (for example 100,000). In the oracle, a gas ceiling for `payOut`, few tries, and then leave it to the recipient, who can
call `payOut` itself.

## M-1. A pause vote left open from an earlier pause stops the next pause on BNB

`src/SvmBridgeHub.sol:648-650`; `src/BridgeMinter.sol:599-601, 619`; `runner.go:666-691`.

On BNB pause and unpause share a group and only higher numbers count. The hub allows one open pause vote. Scenario: pause (n), a weight-1 validator opens
another pause vote (n+1), unpause (n+2) is carried. For 7 days from its creation, every pause vote must join n+1. It passes and pauses the hub, but BNB refuses it, and the relayer
hides that. The hub now says "paused", so the automatic vote doesn't start another one. Operators must notice and vote again by hand while BNB goes on minting.

Proof: `test_M1_oldPauseVoteIsUselessOnBNB`, PASS.

Fix: applying an unpause must close older open pause votes (treat them as not open), and `signAction` must refuse them. The oracle should compare BNB's pause state with the hub's.
More generally, joining an open vote whose number is below one already carried in its group should be refused.

## M-2. New votes can be kept from starting

`src/SvmBridgeHub.sol:290-295`.

The signature contains the number, so a voter must guess the next one. If somebody else takes it first, the call reverts with `BadAction`. One validator that sends
one or more junk votes per block with a higher gas price keeps any new pause, unpause or setting from starting, for well under 0.001 STEEM per block. Joining an existing vote still works.

Proof: `test_M2_votesCanBeKeptFromStarting` (20 blocks in a row), PASS. It assumes the attacker's transaction comes first in each block; I didn't test the mempool.

Fix: create a vote without a signature (`propose(kind, target, value)` returns the number), limit open votes per validator, and keep a slot for a pause.

## M-3. The RPC list can be filled until oracles can't read it

`src/SvmBridgeHub.sol:359-362`; `src/SvmBridgeRpcs.sol:53-57, 60-72, 75-86`; `runner.go:170-179`.

Any member can describe any number of addresses and nothing removes them. `list()` returns all of them. With 1,300 long entries it needs 35 million gas, more than
the JSON-RPC limit of 25 million in `Instructions/app.toml.example`. Cost: about 0.25 STEEM. Any oracle that starts or restarts then has no providers: no confirmations and no
relaying. Running ones keep their old list. `canSet` also loops over everything, so at roughly 3,300 entries `REMOVE_RPC` no longer fits into one transaction.

Way out today: each operator sets `ORACLE_EVM_RPCS_56` or raises its node's gas limit.

Proof: `test_M3_oneValidatorBreaksTheRpcList`, PASS.

Fix: keep a separate array of active entries and read only that; read in pages; limit entries per validator. Same for `SvmBridgeTokens.describe` (nothing loops over it on chain today).

## M-4. Joining and leaving as a relayer drains the reward pool

`src/SvmBridgeHub.sol:409-413, 453-480, 687-691`; `runner.go` `signActions`.

Every carried action pays `relayReward`, including a relayer's own joining and leaving. Oracles approve both without an operator, there is no waiting time, and a relayer may
carry its own. One validator can loop: join, carry, leave, carry, two rewards each time, for BNB gas alone. Each round takes a few minutes at most. The test empties a pool of 20 STEEM in 5 rounds.

Proof: `test_M4_joinAndLeaveDrainsRewards`, PASS. The loss is limited to the pool (100 STEEM on the testnets), and it only pays while a reward is worth more than the gas.

Fix: no reward for adding or removing relayers, or none when the carrier is the target; plus a waiting time before joining again.

## M-5. A pause blocks replacing stolen keys

`src/SvmBridgeHub.sol:442`; `src/BridgeMinter.sol:277, 199-213`.

The spec accepts that 75% stolen keys take one daily limit before the pause. But a new key counts only after a set update, and both chains refuse set updates while paused. So the
stolen keys stay in force, and after 48 hours the thieves can unpause both chains with them, without any honest vote. A migration doesn't help either:
`adopt()` copies the same set, and the new contract starts unpaused. If validators pause again to stop them, H-2 follows.

Way out today: lower every daily limit to 0 while paused, unpause with 90%, update the set, then raise again. It isn't documented.

Proof: `test_M5_pauseKeepsStolenKeysAlive`, PASS.

Fix: allow `startSetUpdate` and `updateValidatorSet` while paused (weights still come only from stake), or document and script the steps above. Correct the "can't unpause for 48 hours" row in SPEC §9.

## M-6. A small delegation in the same block makes all oracles refuse a set update

`src/SvmBridgeSets.sol:95-100, 236`; `runner.go:383-405` (`exact && diff != 0`).

The hub computes weights in the middle of block H and stores H. Oracles recompute from the state at the END of block H and want exactly the same numbers. Any delegation, undelegation or key registration later
in that block that moves one weight by 1 (0.01% of stake, often less because of rounding) makes every oracle refuse, for as long as its node keeps that state (362,880 blocks by default).
The next try is possible only after a day. The time of the call can be predicted, so anyone can repeat this and keep the set from ever changing, which also blocks the replacement of keys. The
delegated tokens stay theirs. It can also happen by chance.

Proof: `test_M6_smallDelegationBlocksSetUpdate`, PASS (it compares the two results as `checkSet` does; the Go code itself was read, not run).

Fix: in the oracle, always allow the tolerance of 50, or compare with the state at H-1 as well.

## M-7. A raise that passed before a pause survives it

`src/SvmBridgeHub.sol:314-341`; `src/BridgeMinter.sol:311-333`.

SPEC §6: "A pause cancels every raise that is waiting." That holds only for raises already queued. A cap or limit vote that passed but wasn't applied stays valid without a time limit. After the
unpause, one validator of any weight applies it on the hub, and one relayer carries it on BNB. The oracle skips such votes (`relay.go`, `applyVotes`), so the intention is clear, but the contracts don't enforce
it. Votes passed with stolen keys therefore outlive the pause, and on the hub even the replacement of those keys. The 48-hour wait still applies.

Proof: `test_M7_raiseSurvivesPause`, PASS (applied 200 days later, both chains).

Fix: refuse a raise with `passedAt <= pausedAt` in `applyVote`; give passed votes a time limit; on BNB, remember the highest number at the last pause and refuse raises below it.

## M-8. A set update needs too much gas from about 70 validators

`src/SvmBridgeSets.sol:167-248`; `src/lib/Apportion.sol`; `hub.go:324`.

SteemVM allows 100 validators (`Instructions/genesis.json`) and 2^24 = 16,777,216 gas per transaction (`app/upgrades.go`). Gas of `startSetUpdate`, without the staking
precompile's own cost: 2.5 M for 20 validators, 7.2 M for 50, 11.8 M for 75, 16.7 M for 100. The oracle asks for 1.5 times the estimate plus 250,000, which passes the limit
between 50 and 75 validators (about 70). Near 100 the call itself reaches the limit. Then the set can't change any more, so new keys and members never count. `start()` has the same cost.
Anyone who can register enough small validators can force this.

Proof: `test_M8_setUpdateGas` (contracts `Validators20` … `Validators100`), PASS. The precompile is a stand-in and its cost was subtracted, so real numbers are higher. I didn't check today's number of validators.

Fix: cap the oracle's gas limit at 2^24, store signers, weights and operators packed or only their hash, avoid the n² loops, and test with 100 validators.

## Low

**L-1. Expired votes still work on BNB.** The signed message has no end date, and the signatures stay readable on the hub. A vote that failed with 7499 was completed 120 days later by one weight-1 validator
that is also a relayer; a set change can do the same with no new signature. This breaks "votes must pass within 7 days" on BNB. It needs nearly 75% to have signed and no newer vote in the group.
`test_L1_expiredVoteStillWorksOnBNB`, PASS. Fix: put a deadline into the signed action.

**L-2. The last relayer that leaves is locked out.** BNB lets only a listed relayer carry a removal, and the client of a leaving relayer no longer carries. The removal passes, stays open forever, and
`registerRelayer` answers `TooEarly`, `leaveRelayer` `NotRelayer`. If nobody else relays, transfers to BNB stop. `dropRelayer` also takes effect at once, without the hour the spec promises, so one validator
can do this to a sole relayer the moment it is jailed. Another relayer joining solves it. `test_L2_lastRelayerIsLockedOut`, PASS. Fix: let a leaving relayer carry its own removal and return to `Listed`.

**L-3. One stolen bridge key takes that relayer's fees.** `registerRelayer` accepts a new payee from the bridge key, and `claimFees` pays it at once. `test_L3_stolenBridgeKeyTakesFees`, PASS.
Fix: only the operator address may change the payee.

**L-4. A daily limit of 2^255 or more stops every payout.** `int256(dailyLimitOf(asset))` turns negative (`SvmBridgeCustody.sol:133`; the same in `BridgeMinter.sol:263`). "Unlimited" as `type(uint256).max` is an easy
mistake; a new vote repairs it. `test_L4_hugeDailyLimitStopsPayouts`, PASS. Fix: refuse caps and limits above `type(uint128).max` in votes, as `describe` does.

**L-5. A set update in the block of a jailing drops that validator.** In that block it is jailed but still in the bonded list, and `unbondingHeight` isn't set yet, so `stakesNow` (`SvmBridgeSets.sol:175, 187`) leaves it out
instead of giving it the grace period. Oracles compare with the end of the block and refuse, so a day is lost. From reading only, not tested.
Fix: count a jailed validator that still has status 3.

**L-6. Junk votes slow every oracle.** `readActions` (`runner.go:407`) makes one request per open vote on every pass, before signing and before the pause vote. Tens of thousands of junk votes, a few STEEM, would stretch a pass to minutes. Not measured.
Fix: the limit from H-1.

## Informational

- **I-1.** Weights may drift by 50 points per validator without an update, so with many validators the total error can be far above 50. "7500 always means 75% of all stake" (SPEC §3) is only approximate. Add a limit on the sum.
- **I-2.** The order for raises (SPEC §6: first the chain that pays out) is kept only by the oracle. One validator can call `applyVote` first; transfers would then wait on BNB.
- **I-3.** `confirmSetUpdate` activates a set when the NEW set alone confirms it. That is intended, but it means 75% of current stake can move the hub to a set BNB doesn't hold.
- **I-4.** `retire()` also blocks `payOut` and `claimFees`; phase 2 must pay open returns and fees that are owed.

## Checked, no problem found

- Access control of every write function in the five contracts; custody obeys only the hub, and only the gov address changes the controller or retires the hub.
- Accounting: `fees` always covers the reward pool, open fees and what relayers are owed; `locked` against real balances; fee-on-transfer tokens; STEEM sent directly only adds a surplus.
- Reentrancy: state changes come before every external call; hub and custody both have guards; the unguarded functions can't harm.
- Withdrawals: ids are unique and never reset; a fee is credited once; a delivered one can't take a higher fee.
- Returns: counted per contract and number; conflicting facts count apart; paid once; a refusing recipient blocks only itself (apart from H-3).
- Tallies across set changes: recounted correctly, no double counting with rotated keys; oracles vote again after a change, so nothing stays stuck.
- Sets: a replaced proposal can still activate, no wrong set can; a key belongs to one operator; the placeholder for clashing addresses works; signatures for key registration can't be reused.
- `Apportion`: the sum is always 10000, and nobody gets 0.
- `RollingNet`: 24 to 25 hours, never shorter.
- Token list: numbers match on both chains, a pair can't be listed twice, and closing leaves the way back open.
- Signature checks: high `s` refused, zero address refused, bound to chain and contract; the stored `index` isn't trusted by relayers.

## Not checked

- No live node, oracle or network. Statements about gas prices, mempool order and `eth_estimateGas` come from the code and the configuration templates.
- The real staking precompile (a stand-in was used) and its gas cost; the real SBD precompile token.
- `BridgeMinter`, `BridgeVault` and `WrappedToken` only where the hub touches them. The Go oracle only where it decides whether something is reachable.
- No fuzzing, symbolic execution or static analysis in this part. The deployment tool, scripts and phase 2 weren't reviewed.
