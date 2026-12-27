# Final rehearsal report: the bridge to BNB Chain

**26 December 2026.** Oracle `v0.0.9a`, contracts release 2 (commit `a83b318`), SteemVM branch `release/v0.0.9a` (commit `4aa8336`).

> **The launch has become shorter since this rehearsal:** see the [newer report](Launch_rehearsal_report.md).
>
> **Result: the launch works from the first step to the last, and no problem was found that needs a change to the contracts or the oracle.** The rehearsal did show
> [what the launch needs](#what-we-learned), above all that every validator should join before it.
>
> **The bridge is still not on mainnet, and no independent auditor has checked it.** The rehearsal was planned and run by the same AI that wrote the code. Everything ran on one
> computer, and nothing was sent to SteemVM's mainnet or to BNB Chain.

## Contents

1. [What was rehearsed](#what-was-rehearsed)
2. [Part A: the full launch](#part-a-the-full-launch)
3. [Part B: the real waiting times](#part-b-the-real-waiting-times)
4. [Part C: updating a validator with `update.sh`](#part-c-updating-a-validator-with-updatesh)
5. [What we learned](#what-we-learned)
6. [What it costs](#what-it-costs)
7. [What wasn't covered](#what-wasnt-covered)
8. [Checklist for the launch](#checklist-for-the-launch)

## What was rehearsed

| | Part A: launch | Part B: waiting times | Part C: `update.sh` |
|---|---|---|---|
| Question | Does the launch work with today's validators and the settings planned for mainnet? | Do the 6-hour, 24-hour, 48-hour and 28-day waits hold, with mainnet's chain IDs? | Can a validator update without breaking anything? |
| SteemVM side | A copy of mainnet at block 673,504, with its balances and contracts | A local chain with ID 81630 | A real `v0.0.9` node that follows mainnet |
| BNB side | A local chain with ID 56 and Chainlink's real BNB/USD contract | A local chain with ID 56 | Not needed |
| Validators | 13, with the stakes of that day | 13, with the same stakes | One oracle with a new key that isn't a validator |
| Oracle | The published Docker image | The published image for the launch. Later the same source, built with a clock that can be moved | The published image |

**Why SteemVM's copy has another chain ID in part A:** it runs as `SteemVM-Testnet-81631`, so that no transaction made there can ever be valid on mainnet. The contracts treat every chain
except 81630 and 56 as a test network and then allow shorter waits. That's why part B exists: it uses the real IDs, so the contracts enforce the real waits.

**The settings** are the ones planned for mainnet: STEEM, SBD and SHERPA, no maximum, at least $5 per transfer, a 0.10% bridge fee, 48 hours for upgrades, higher limits and
reopening, 6 hours for a new validator set, and 8 addresses of 6 BNB data providers.

**The 13 validators** share 135,756 STEEM of stake like this: 23.8%, 22.3%, 11.5%, 11.2%, 8.9%, 8.9%, 5.2%, 3.8%, 1.8%, 1.1% and three with 0.5%.

## Part A: the full launch

### Before the start

| Check | Result |
|---|---|
| The code is what's published | The contracts were built from a new clone of the public repositories. All nine contracts and the proxy match the hashes in the oracle release |
| BNB data providers | All 8 addresses answered, each on chain 56 and 2 to 4 blocks behind finality. The gas price was 0.05 gwei (one said 0.1) |

### Deploying and opening

| Step | Result |
|---|---|
| SteemVM contracts | Deployed. The tool was stopped halfway on purpose. The second run found what was there and finished the rest |
| Bridge keys | Registered 24 to 48 seconds after each one got its STEEM |
| `bridge start` with the six largest validators (86.7%) | Refused: 90% is needed |
| With the seventh (91.9%) | Started. A second `start` was refused |
| BNB contracts | The deployer ran out of BNB halfway (on the local chain, gas first cost about 20 times the real price). `verify-deployment` then said `WRONG` on all seven oracles, as it should. The second run finished the job |
| `bridge verify-deployment` | All 9 contracts `ok` on all seven oracles. With one address changed in the file: `WRONG` |
| A transfer before the opening | Refused: paused |
| Opening | Six votes (86.7%) weren't enough. The seventh (91.9%) opened it within seconds |
| Messengers | Three joined and were listed on both sides after about 100 seconds |

### Transfers

| Transfer | Time | What arrived |
|---|---|---|
| 200 STEEM to BNB, sent before there was any messenger | 55 s | 199.8 wSTEEM |
| 20 SBD to BNB | 6 s | 19.98 wSBD |
| 50,000 SHERPA to BNB | 8 s | 49,950 wSHERPA |
| 50 STEEM back | 27 s | 50 STEEM |
| 5 SBD back | 23 s | 5 SBD |
| 10,000 SHERPA back | 24 s | 10,000 SHERPA |

- **The way back is free.** The way there cost 0.10%, plus 0.222 STEEM for the messenger once the fee had settled.
- **The minimum of $5 works.** With the copied prices it was 120.86 STEEM, 12.84 SBD or 30,215 SHERPA. Transfers of 120 STEEM, 12 SBD and 30,000 SHERPA were refused, and so was one that paid the messenger too little.
- These times come from a local BNB chain. On BNB's real test network, returns took 10 to 20 seconds.

### Attacks and failures

| Test | Result |
|---|---|
| A stranger calls every protected function on both chains | All 84 calls refused |
| The same transfer is delivered twice | Refused: `AlreadyDelivered` |
| Two messengers send the same delivery at the same moment | Exactly one succeeded |
| One validator (11.5%) goes offline | A transfer still arrived after 15 seconds |
| Another one (23.8%) goes offline too, so 56.6% is left | The transfer waited. It arrived 16 seconds after the second one came back |
| Pause with 57.6% | Not enough |
| Pause with 69.1% | Both sides stopped within seconds, and transfers were refused in both directions |
| Reopening with 91.9% | Both sides open 105 seconds after the first vote. Most of that was the time to give seven commands |
| Six small validators join later | All registered. They [count from the next set on](#what-we-learned) |

### At the end

After about half an hour, locked equalled minted for every token:

| Token | Locked on SteemVM | Minted on BNB |
|---|---|---|
| STEEM | 988.86 | 988.86 |
| SBD | 14.98 | 14.98 |
| SHERPA | 39,950 | 39,950 |

No container had restarted, no oracle had raised an alarm, and every validator still sent its price votes. The treasury had received its 25% of the bridge fee: 0.21 STEEM, 0.005 SBD and 12.5 SHERPA.

## Part B: the real waiting times

Here the contracts saw the chain IDs 81630 and 56, and the deployment tool ran in mainnet mode for the first time. Both chains' clocks were moved forward to get past each wait.
Each test tried first **shortly before** the end of the wait and then **after** it.

| Rule | Before the end | After it |
|---|---|---|
| A new validator set can be started after 24 hours | Refused at 23 hours | Started, with all 13 validators |
| It waits 6 hours on BNB | Refused at once and 2 minutes before | Took effect by itself |
| New code for the hub waits 48 hours | Refused at once and 1.5 minutes before | In effect 10 seconds after the oracles saw the end of the wait |
| New code for `BridgeMinter` waits 48 hours | The same | The same, and a transfer on the new code arrived |
| A new bridge fee waits 48 hours | The same | The same |
| Reopening after a pause with less than 90% waits 48 hours (voted with 77.8%) | Refused at once and 5 minutes before | Both sides open after 5 seconds |
| A set signed by two thirds waits 28 days | Refused at once and 5 minutes before | Took effect |

**The last row is the way out of the worst case.** Validators with 25.7% of the weight left for good, so a transfer to BNB couldn't get its signatures. The other 74.3% signed a new set. After 28 days
it took effect, the transfer arrived, and locked equalled minted (599 STEEM).

**The tool and the contracts also refused:**

- deploying without a key file, deploying a test configuration to mainnet's chain IDs, and every test command in mainnet mode
- waits shorter than the minimum
- the BNB side before `bridge start`
- a vote for code that isn't in the oracle's release, unless the operator overrides it with `--unpublished`

## Part C: updating a validator with `update.sh`

| Step | Result |
|---|---|
| `./update.sh release/v0.0.9a` | Done after 44 seconds. The oracle runs `v0.0.9a`. The node wasn't restarted, and `oracle/.env` is unchanged |
| The same command again | Changes nothing |
| Back to `release/v0.0.9`, then forward again | Both work |

## What we learned

**1. All 13 validators should join before the launch.** The bridge can start with 90% of the stake, but transfers need 75% online.

| Who joined | Left if the largest goes offline | Left if the second largest does |
|---|---|---|
| Only the seven largest | 68.1%: transfers stop | 69.6%: transfers stop |
| All 13 | 76.2%: transfers go on | 77.7%: transfers go on |

**2. Late joiners have to wait.** A validator that registers after `bridge start` counts only after the next validator set: up to 24 hours, plus 6 hours on BNB.

**3. The deployer needs a reserve.** About 0.02 BNB and 1 STEEM are plenty. If it runs out, nothing is lost: add funds and run the same command again. If `verify-deployment` says `WRONG` because the deployment isn't
finished, validators simply don't vote yet.

**4. The same address can mean two things.** A deployer that uses the same account on both chains gets equal addresses there. In the rehearsal, the address of `BridgeMinter` on BNB was also that of
the validator list's code on SteemVM. That's harmless, but confusing. So the announcement should always name the chain, and list only the proxies.

**5. Some error messages are normal between the start and the BNB deployment:** `no contract at …`, `this oracle can't tell what happens on BNB`, and an error at the end of `bridge status`. They end once
the BNB contracts exist.

**6. A price vote can fail once and is sent again.** If a validator sends an EVM transaction from its operator address at the very moment its oracle sends a price vote, for example to fund the bridge key from
MetaMask, the node refuses that vote with `address already reserved`. It happened four times. The oracle sent each one again 15 seconds later, and no vote was lost.

One delivery confirmation also failed once, because the node didn't find a transaction yet. The oracle's next try succeeded.

## What it costs

| What | Gas | Cost |
|---|---|---|
| Deploying on SteemVM | | 0.033 STEEM |
| Deploying on BNB | 10.9 million | 0.0005 to 0.0007 BNB at 0.05 gwei |
| Each bridge key | | About 1 STEEM lasts for thousands of reports |
| Each messenger | | At least 0.005 BNB. We suggest 0.02 |

## What wasn't covered

- **BNB's real network.** The BNB side was a local chain. The same contracts have been running on BNB's test network since 25 December, with [links to the transactions](DEPLOYMENTS.md).
- **Bridge and Steem deposits at the same time.** The copy had no Steem keys, so confirming deposits and signing for `svm.bank` were off.
- **SteemVM's real node in part B.** Three of its built-in contracts (staking, SBD and prices) were replaced by simple ones there. Part A used the real ones.
- **The unmodified oracle over days.** For the waits in part B, its clock was moved. Everything else in it was the released source.
- **Theft of keys.** Not repeated. In earlier drills the oracles paused the bridge 28 to 42 seconds after the first false transfer.
- **The Python and JS oracles.** They don't have the bridge yet, so validators who use them have to switch to Go.
- **The bridge page in the app.** It doesn't exist yet.
- **An independent audit.** There were two [internal ones](audits), both by AI.

## Checklist for the launch

1. Decide on an independent audit.
2. All validators run the Go oracle `v0.0.9a`.
3. The deployer account has about 1 STEEM and 0.02 BNB.
4. Test the 8 BNB data provider addresses again.
5. Deploy the SteemVM side from a new clone of the public repositories, and announce the hub address.
6. **All 13** validators switch the bridge on and send their bridge key about 1 STEEM.
7. One validator runs `bridge start`.
8. Deploy the BNB side, and publish `deploy.json`.
9. Every validator runs `bridge verify-deployment` and compares the settings.
10. At least three validators switch on the messenger and send BNB to their own address.
11. Validators open the bridge with `bridge unpause`. With 90% of the weight it opens at once.
12. Send a small transfer both ways with each token, and check `bridge status`: locked must equal minted.
13. Publish the token addresses, always together with their chain.

Steps 2, 6 and 9 to 11 are explained in the [validator guide](https://docs.svmapp.com/validate/bridge-to-bnb-chain).

## Run it yourself

[`testnet/rehearsal/rehearsal.sh`](testnet/rehearsal/rehearsal.sh) sets up part A with Docker: 13 nodes, 13 oracles and a local BNB chain, with the settings from [`mainnet/config.json`](mainnet/config.json). It first
needs a snapshot of mainnet, which [`testnet/snapshot.sh`](testnet/snapshot.sh) downloads. The keys it makes are for this test only and stay outside the repository.

How the contracts work: [HOW_IT_WORKS.md](HOW_IT_WORKS.md).
