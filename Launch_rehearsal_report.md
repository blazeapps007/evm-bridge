# Launch rehearsal report: the shorter launch

**27 December 2026.** Oracle `v0.0.9a` and contracts with the shorter launch: `SvmBridgeHub` and `SvmBridgeSets` release 3, `SvmBridgeVotes`, `SvmBridgeFees` and `SvmBridgeTokens` release 2. Run 3 also has `SvmBridgeCustody` and `BridgeVault` release 2.

> **Result: it works. Validators only update their oracle, and the bridge opens by itself.** A third run added USDC and WBNB and found one wrong
> number in the oracle, which is fixed.
>
> **The bridge is still not on mainnet, and no independent auditor has checked it.** The rehearsal was planned and run by the same AI that wrote the code, on one computer. Nothing was
> sent to SteemVM's mainnet or to BNB Chain.

## What changed

| | Before ([first rehearsal](Final_reharsal_report.md)) | Now |
|---|---|---|
| First validator set | After validators with 90% of the stake had registered a key | A snapshot of the live stake, made during the deployment |
| Hub address | Each validator put it into `oracle/.env` | Part of the oracle release |
| Gas for the bridge key | Each validator sent 1 STEEM by hand | The oracle sends it from the operator address, once |
| Checking the contracts | By command, with a file | The oracle does it before it votes |
| Opening | Each validator voted by command | The oracle votes if every check passed |
| Who signs at first | Bridge keys | Operator keys, until the first validator update brings in the bridge keys |

**What a validator does:** `./update.sh release/v0.0.9a`.

## The setup

- **SteemVM side:** a copy of mainnet at block 686,699, with 13 validators and the stakes of that day. It runs as `SteemVM-Testnet-81631`, so nothing made there is valid on mainnet.
- **Run 1:** the settings planned for mainnet, and a local BNB side with ID 56, where the contracts enforce the real waits.
- **Run 2:** a second bridge on the same chain, with waits of minutes instead of days, and a local BNB side with ID 97.
- **Oracles:** built from the current source, with the addresses of the rehearsal's bridge built in. Their `.env` had no bridge settings.

## Run 1: deployment, opening, transfers, pause

| Step | Result |
|---|---|
| Deployment | About 1 minute 45 seconds for both sides, including the first validator set |
| **An oracle whose release names a wrong creation transaction** | It logged `NOT VOTING TO OPEN IT` with the reason, and didn't vote |
| Each oracle's start | Within about a minute it made its bridge key, sent it 1 STEEM, registered it, checked all 9 contracts and voted |
| Six largest validators, 86.66% | The bridge stayed closed |
| The seventh, 91.89% | **It opened by itself**, less than 30 seconds after that oracle started |
| Six more validators, later | They registered and took part |
| A messenger with 0.004 BNB, then 0.006 | Not accepted, then approved and listed without anybody's help |
| 1,000 STEEM, 100 SBD and 50,000 SHERPA to BNB | Arrived after 4, 9 and 3 seconds, minus the 0.10% fee |
| 50 SBD, 20,000 SHERPA and 400 STEEM back | Arrived in full after 33, 16 and 17 seconds |
| A pause by four validators | Stopped both sides. **No oracle voted to lift it**, not even two that were restarted |
| Reopening by seven operators | Worked. A transfer sent before BNB had reopened arrived 23 seconds later |
| About 40 forged deliveries from a validator that wasn't a messenger | All refused: only listed messengers may deliver |

## Run 2: the 75% opening and the change to the bridge keys

| Step | Result |
|---|---|
| Five validators, 77.75% | The bridge stayed closed during the wait, and **opened by itself about 30 seconds after it** |
| `ORACLE_BRIDGE_AUTO_OPEN=false` | That oracle registered its key and didn't vote |
| `ORACLE_BRIDGE_ENABLED=false` | That oracle took no part. Its validator stays listed under its operator address |
| First validator update | Started by itself, signed by 91% with the operator keys, and took effect after its wait |
| After it | 12 validators sign with their bridge keys. The 13th is the one with the bridge switched off |
| Transfers through the whole change | 12 to BNB and 12 back. All arrived with the exact amount: 4 to 8 seconds to BNB, 15 to 41 seconds back |
| At the end | Locked and minted were both 1,198.2 STEEM |

