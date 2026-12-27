# How the bridge contracts work

This describes every contract of the bridge between SteemVM and BNB Chain: what each one does, who may call it, and what happens when something goes wrong. It covers release 2 (commit `a83b318`).
The first four chapters are for everyone. The rest goes into detail, for validators, app developers and auditors.

> **The contracts have been on mainnet since 27 December 2026 ([addresses](DEPLOYMENTS.md)), closed until the validators open them. No independent auditor has checked them.** There are two [internal audits](audits), both by AI, and two launch rehearsals: [26 December](Final_reharsal_report.md) and [27 December, with the shorter launch](Launch_rehearsal_report.md).

**For everyone**

1. [The idea in one minute](#1-the-idea-in-one-minute)
2. [The contracts](#2-the-contracts)
3. [Sending to BNB Chain](#3-sending-to-bnb-chain)
4. [Coming back to SteemVM](#4-coming-back-to-steemvm)

**In detail**

5. [Fees](#5-fees)
6. [Minimum, caps and daily limits](#6-minimum-caps-and-daily-limits)
7. [Tokens](#7-tokens)
8. [Validators, keys and weights](#8-validators-keys-and-weights)
9. [Changing the validator set](#9-changing-the-validator-set)
10. [Votes](#10-votes)
11. [Messengers](#11-messengers)
12. [Pausing, reopening and the alarm](#12-pausing-reopening-and-the-alarm)
13. [Upgrades](#13-upgrades)
14. [Signatures](#14-signatures)
15. [How oracles read BNB Chain](#15-how-oracles-read-bnb-chain)
16. [Deployment and start](#16-deployment-and-start)

**Reference**

17. [Who may call what](#17-who-may-call-what)
18. [For app developers](#18-for-app-developers)
19. [Errors](#19-errors)
20. [All fixed numbers](#20-all-fixed-numbers)
21. [What can go wrong](#21-what-can-go-wrong)
22. [Questions and answers](#22-questions-and-answers)

---

## 1. The idea in one minute

- **A token is locked on its home chain, and the same amount is created on the other one.** 100 STEEM locked on SteemVM means 100 wSTEEM on BNB Chain. When the wSTEEM comes back, it's burned and the STEEM is released. It works the other way round too: USDC locked on BNB Chain becomes bnb.USDC on SteemVM.
- **SteemVM's validators decide.** Their oracles watch both chains and sign what they see. A signature weighs as much as the validator's stake. All weights add up to 10,000, and almost everything needs **7,500** (75%).
- **Messengers carry signed messages to BNB Chain.** They are validators too. They can't change anything: BNB's contract checks the signatures itself.
- **Nobody has an admin key.** Settings and code change only by a vote of the validators.
- **There is no slashing yet.** Users trust that validators with 75% of the weight don't work together against them and don't lose their keys.

```mermaid
flowchart LR
  subgraph S["SteemVM (81630)"]
    U1([User]) -->|bridgeOut| H[SvmBridgeHub]
    H --> C[(SvmBridgeCustody<br/>locked tokens)]
    C --> X[bnb.USDC, wBNB]
    V([Validators' oracles]) -->|signatures and confirmations| H
  end
  subgraph B["BNB Chain (56)"]
    M[BridgeMinter] --> W[wSTEEM, wSBD, wSHERPA]
    M --> T[(BridgeVault<br/>locked USDC, WBNB)]
    U2([User]) -->|returnTokens| M
  end
  G([Messenger]) -->|reads signatures| H
  G -->|deliver| M
  V -.->|watch| M
```

## 2. The contracts

**On SteemVM**

| Contract | Job | Holds funds? |
|---|---|---|
| `SvmBridgeHub` | The entrance. Transfers, signatures, confirmations and messengers | No |
| `SvmBridgeCustody` | The safe. Holds locked tokens and fees, numbers the transfers, and enforces caps and daily limits by itself | **Yes** |
| `SvmBridgeSets` | Who the validators are, their bridge keys and their weights | No |
| `SvmBridgeVotes` | What was proposed, and which votes still count | No |
| `SvmBridgeTokens` | Which tokens are accepted, and the minimum per transfer | No |
| `SvmBridgeFees` | What a transfer costs, and who is owed what | No |
| `SvmBridgeRpcs` | The shared list of BNB data providers | No |

**On BNB Chain**

| Contract | Job | Holds funds? |
|---|---|---|
| `BridgeMinter` | Checks signatures, creates and burns wrapped tokens, and records every transfer | No |
| `BridgeVault` | The safe for tokens whose home is BNB Chain. It also creates the wrapped token contracts | Only once such a token is listed |

**On both**

| Contract | Job |
|---|---|
| `WrappedToken` | One per bridged token, such as wSTEEM. An ordinary ERC-20 with permit, from OpenZeppelin. Only the bridge can create or burn units. It can't be upgraded |
| `BridgeProxy` | The fixed address in front of each of the nine contracts above. It keeps the storage and the funds, and runs code that a vote can replace |

**Why so many on SteemVM:** a contract may have 24 KB of code at most, and the hub alone has 23. The split also helps safety: custody holds the money, has little code, and checks limits whatever the hub tells it.

**Who commands whom:** custody obeys only its controller, the hub. `SvmBridgeSets`, `SvmBridgeVotes`, `SvmBridgeTokens`, `SvmBridgeFees` and `SvmBridgeRpcs` let only the hub change what matters. The vault
obeys only `BridgeMinter`.

## 3. Sending to BNB Chain

```mermaid
sequenceDiagram
  actor User
  participant Hub as Hub (SteemVM)
  participant Custody as Custody (SteemVM)
  participant Oracles as Validators' oracles
  participant Messenger
  participant Minter as BridgeMinter (BNB)
  User->>Hub: bridgeOut(asset, to, amount, messengerFee)
  Hub->>Custody: lock
  Custody-->>Hub: transfer number
  Oracles->>Hub: signWithdrawals
  Note over Hub: ready at 7,500
  Messenger->>Hub: reads the signatures
  Messenger->>Minter: deliver
  Minter->>User: wrapped tokens
  Oracles->>Hub: confirmDeliveries (once BNB is final)
  Note over Hub: fees are booked
```

1. **The user calls `bridgeOut` on the hub.** The hub checks that the token is listed and open, that the amount is large enough, that the recipient is possible, and that the messenger fee is high enough.
2. **Custody locks the tokens** and gives the transfer a number. The numbers never start again, whatever happens to the hub.
3. **Every oracle reads the transfer from its own node** and signs number, token, recipient and amount. The signatures are stored on the hub, where everyone can see them.
4. **At 7,500 the transfer is ready.** The messenger whose turn it is calls `deliver` on `BridgeMinter`.
5. **`BridgeMinter` checks everything again:** the number is new, the bridge isn't paused, the validators are the right ones, and their signatures weigh 7,500. Then it creates the wrapped tokens for the recipient.
6. **The oracles confirm the delivery on SteemVM** once BNB Chain has finalized it. Only then are the fees booked.

**Good to know**

- **There is no refund and no cancel.** A signature never expires. If a transfer were refunded, its signatures could still be used, and it would be paid twice. A transfer that can't be delivered now waits, and arrives later.
- **Anyone can raise the messenger fee** of a waiting transfer with `raiseMessengerFee`, for example after a sudden jump in gas prices.
- **It usually takes seconds.** In the rehearsal most transfers arrived within 6 to 16 seconds.

## 4. Coming back to SteemVM

```mermaid
sequenceDiagram
  actor User
  participant Minter as BridgeMinter (BNB)
  participant Oracles as Validators' oracles
  participant Hub as Hub (SteemVM)
  participant Custody as Custody (SteemVM)
  User->>Minter: returnTokens(asset, amount, recipient)
  Note over Minter: burns the tokens and records the return
  Oracles->>Minter: read the record (two providers, final block)
  Oracles->>Hub: confirmReturns
  Note over Hub: final at 7,500
  Oracles->>Hub: payOut
  Hub->>Custody: release
  Custody->>User: the original tokens
```

1. **The user calls `returnTokens` on `BridgeMinter`.** The user's wrapped tokens are burned, and the contract stores a numbered record.
2. **Every oracle reads that record** from two different data providers, once its block is final, and confirms it on SteemVM.
3. **At 7,500 the return is final.** The oracle whose confirmation completed it sends `payOut` next. If it doesn't, the others follow one after another.
4. **Custody sends the original tokens to the recipient.** There is nothing to claim.

**Good to know**

- **It's free.** The user pays only BNB's own gas, and no messenger is needed.
- **USDC and WBNB come over the same way,** with `depositTokens`. The user first approves the vault, which locks them. On SteemVM, custody then creates bnb.USDC or wBNB. Plain BNB has to be exchanged for WBNB first, one for one, in the WBNB contract.
- **Confirming and paying are separate steps,** so one recipient that can't be paid never holds up the others.
- **The recipient can call `payOut` too,** as a backup.
- **A contract that refuses STEEM** or needs more than 100,000 gas doesn't lose it. The amount stays in custody, and only that contract can fetch it with `claim`.
- **Don't send to SteemVM's module accounts.** The chain refuses every payment to them, so such a return is stuck.

**Tokens from BNB Chain** go the other way round: `depositTokens` locks them in the vault, `payOut` creates the wrapped token on SteemVM, and `bridgeOut` burns it there. None is listed at launch.

## 5. Fees

| Fee | How much | Paid in | Who gets it |
|---|---|---|---|
| **Bridge fee** | 0.10% of the amount | The token itself, taken off the amount | 25% treasury, 25% validators by weight, 50% the messenger that delivers |
| **Messenger fee** | The gas of a delivery on BNB, plus 10% | STEEM, on top, in the same transaction | The messenger that delivers |

**Example:** someone sends 1,000 STEEM. 999 wSTEEM arrive. Of the 1 STEEM bridge fee, the treasury gets 0.25, the validators share 0.25, and the messenger gets 0.5. The messenger also gets the messenger fee, which was 0.222 STEEM
in the rehearsal.

**How the messenger fee follows the gas price**

- Each oracle works out what a delivery costs in STEEM and calls `reportFee`.
- The fee is the **middle report by weight**. So nobody with less than half of the reporting weight can move it far.
- It changes only while validators with 6,700 weight have reported during the last day. Otherwise it stays as it is.
- It can at most **double per hour**.
- A transfer that offers less is refused (`FeeTooLow`). One that offers more pays more, all of it to the messenger.

**Paying out**

- `claimFees(account, asset)` pays what an account is owed. The money always goes to that account's own payee, so it doesn't matter which validator sends the transaction. The oracles do it by themselves.
- Validators' shares are split by the weights at the moment somebody collects. They go to the operator address, not to the delegators.
- `setPayee` names another address for one's own fees. A validator does that with its operator key, so a stolen bridge key can't redirect them.
- Only the treasury itself can hand over to a new treasury address.

**What can change:** the bridge fee, by vote, with a 48-hour wait, and never above 1%. The split between treasury, validators and messenger is fixed in the code.

**Who pays for the rest:** oracles pay the gas of their reports on SteemVM, well under 0.001 STEEM each. Messengers pay for validator sets, settings and upgrades on BNB themselves.

## 6. Minimum, caps and daily limits

**Minimum**

- **To BNB Chain, a transfer must be worth $5.** The token list reads the price from SteemVM's own price feed, which the validators vote on. `minimumOf(asset)` returns what that means right now.
- **Each token also has a small fixed minimum:** 1 STEEM, 0.1 SBD, 100 SHERPA, 5 USDC, 0.012 WBNB. It applies on the way back. It also applies on its own if there is no price from the last day, so a stopped price feed never blocks the bridge.
- **SHERPA has no market price yet.** It counts as 0.004 STEEM. Validators can switch it to a real price by vote.
- **USDC and WBNB have no price on SteemVM,** so only their fixed minimum counts, in both directions.

**Cap and daily limit**

- **There is no maximum at launch.** Both are set to "none".
- **The contracts can enforce two limits per token on each chain,** if validators vote for them:
  - **Cap:** the most that can be away from its home chain.
  - **Daily limit:** the most that can leave a chain's safe, or be created, within 24 hours. What comes in during that time is subtracted, so sending something back and forth doesn't use it up. It's also the most for one transfer.
- **Lowering works at once. Raising waits 48 hours,** and a pause ends every raise that waits.
- **A transfer over a limit isn't lost.** It waits until there is room.
- **The window is 24 to 25 hours long,** because it's counted in full hours.

## 7. Tokens

**A token is its home chain and its address there.** Each listed token gets a number that is the same on both chains, and transfers carry only that number. So a fake token with the same name can't get in.

| Number | Token | Home | On the other chain |
|---|---|---|---|
| 0 | STEEM (the gas coin) | SteemVM | wSTEEM, "SteemVM STEEM" |
| 1 | SBD | SteemVM | wSBD, "SteemVM Steem Backed Dollars" |
| 2 | SHERPA | SteemVM | wSHERPA, "SteemVM Sherpa" |
| 3 | USDC, `0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d` | BNB Chain | bnb.USDC, "USD Coin (BNB Chain)" |
| 4 | WBNB, `0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c` | BNB Chain | wBNB, "Wrapped BNB (BNB Chain)" |

**The name says where a token comes from.** Other chains have a USDC too, so one from BNB Chain is always bnb.USDC on SteemVM. Only a chain's own coin gets a plain w: BNB is wBNB. The contract knows that coin by its address, so no other token can take the name. These names can't be changed later.

**Who else controls them:** USDC on BNB Chain is Binance's own version, not Circle's. Binance can create more of it and replace its code. Nobody can change WBNB.

**Adding one**

1. A validator describes it with `describe`: chain, address, name, symbol, decimals, limits. It gets a number, but nothing accepts it yet.
2. Validators vote for the **hash** of that description, so nobody can change anything afterwards.
3. At 7,500 a messenger carries it to BNB with `addToken`. For a token from SteemVM, the vault creates the wrapped token.
4. The oracles confirm it, and the hub lists it on SteemVM. Now both directions are open.

SteemVM works out the wrapped token's address by itself, because it follows from the number, the name and the vault (CREATE2). The oracles compare it with what BNB really has.

**Closing one** stops new transfers away from its home, at once. The way home always stays open. A token never leaves the list, and its number is never used again.

**The contracts refuse:**

- more than 50 tokens, or one that is listed already
- the bridge's own wrapped tokens
- more than 18 decimals
- during a transfer, a token that delivers less than was sent (a fee on transfers)

## 8. Validators, keys and weights

**Two keys per validator**

- The **operator key** is the validator's own account. It approves the bridge key once.
- The **bridge key** is made by the oracle. It signs and reports for the bridge. So a thief who gets it can't touch the validator's stake, and the bridge never gets in the way of price votes.

`registerBridgeKey` needs both: the operator's signature, and the bridge key as the sender. That proves that the validator holds it. A replaced key works the same way.

**Weights**

- They come from **live stake**, which the contract reads from the chain itself (`0x…0800`). Nobody can pass in numbers.
- They add up to exactly 10,000. What rounding leaves goes to the largest remainders.
- **Every bonded validator counts, whether it joined the bridge or not.** So 7,500 always means 75% of all stake. A validator without a bridge key at the time of the update is listed under its operator address. Its operator key signs, or nobody if it didn't join.
- **While a validator is listed under its operator address, its bridge key may send reports for it.** They count once, whichever of the two sends them.
- At most the 50 largest validators are in the set.
- A jailed validator keeps its weight for 14,400 blocks (about 24 hours), so a short outage doesn't change the set.

**How weight is counted**

- Each validator counts once per message.
- After the set changes, open messages are counted again with the new weights.
- On BNB, signatures must be in ascending order of their signers, so nobody can appear twice.

## 9. Changing the validator set

BNB Chain can't see SteemVM's stake. So `BridgeMinter` stores a fingerprint (hash) of the current set, and the current set must sign the next one.

**When:** a validator joined or left, or a weight moved by more than 50 points (0.5%). At most once a day.

1. A messenger calls `startSetUpdate`. The hub computes the new set from live stake.
2. The oracles compute it too and sign if they agree.
3. A messenger carries it to BNB with `updateValidatorSet`. **There it waits.**
4. After the wait, a messenger calls `applySet`.
5. The oracles confirm it on SteemVM. Now both chains use the new set.

**How long it waits depends on who signed it:**

| Signed by | Wait on BNB | Does a pause delete it? |
|---|---|---|
| 90% | 6 hours | No |
| 75% | 6 hours | Yes |
| Two thirds (66.67%) | 28 days | Yes |

- **Why it waits at all:** someone with stolen keys could otherwise install a set of their own at once and lock the validators out for good. During the wait, every oracle sees a set that SteemVM never made, and votes to pause.
- **Why 90% survives a pause:** a thief with 67% of the keys could otherwise delete the owners' new set again and again. The owners still have their keys too, so together they reach 90%.
- **Why two thirds are enough after 28 days:** validators with more than 25% could disappear for good. Then nothing would reach 75%, and the bridge would be locked forever. For 28 days everyone can see it coming.

**More rules**

- Sets are numbered without gaps. A number contains the time it was made, and BNB refuses a set older than 14 days.
- Only a set with more weight behind it replaces one that waits. With 90%, a newer one does too.
- If nobody signs a new set within an hour, another validator may start the next one. Whoever started the unsigned one can't do that early for two days.
- **Either the old or the new set can confirm the change on SteemVM,** so a handover can't get stuck when many validators have left. But the old set must have signed it.
- **Set changes work while the bridge is paused.** That's how stolen keys get replaced.

## 10. Votes

**Proposing and signing are two steps.** `propose` on `SvmBridgeVotes` gives a change its number. Then every validator, the proposer too, signs that number on the hub with `signAction`. One signature counts on both chains: on SteemVM it's
the vote, on BNB the proof.

| Kind | Change | Weight | Takes effect on SteemVM | Takes effect on BNB |
|---|---|---|---|---|
| 1 | Pause | 6,700 | At once | When carried |
| 2 | Reopen | 7,500 or 9,000 | 48 h after the pause; with 9,000 at once | The same |
| 3 | Cap | 7,500 | Lower: at once. Higher: 48 h | The same |
| 4 | Daily limit | 7,500 | Lower: at once. Higher: 48 h | The same |
| 5 | Fixed minimum | 7,500 | At once | When carried |
| 6, 7 | Add or remove a messenger | 7,500 | When confirmed on BNB | When carried |
| 8 | New code on BNB | 7,500 | — | 48 h |
| 9 | Add a token | 7,500 | When confirmed on BNB | When carried |
| 10 | Close or reopen a token | 7,500 | At once | When carried |
| 20 | BNB a messenger must hold | 7,500 | 48 h | — |
| 22 | Add a BNB data provider | 7,500 | 48 h | — |
| 23 | Remove one | 7,500 | At once | — |
| 24 | Bridge fee | 7,500 | 48 h | — |
| 25 | Minimum in dollars (at most $1,000, 0 = off) | 7,500 | At once | — |
| 26, 27 | A token's price source and rate | 7,500 | At once | — |
| 28 | New code on SteemVM | 7,500 | 48 h | — |

**Time limits**

| | Pause | Everything else |
|---|---|---|
| To collect enough weight | 1 day | 7 days |
| To be carried to BNB, from the proposal | 2 days | 14 days |
| To take effect on SteemVM, from the proposal | At once | 21 days (14 for kinds 6 to 9) |

**Rules that protect votes**

- **An old vote can't undo a newer one.** Per subject, only the newest counts.
- **A pause ends** every waiting vote about new code, higher limits, the bridge fee, a new data provider and the messengers' balance. Whoever passed it may have used stolen keys. The others go on.
- **There is one open vote per change,** so votes don't split.
- **Each validator can propose ten changes at once,** then one every 2.4 hours. Pausing and reopening always work.
- **A higher limit goes first to the chain that pays out,** so nothing is locked for a transfer the other side would refuse.
- **Oracles never vote on settings by themselves.** They only approve messengers, sign transfers and validator sets, and vote to pause after an alarm. Everything else needs the operator's command.

## 11. Messengers

A messenger is a validator that switched this on. It uses its own operator address, with a little BNB for gas.

**Joining**

1. The oracle calls `registerMessenger` on SteemVM.
2. The other oracles check that the validator is bonded and holds enough BNB (0.005), and approve it by themselves.
3. At 7,500 a listed messenger carries the approval to BNB. The new one may also carry its own, so an empty list can always be filled.
4. The oracles confirm it on SteemVM, and it gets its turns.

**Turns** (this is decided by the oracles, not by the contracts): for each transfer, the messengers get an order that follows from its number. Each turn lasts 20 seconds. So usually only one sends, and nobody wastes gas. Before it sends, a messenger checks
that nobody else has delivered yet and simulates the transaction. Even if two send at once, the contract accepts only the first.

**What a messenger can't do:** change an amount or a recipient, deliver twice, or deliver without the validators' signatures. It could only refuse to carry something, and then the next one does it.

**Leaving:** `leaveMessenger`. If a validator is jailed or no longer bonded, any other validator can start its removal with `dropMessenger`.

**On BNB, the public can only return and deposit tokens.** Everything else must come from a listed messenger. There are two exceptions: a messenger may carry its own approval or removal, and any key of the current validator set may carry a pause.

**If every messenger stops,** transfers to BNB wait. Returns go on, because they don't need one.

## 12. Pausing, reopening and the alarm

**Pausing takes 6,700 weight (67%) and works at once.** Messengers carry it to BNB without waiting for their turn.

| While paused | |
|---|---|
| **Stopped** | New transfers in both directions, deliveries, payouts, fee payments, higher limits and new tokens |
| **Goes on** | Signatures, confirmations, validator sets, votes, and upgrades proposed after the pause |
| **Deleted** | Waiting upgrades and higher limits, and a waiting validator set, unless 90% signed that |

Your wrapped tokens stay yours and can still be sent and traded on BNB: a pause stops the bridge, not the tokens.

**Reopening** takes 7,500 weight and 48 hours after the pause, or 9,000 at once. A thief with stolen keys can't quickly undo a pause that way, and 67% can pause again. The vote names the pause it ends, so it
can't end a later one by mistake.

**The alarm.** Every oracle compares both chains all the time. It raises an alarm if it sees one of these three times in a row:

- a delivery on BNB that nobody asked for on SteemVM
- more of a token created than is locked
- another contract in the place of a token
- a validator set that SteemVM never made, in use or waiting
- new code waiting on BNB that nobody voted for
- a reopening nobody voted for

Then it stops signing and votes to pause by itself. In drills, 28 to 42 seconds passed between the first false transfer and the pause. The alarm stays on until the operator clears it.

**A validator whose bridge key has no STEEM left** can still vote to pause: anyone may hand in its signature, and its operator address may propose.

## 13. Upgrades

Each contract is a fixed address (`BridgeProxy`) that keeps the storage and the funds, and runs code kept elsewhere. A vote can change which code that is. Addresses, balances, open transfers and settings stay.

1. Anyone deploys the new code. Nothing uses it yet.
2. A validator proposes its address. The others approve.
3. At 7,500 it waits **48 hours**.
4. After that, a validator or messenger puts it into effect. The new code may first bring the storage up to date (`onUpgrade`).

**What protects it**

| Risk | Protection |
|---|---|
| One person changes the code | Nobody can. There is no admin key, and the deployer keeps no rights |
| Validators vote for harmful code by mistake | Each oracle release contains the hashes of the code it was made with. `bridge upgrade` and `bridge approve` refuse anything else, unless the operator overrides that |
| Stolen keys pass a vote | Every oracle warns once an hour during the wait, and 67% can stop it with a pause |
| The code belongs to another contract | Code carries its name (`bridgePart`). A proxy refuses a different one |
| An old release with a known mistake comes back | Code carries its number (`bridgeRelease`), and only the next one is accepted |
| New code for `BridgeMinter` no longer knows the validators | It must first check a test signature and refuse a wrong one. If that fails, the old code stays |
| New code mixes up the storage | Storage may only grow at the end. `check-storage.sh` compares it before each release |

**The last way out:** on SteemVM, the governance module's address can also change the code or custody's controller. That address has no private key, so only an upgrade of the whole chain can use it. BNB Chain has no such way out.

**Cancelling:** validators vote for the code that is already in use.

**wSTEEM and the other wrapped tokens can't be upgraded.** What holders have is a plain ERC-20 whose rules never change. Only the contract that creates units can.

## 14. Signatures

All signatures follow EIP-712.

| Message | Fields | Signed for |
|---|---|---|
| `Deliver` | `uint256 id, uint32 asset, address to, uint256 amount` | `BridgeMinter` on BNB |
| `UpdateValidatorSet` | `uint64 nonce, address[] signers, uint16[] weights` | `BridgeMinter` on BNB |
| `Action` | `uint256 nonce, uint8 kind, address target, uint256 value` | `BridgeMinter` on BNB, and the vote on SteemVM |
| `RegisterBridgeKey` | `address operator, address bridgeKey, uint256 nonce` | `SvmBridgeHub` on SteemVM |

- **The domain** names the chain and the contract: `SteemVM Bridge`, version `1`, BNB's chain ID and `BridgeMinter`'s address. For registering a key it's `SteemVM Bridge Hub`, SteemVM's chain ID and the hub's address. So a signature is useless on any other chain or
  contract.
- **Nothing works twice.** Transfer numbers and vote numbers are used once, and validator sets follow each other in order.
- **Time is part of it.** For votes and sets, the nonce is `time << 32 | number`. BNB compares the time with its own clock and refuses what is too old or more than an hour in the future.
- **Each message has one valid form of a signature.** The second one that mathematics allows (a high `s`) is refused.

[`vectors.json`](https://github.com/blazeapps007/SteemVirtualMachine-EVM/blob/release/v0.0.9a/oracle/evmbridge/vectors.json) has examples with their hashes. The contracts and the oracle are both tested against them.

## 15. How oracles read BNB Chain

- **SteemVM is read only from the validator's own node,** never from a public one.
- **BNB is read from public data providers,** and a record counts only if **two different ones** say the same about a **final** block. If they don't agree, others are asked. Without agreement the oracle waits, and warns after a minute.
- **The list is on SteemVM** in `SvmBridgeRpcs`, so all oracles use the same one, and a vote changes it for everybody. Each oracle starts with different providers, so one that lies can't mislead them all.
- **At least three providers must stay on the list.** The contract refuses to remove more. It accepts only `https` addresses.
- **`snapshot` returns everything at once,** from one block: the validator set, the pause, all amounts, new returns and new deliveries. So an oracle needs only a few plain requests.

## 16. Deployment and start

1. **SteemVM's contracts are deployed.** Each proxy is set up in the transaction that creates it, so nobody can get in between. The hub comes last and checks that the other six belong to it.
2. **The first validator set is made** by calling `start`. The hub reads everyone's live stake itself, so it doesn't matter who calls it. Nobody has a bridge key yet, so every validator is listed under its operator address.
3. **BNB's contracts are deployed** with exactly that set and the same tokens. wSTEEM, wSBD and wSHERPA are created with them; bnb.USDC and wBNB were created on SteemVM in step 1.
4. **The oracle release is published** with the hub's address and the transactions that created the contracts. Validators update their oracle, and need to do nothing else.
5. **Every oracle checks everything.** It compares the transactions that created the contracts with the released code, on both chains, and checks who may change them. `bridge verify-deployment` shows the same check to a person.
6. **The bridge starts paused.** An oracle votes to open it only if every check passed. With 90% of the weight it opens at once, with 75% from 48 hours after the deployment. Oracles vote by themselves only for this first opening, never after a pause.
7. **The bridge keys take over** with the second validator set, about 30 hours after the start. Until then the operator keys sign.

On the chain IDs 81630 and 56, the contracts refuse waits that are shorter than those in [chapter 20](#20-all-fixed-numbers). On test networks they may be shorter.

---

## 17. Who may call what

What isn't here doesn't exist. There is no function to take funds out, and none that calls an arbitrary contract.

### SteemVM

| Contract | Function | Who |
|---|---|---|
| `SvmBridgeHub` | `bridgeOut`, `raiseMessengerFee` | Anyone |
| | `payOut` | A validator, or the recipient |
| | `signWithdrawals`, `signSet`, `signAction` | Anyone who has a validator's signature. Only the signer counts |
| | `confirmReturns`, `confirmDeliveries`, `confirmActions`, `confirmSetUpdate` | A validator |
| | `applyVote` | A validator or messenger, after the vote and its wait |
| | `describeRpc`, `registerMessenger`, `leaveMessenger`, `dropMessenger` | A validator |
| | `startSetUpdate` | A messenger. Other validators after twice the interval, or after an hour if the last set wasn't signed |
| | `claimFees` | A validator, the account or its payee. The money always goes to the payee |
| | `start` | Anyone, once. The hub reads the stake itself |
| | `retire` | Governance, only through a chain upgrade |
| `SvmBridgeCustody` | `claim` | Anyone, for STEEM they couldn't receive |
| | `lock`, `release`, `addFees`, `payFee`, `addAsset`, `setCap`, `setDailyLimit`, `cancelRaises` | The hub |
| | `setController` | Governance, only through a chain upgrade |
| `SvmBridgeVotes` | `propose` | A validator, with its bridge key or operator address |
| `SvmBridgeSets` | `registerBridgeKey` | A bridge key, with the operator's signature |
| `SvmBridgeTokens` | `describe` | A validator |
| `SvmBridgeFees` | `reportFee` | A validator |
| | `setPayee` | Anyone, for their own fees |
| | `setTreasury` | The treasury |
| All others in these contracts | | The hub |

### BNB Chain

| Contract | Function | Who | Weight of the signatures |
|---|---|---|---|
| `BridgeMinter` | `returnTokens`, `depositTokens` | Anyone, with their own tokens | — |
| | `deliver`, `addToken`, `queueSetting`, `queueUpgrade` | A messenger | 7,500 |
| | `updateValidatorSet` | A messenger | 6,667, 7,500 or 9,000 |
| | `addMessenger`, `removeMessenger` | A messenger, or the one it's about | 7,500 |
| | `pause` | A messenger, or any key in the current set | 6,700 |
| | `unpause` | A messenger | 7,500 after 48 hours, or 9,000 |
| | `applySetting`, `applySet`, `applyUpgrade` | A messenger, after the wait | Checked before |
| `BridgeVault` | `lock`, `release`, `createWrapped` | `BridgeMinter` | — |
| `WrappedToken` | `transfer`, `approve`, `transferFrom`, `permit` | Its holders | — |
| | `mint`, `burn`, `setMinter` | `BridgeMinter` (on SteemVM: custody) | — |

### Every proxy

| Function | Who |
|---|---|
| `upgradeCode` | The hub on SteemVM, `BridgeMinter` on BNB, after a vote. On SteemVM also governance, through a chain upgrade |
| `currentCode`, `proxyRights`, `mayUpgrade`, `acceptsCode` | Anyone, to read |

`init` ran once when each contract was created and can't run again.

## 18. For app developers

Take the hub's and `BridgeMinter`'s addresses from [DEPLOYMENTS.md](DEPLOYMENTS.md). The hub knows the others: `custody()`, `tokens()`, `feeBook()`, `sets()`, `votes()`, `rpcs()`, and `minter()` for BNB.

**To BNB Chain**

1. Ask `tokens.listed()` for all tokens, with the least amount that can leave now. Or ask `tokens.minimumOf(asset)` for one.
2. Ask `feeBook.quote(amount)`. It returns what arrives, the bridge fee, and the least messenger fee.
3. **Add a little to the minimum and to the messenger fee,** because both can move before the transaction lands.
4. For SBD and SHERPA, let the user approve **custody**, not the hub, for exactly the amount. STEEM and wrapped tokens need no approval.
5. Call `hub.bridgeOut(asset, to, amount, messengerFee)`:

   | Token | `msg.value` |
   |---|---|
   | STEEM | `amount + messengerFee` |
   | Any other | `messengerFee` |

6. Take the transfer's number from the event `WithdrawalRequested`, then watch `hub.withdrawal(id)` or `minter.delivered(id)`.

```sh
# What 200 STEEM would cost, with Foundry's cast
cast call $HUB 'feeBook()(address)'
cast call $FEE_BOOK 'quote(uint256)(uint256,uint256,uint256)' 200000000000000000000
cast call $TOKENS 'minimumOf(uint32)(uint256)' 0
```

**Back to SteemVM**

1. Call `minter.returnTokens(asset, amount, recipient)`. It needs no approval, because the contract burns the caller's own tokens. A token from BNB goes with `depositTokens`, and the user first approves the **vault**.
2. Take the number from the event `Returned`, then watch `hub.returnState(minter, number)`. `paid` is true once the tokens were sent.

**What an app should also do**

- Check `paused()` on both sides first.
- Refuse recipients that are module accounts on SteemVM. The contract doesn't know them.
- Warn if the recipient is a contract or an exchange address. The bridge can't bring back what somebody else can't access.
- Always show the official token address. Anyone can create a token called wSTEEM.

**Useful events**

| Contract | Events |
|---|---|
| Hub | `WithdrawalRequested`, `WithdrawalReady`, `WithdrawalDelivered`, `ReturnFinalized`, `PaidOut`, `Paused`, `Unpaused`, `ActionPassed`, `ActionApplied`, `MessengerChanged`, `FeesClaimed` |
| Custody | `Locked`, `Released`, `Unclaimed`, `Claimed`, `CapSet`, `DailyLimitSet` |
| Votes | `ActionCreated` |
| Sets | `SetProposed`, `SetActivated`, `BridgeKeyRegistered` |
| Fees | `MessengerFeeSet`, `BridgeFeeSet`, `Credited` |
| Tokens | `TokenDescribed`, `TokenListed`, `TokenOpen`, `MinUsdSet` |
| `BridgeMinter` | `Delivered`, `Returned`, `ValidatorSetQueued`, `ValidatorSetUpdated`, `UpgradeQueued`, `UpgradeApplied`, `TokenAdded`, `Paused`, `Unpaused` |

**Check that everything is backed.** For a token from SteemVM, `custody.locked(asset)` must never be less than the wrapped token's `totalSupply()` on BNB. While a transfer is on its way it's more, because the tokens are locked first
and created afterwards, and on the way back burned first and released afterwards.

## 19. Errors

| Error | Meaning |
|---|---|
| `IsPaused` | The bridge is paused |
| `TooSmall(least)` | The transfer is below the minimum. `least` is what's needed |
| `FeeTooLow(needed)` | The messenger fee is too low |
| `BadAmount` | Zero, more than the daily limit, below the fixed minimum on BNB, or `msg.value` doesn't match |
| `BadRecipient` | Not possible: the zero address, or one of the bridge's own contracts or tokens |
| `BadToken`, `BadAsset` | The token isn't listed, or this function isn't for it |
| `Closed` | Validators closed the token. The way home still works |
| `NoPrice` | The price couldn't be read just now. Try again |
| `CapExceeded`, `DailyLimitExceeded` | Over a limit that validators set |
| `AlreadyDelivered`, `AlreadyDone` | It happened already |
| `NotValidator`, `NotMessenger`, `OnlyMessenger`, `OnlyHub`, `OnlyController`, `OnlyGov`, `OnlyMinter`, `OnlyTreasury`, `NotUpgrader` | The caller may not do this |
| `NotEnoughWeight(have, need)` | Not enough signatures |
| `WrongSet` | BNB has another validator set by now. The messenger tries again with the right one |
| `BadSignature`, `BadSignatureOrder` | A signature is wrong, or they aren't in order |
| `TooEarly`, `NotReady` | A wait isn't over |
| `NotPassed` | The vote or validator set doesn't have enough weight |
| `Expired`, `StaleNonce` | Too old, or something newer took its place |
| `NoChange` | Nothing would change |
| `TooMany` | This validator proposed more than ten changes |
| `BadCode`, `BadTarget` | The new code doesn't belong here or isn't the next release |
| `BadWait` | A waiting time is too short for a main chain, or over 60 days |

## 20. All fixed numbers

**In the code. Only an upgrade changes them**

| What | Value |
|---|---|
| Total weight | 10,000 |
| Normal decisions | 7,500 |
| Pause | 6,700 |
| Reopen at once, or a set that survives a pause | 9,000 |
| Slow validator set | 6,667, then 28 days |
| Shortest wait for higher limits, new code and reopening | 48 hours |
| Shortest wait for a validator set on BNB | 6 hours |
| Shortest time between two sets | 12 hours |
| Weight change that calls for a new set | More than 50 points |
| Members of a set | 50 at most |
| Tokens | 50 at most |
| Bridge fee | 1% at most |
| Its split | 25% treasury, 25% validators, 50% messenger |
| Messenger fee | At most double per hour; reports count for 1 day; 6,700 weight must have reported |
| Data providers | 3 at least |
| Gas for a recipient of STEEM | 100,000 |

**Settings planned for mainnet** (see [`mainnet/config.json`](mainnet/config.json))

| What | Value | How it changes |
|---|---|---|
| Cap and daily limit | None | By vote |
| Minimum to BNB | $5 | By vote |
| Bridge fee | 0.10% | By vote |
| BNB a messenger needs | 0.005 | By vote |
| BNB data providers | 8 addresses of 6 providers | By vote |
| Wait for higher limits, reopening and new code | 48 hours | By an upgrade |
| Wait for a validator set on BNB | 6 hours | By an upgrade |
| Time between two sets | 24 hours | By an upgrade |
| Jailed validators keep their weight | 14,400 blocks | By an upgrade |

## 21. What can go wrong

| Case | What happens |
|---|---|
| **Keys with 75% of the weight are stolen** | The thief can create and release any amount until the oracles pause. That took 28 to 42 seconds in drills, and there is no limit on the amount unless validators set one. The thief can't undo the pause for 48 hours, and it deletes the thief's validator set and code |
| **Keys with 90% are stolen** | As above, but a pause doesn't stop the thief's new validator set. The owners have 6 hours to send a newer one |
| **Validators with 75% work together** | Nothing in the contracts stops them. What's locked on SteemVM could still be saved by a chain upgrade |
| **More than 25% is offline** | Transfers wait until enough are back. Nothing is lost |
| **More than 25% is gone for good** | The others replace the validator set after 28 days |
| **More than a third refuses to sign** | The bridge stands still, also for a new set. Only a chain upgrade helps, on SteemVM's side |
| **More than a third refuses to pause** | The pause fails |
| **All messengers stop** | Transfers to BNB wait. Returns go on |
| **A messenger is dishonest** | It can only do nothing. The next one takes over |
| **A data provider lies** | A second one must say the same. If they disagree, others are asked |
| **The price feed stops** | Only the small fixed minimum counts. The messenger fee stays, or follows another price source |
| **The recipient on SteemVM can't be paid** | Only that payment waits. A contract that refuses STEEM can fetch it later |
| **A contract has a mistake** | 67% pause it, and 75% can replace the code while it's paused, after 48 hours. If the hub is too broken for that, a chain upgrade can help on SteemVM. BNB has no such way out |
| **A listed token has a problem of its own** | The bridge can only close it. For example, whoever can create new SHERPA can do so without the bridge, and Binance can do the same with its USDC |
| **Somebody sends tokens straight to a bridge contract** | They aren't credited to anyone. Always use the functions above |

**What the contracts don't do:** slash validators, refund a transfer, prove SteemVM's blocks to BNB (it isn't a light client), or give wrapped tokens a market. The bridge creates wSTEEM, but somebody has to
offer it for trading.

## 22. Questions and answers

**Can I lose tokens if a transfer gets stuck?**
No. They stay locked, and the transfer arrives as soon as enough validators and a messenger are online.

**Can I cancel a transfer?**
No. Its signatures would stay valid, so it could be paid twice.

**Who can take the locked STEEM?**
No single person. Custody pays out only what the hub tells it, and never more than is locked. The hub needs validators with 75% of the weight for each payout.

**Can the bridge freeze my wSTEEM?**
No. The token has no such function, and it can't be upgraded. A pause only stops the way through the bridge.

**Is wSTEEM always worth one STEEM?**
The bridge gives back one STEEM for each wSTEEM. On a market the price can differ.

**Why can't I deliver my own transfer?**
So that no outsider can try things out on the contract that creates tokens. If all messengers stop, transfers wait for one to return.

**Can one address mean two different things?**
Yes. The same address can belong to different contracts on SteemVM and on BNB Chain. Always check the chain too.

**Where can I see that it works?**
Real transactions on the test networks are in [DEPLOYMENTS.md](DEPLOYMENTS.md), and the complete launch in the [newest rehearsal report](Launch_rehearsal_report.md).

## More

- [Specification](https://github.com/blazeapps007/SteemVirtualMachine-EVM/blob/release/v0.0.9a/docs/evm-bridge/SPEC.md), with everything the oracles do
- [Validator guide](https://docs.svmapp.com/validate/bridge-to-bnb-chain)
- [Audits and the state of the fixes](audits)
- [Build and test the contracts](README.md#build-and-test)