In both runs the price votes went on, and no oracle logged an unexpected error.

## Run 3: USDC and WBNB from the first day

**27 December 2026, after the two runs above.** USDC and WBNB joined the first token list. Both have their home on BNB Chain, so `SvmBridgeCustody` and `BridgeVault` are now release 2, and `SvmBridgeTokens`
(also release 2) creates their versions on SteemVM. Tokens from BNB carry the chain in their name there: `bnb.USDC` and `bnb.WBNB`. Another chain can add its own USDC later without a mix-up.

The setup was that of run 1, with a newer copy of mainnet (block 687,371). The local BNB side had the real code of USDC and WBNB, copied from BNB Chain.

| Step | Result |
|---|---|
| Deployment | Both tokens were created at the addresses calculated before. The tool first compared their names and decimals with BNB Chain |
| Seven oracles, 91.89% | They checked the contracts, voted, and the bridge opened by itself |
| 1,000 USDC and 1 WBNB to SteemVM | Arrived in full after 18 and 22 seconds, as `bnb.USDC` and `bnb.WBNB` |
| 100 and 50 USDC, 0.5 WBNB and 500 STEEM to BNB | Arrived after 5 to 7 seconds, minus the 0.10% fee |
| 7.25 USDC and 200 STEEM to SteemVM | Arrived in full after 22 and 42 seconds |
| 4.9 USDC to BNB | Refused: the minimum is 5 |
| At the end | Locked and minted were equal: 857.4 USDC, 0.5005 WBNB, 299.5 STEEM |
| `bridge verify-deployment` | All 9 contracts are what they should be |

**One problem found and fixed, in the oracle:** returning USDC on BNB costs more gas than minting a wrapped token (336,190 here). The messenger fee was calculated for minting and could have paid too little. The estimate is now
35,000 gas higher for every transfer to BNB, well under $0.01.

**Renamed afterwards: BNB is `wBNB` on SteemVM.** The main coin of a chain gets a plain `w`, and other tokens keep the chain in their name, like `bnb.USDC`. The contract knows the coin by its address. A second, shorter
run with that version (copy of block 687,666) had the same result: the bridge opened by itself, 1 WBNB and 200 USDC arrived in full, 0.4 wBNB, 60 bnb.USDC and 300 STEEM went to BNB in 7 to 9 seconds, locked and minted
were equal, and all 9 contracts passed the check.

**Know this about the two tokens:**

- USDC on BNB Chain is Binance's version, not Circle's own. Binance can create more of it and change its code. If it fails, `bnb.USDC` loses its value too.
- SteemVM has no price for USDC or BNB, so their minimums are fixed: 5 USDC and 0.012 WBNB. Validators can change them by vote.

## Other tests

- All 442 contract tests pass, 22 of them new, and the storage check passes.
- All 89 tests of the oracle's bridge pass.

## What wasn't covered

- **An independent audit.** The changes of this version were tested, but nobody else has reviewed them.
- **The real waits of the new steps, with a clock.** The 48-hour opening and the first validator update ran with short waits. The contracts refuse shorter ones on 81630 and 56, and a contract test covers that.
- **A node that started from a snapshot after the deployment.** Its oracle asks a public node for the old transactions and checks them itself. Only unit tests cover this.
- **The attack drills of the earlier reports** weren't repeated against this version.
- **The published image and `update.sh`.** The first rehearsal covered `update.sh`. The new image doesn't exist yet: it needs the addresses from the real deployment.

## What this means for the launch

1. **The decision about an audit comes before the deployment.** Once enough validators have updated, the bridge opens without another step.
2. **Order:** deploy both sides, put `published.json` into the release, publish the oracle image, then announce it. Validators who installed `v0.0.9a` before have to run the same command again.
3. **A messenger must be ready,** with at least 0.005 BNB. Without one the bridge opens, but transfers to BNB wait.
4. **For about the first 30 hours the operator keys sign.** They are on the oracle's server anyway.
5. **Every validator should update.** Transfers need 75% of the stake online.
