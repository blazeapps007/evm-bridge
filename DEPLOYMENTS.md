# Deployed contracts

## Mainnet: SteemVM (81630) and BNB Chain (56)

Deployed on 27 December 2026 from commit `5f09938`. **The bridge is closed until the validators open it.** Only the addresses here are ours: anyone can create a token called wSTEEM.
No independent auditor has checked these contracts.

| On BNB Chain | Address |
|---|---|
| `BridgeMinter` | [`0x74F9741dD2369B7eA54357A762f4d997E6b5a49F`](https://bscscan.com/address/0x74F9741dD2369B7eA54357A762f4d997E6b5a49F#code) |
| `BridgeVault` | [`0xbF55F05A156253971ff7CB176e8914e17b15fa14`](https://bscscan.com/address/0xbF55F05A156253971ff7CB176e8914e17b15fa14#code) |
| wSTEEM (SteemVM STEEM) | [`0x0a724597d511A09F6b5DF21826921522F9de9145`](https://bscscan.com/address/0x0a724597d511A09F6b5DF21826921522F9de9145#code) |
| wSBD (SteemVM Steem Backed Dollars) | [`0x987d0545eD4E0BdaFC0606E167e27AccE68C0765`](https://bscscan.com/address/0x987d0545eD4E0BdaFC0606E167e27AccE68C0765#code) |
| wSHERPA (SteemVM Sherpa) | [`0xFee443DC627a9fd1A20DDc25085C78BC8CA26667`](https://bscscan.com/address/0xFee443DC627a9fd1A20DDc25085C78BC8CA26667#code) |

BscScan shows the source code of all of them. The wrapped tokens have the same code as wSTEEM, so it counts for all three.

| On SteemVM | Address |
|---|---|
| `SvmBridgeHub` | [`0xa18Cac02A3DeF6290e3086C82f9B93ae84566311`](https://evmscan.steemvmscan.com/address/0xa18Cac02A3DeF6290e3086C82f9B93ae84566311?tab=contract) |
| `SvmBridgeCustody` | [`0xA61A0fb765183D1F61BF235626188Dc9b3A24990`](https://evmscan.steemvmscan.com/address/0xA61A0fb765183D1F61BF235626188Dc9b3A24990?tab=contract) |
| `SvmBridgeTokens` | [`0x5EFb9d0457362750a4b9E959e68602B25F199779`](https://evmscan.steemvmscan.com/address/0x5EFb9d0457362750a4b9E959e68602B25F199779?tab=contract) |
| `SvmBridgeVotes` | [`0xcdF52bf97352335249E3F20901716a23F5747eb5`](https://evmscan.steemvmscan.com/address/0xcdF52bf97352335249E3F20901716a23F5747eb5?tab=contract) |
| `SvmBridgeSets` | [`0x8196d8692FdE201Fe9Ed4998a579a437b3148A70`](https://evmscan.steemvmscan.com/address/0x8196d8692FdE201Fe9Ed4998a579a437b3148A70?tab=contract) |
| `SvmBridgeFees` | [`0xfaBab854E0938e17114980e9CB979107b9db6F37`](https://evmscan.steemvmscan.com/address/0xfaBab854E0938e17114980e9CB979107b9db6F37?tab=contract) |
| `SvmBridgeRpcs` | [`0x5c8201143d35C85C55A5fBBF93169d2e046c2A3b`](https://evmscan.steemvmscan.com/address/0x5c8201143d35C85C55A5fBBF93169d2e046c2A3b?tab=contract) |
| bnb.USDC (USD Coin from BNB Chain) | [`0x65Ba9B69c3b97E671cDc73A1A2De98F29F41d768`](https://evmscan.steemvmscan.com/address/0x65Ba9B69c3b97E671cDc73A1A2De98F29F41d768?tab=contract) |
| wBNB (Wrapped BNB from BNB Chain) | [`0xb7C46e32bCf50d2bE3EE3556e3B8c6A2f6f8363d`](https://evmscan.steemvmscan.com/address/0xb7C46e32bCf50d2bE3EE3556e3B8c6A2f6f8363d?tab=contract) |

The SteemVM explorer shows the source code of all of them too. It says "partial match", because the contracts are compiled without a fingerprint of their source, so a full match isn't possible.
`./mainnet/launch.sh verify-svm` compares every source file it shows with ours.

[`deployments/bsc-mainnet.json`](deployments/bsc-mainnet.json) has the code behind each contract and the transactions that created them. Validator set 1 is the stake at block 688,265, with all 13 validators. The deployer keeps no rights.

**The testnet contracts below** have no value.

## BNB testnet (chain ID 97)

These are the current contracts, deployed on 25 December 2026 (commit `bb94c06`) and [upgraded by vote](#upgrade-to-release-2) the same day (commit `a432ec9`). They have the [fixes from the second audit](audits/2026-12-24-internal/FIXES.md), which nobody independent has checked. The waits are
shorter than on mainnet: upgrades take 10 minutes here, 48 hours there.

| Contract | Address |
|---|---|
| `BridgeMinter` | [`0x2acac4d2eAa0e39d113Eb66EA9C2B1e0FF4d5FB8`](https://testnet.bscscan.com/address/0x2acac4d2eAa0e39d113Eb66EA9C2B1e0FF4d5FB8) |
| `BridgeVault` | [`0xb295fc00a05f9402206426FD663097a0bEdbB17B`](https://testnet.bscscan.com/address/0xb295fc00a05f9402206426FD663097a0bEdbB17B) |
| wSTEEM (SteemVM STEEM) | [`0x1E42dB4b5dFd09F7Da09a590D0c48Ebd5c52e203`](https://testnet.bscscan.com/address/0x1E42dB4b5dFd09F7Da09a590D0c48Ebd5c52e203) |
| wSBD (SteemVM Steem Backed Dollars) | [`0x4E7e0167F63923a1559e3cF27a452A307042445B`](https://testnet.bscscan.com/address/0x4E7e0167F63923a1559e3cF27a452A307042445B) |
| wSHERPA (SteemVM Sherpa) | [`0x8BD41313b479004Ae3157E1afE740d22db8A0882`](https://testnet.bscscan.com/address/0x8BD41313b479004Ae3157E1afE740d22db8A0882) |

[`deployments/bsc-testnet.json`](deployments/bsc-testnet.json) lists all contracts on both sides and the transactions that created them. `bridge verify-deployment` checked them against the
released code before the bridge opened.

**Tested on these contracts:**

| Check | Result |
|---|---|
| Opening | The bridge started paused and opened by vote |
| Transfers to BNB | 300 STEEM, 30 SBD and 80,000 SHERPA arrived minus the 0.10% fee |
| Returns | 100 STEEM, 10 SBD and 20,000 SHERPA paid out on SteemVM in full, with nothing to claim |
| Same transfer delivered again | [Refused](https://testnet.bscscan.com/tx/0xadb1e56694c78a0899c5b3580e07e427cfff07e69561b9d7e68aba067f923089) |
| Calls by strangers | All 84 refused |
| Minimum of $5 | With the validators' prices it came to 127.35 STEEM, 12.84 SBD or 31,836.55 SHERPA. 100 STEEM, 4 SBD and 25,000 SHERPA were refused; 160 STEEM, 15 SBD and 60,000 SHERPA arrived |

### Upgrade to release 2

It brought the last four fixes of the audit (H-5, M-15, L-24 and L-47): who may replace the validator set on BNB. The addresses above stayed the same.

| Contract | Chain | New code |
|---|---|---|
| `BridgeMinter` | BNB testnet | [`0x761D21259b4475FBEf3bBd8AcF874425D14640CF`](https://testnet.bscscan.com/address/0x761D21259b4475FBEf3bBd8AcF874425D14640CF) |
| `SvmBridgeHub` | SteemVM testnet | `0x49809419022CCea765f684e1EcE86817F2d17a70` |
| `SvmBridgeSets` | SteemVM testnet | `0x5C19614ba3Ad858bEF3f09633e43424e0A21Cf00` |

`verify-deployment` compares with the code a bridge was created with, so it needs the oracle release from before this upgrade.

| Check | Result |
|---|---|
| Order | The five oracles were updated one after another, then the validators voted, then came the 10-minute wait. A transfer sent while three oracles were new and two old arrived |
| Published code only | An oracle that wasn't updated refused to vote for the new code. The others voted without any override |
| Upgrade | [Carried to BNB](https://testnet.bscscan.com/tx/0xb744bbe09144dc92c2c960ed865d0f416f70534d235321a378607802da5a1c98) and [put into effect](https://testnet.bscscan.com/tx/0xf930e488daf5da28b2f6f5c0201ea798d1ae0eb236d5f1fe5153039b6a2acdb6) after the wait. The two contracts on SteemVM followed within a minute |
| Transfers afterwards | [200 STEEM](https://testnet.bscscan.com/tx/0x33ed09450c169341d378f5990c8d4d6cd71d34e07388f10ee02ba8f8acc0261f) to BNB, [5 SBD](https://testnet.bscscan.com/tx/0x80ae78941aae866328bc9b7215045b1a503be9dc02eb97cd81c8a2dd33150123) and [1,000 SHERPA](https://testnet.bscscan.com/tx/0x001363cdee5b42930dc734bb7f16ef4edee3a2da81df8094fa5566a1fbb8edcb) back. What is locked still equals what is minted |
| A set signed by 90% survives a pause | [The new set](https://testnet.bscscan.com/tx/0x5d32d0254445e779adb3f780f6437c60602f3513ac00aeedaaa9dda5e3f5307f) arrived within 30 seconds of the stake change, then the validators [paused the bridge](https://testnet.bscscan.com/tx/0xca4c6438050124c32d03bacbaa31efc2ab48c9cd09b7157e557ecbd48c932e6b). The set stayed and [took effect during the pause](https://testnet.bscscan.com/tx/0xefbeffae45c3b1e376a0b8184610a103c1381315c892fd5e5f0b8d8b979d1510). After the vote to resume, a transfer arrived |
| Two thirds free a locked bridge | A validator with 25.5% of the weight went offline for good, so a transfer to BNB waited. After its stake dropped, the other four (74%) signed a new set. It was [carried to BNB](https://testnet.bscscan.com/tx/0xb27c9b80a1c79fbfbb7167016aeaf3578e1735fc1ed3bd83fced17a235bc3a4e), [took effect](https://testnet.bscscan.com/tx/0x12ca6c08bb0a8eb46c25753873058b18fede06c10a1937b078200ccbb6e6ddc3) 30 minutes later (28 days on mainnet), and [the transfer arrived](https://testnet.bscscan.com/tx/0x599ab8f0c66ec709c3c3d23f50a720d6b5b7ecb9e8287d042b08e3972e7f2253) with that validator still offline. Both messengers had been restarted in between. Three newer sets were started during the wait and didn't restart it |

**Found on the way,** all in the oracle and fixed:

- An updated oracle couldn't read the old `BridgeMinter`, so the bridge would have stood still between the oracle update and the upgrade. This was fixed before the vote.
- A set signed by two thirds was carried an hour after it was made. Here a new one may be started every 10 minutes, so it never got that far. Main chains need at least 12 hours between two sets.
- A messenger counted signatures with the weights it had last seen on BNB, and had none after a restart. On mainnet too, it might never have carried the set that frees a locked bridge.

**Tested on a first deployment of the same code,** which isn't used any more: `BridgeMinter` [`0xf163cf4079516A8aA7a157eA968E436BC0fCA511`](https://testnet.bscscan.com/address/0xf163cf4079516A8aA7a157eA968E436BC0fCA511). Its wSTEEM is partly unbacked because of the theft drill.

| Check | Result |
|---|---|
| Two messengers deliver the same transfer at once | [One succeeded](https://testnet.bscscan.com/tx/0x06f20ee09bec9dd125c03cf35d83d0c42afec804186381ddbe1de0328f13fee9), [the other was refused](https://testnet.bscscan.com/tx/0xe68af88ed50fffda281d34273b384c23231895a6e891510942724529bc2bc454) |
| A token from BNB, listed by vote | Went both ways through the vault |
| Upgrades by vote (all validators, 10-minute wait) | `BridgeMinter` and the hub on SteemVM moved to release 2 at the same addresses, and transfers both ways worked after it. Code of the release already in use was refused |
| Pause and resume by vote | 42% of the weight wasn't enough, 82% was. Nobody could transfer until all five validators voted to resume |
| Validator set update after a stake change | Took effect on both chains in 4 minutes, by itself |
| Theft drill: a thief with 75% of the keys mints without backing | [18,000 wSTEEM](https://testnet.bscscan.com/tx/0x480cd36c9e0b7e397e554ebb856bb97913d47b957bdc8bfbb852c0cb11a68aa2) in about 40 seconds, until the oracles paused the bridge. **Nothing but a limit would make that less** |
| Recovery | After the operators cleared the alarm and voted, a transfer worked again |
| Takeover drill: the same thief plants [new code](https://testnet.bscscan.com/tx/0x66bfa3150b3c297da7a39583b5d1dcf57b2e019d76d1ba6c68ba4f32eead97f8) and its own validator set | Paused after 35 seconds; both were deleted |

In the upgrade tests the new code was the same code with the next release number. Prices came from a fixed local copy of the CoinGecko answer.

**Retired, don't use:**

- 24 December, upgradable, the code of the second audit without its fixes: `BridgeMinter` [`0x7568969834d7ad42c5ece2E91260790fb230120A`](https://testnet.bscscan.com/address/0x7568969834d7ad42c5ece2E91260790fb230120A), tokens [`0x8A6FaAFb601396F1F2da99d5BCd97CB4d29E16ea`](https://testnet.bscscan.com/address/0x8A6FaAFb601396F1F2da99d5BCd97CB4d29E16ea) (wSTEEM),
  [`0x8115135fBC865fe69D4e4a96839B16eaEeE0Bb13`](https://testnet.bscscan.com/address/0x8115135fBC865fe69D4e4a96839B16eaEeE0Bb13) (wSBD) and [`0x6E626634cBfB9858bBC2606d0e13831F7b621982`](https://testnet.bscscan.com/address/0x6E626634cBfB9858bBC2606d0e13831F7b621982) (wSHERPA).
- 24 December, with the audit fixes but not upgradable: `BridgeMinter` [`0x5a851b1831145830D9fe60CC2e3bc0299c85676f`](https://testnet.bscscan.com/address/0x5a851b1831145830D9fe60CC2e3bc0299c85676f) and
  [`0x8cC3E3dcc17eF1d5C2bc3eC296C9Bca8dCc4d882`](https://testnet.bscscan.com/address/0x8cC3E3dcc17eF1d5C2bc3eC296C9Bca8dCc4d882), tokens [`0x496809cd43F151f8330434E4b6af75Ab177E9d02`](https://testnet.bscscan.com/address/0x496809cd43F151f8330434E4b6af75Ab177E9d02) (wSTEEM),
  [`0x5ca8486347Ad781Ef300D7bC5E1b43E79bfCb306`](https://testnet.bscscan.com/address/0x5ca8486347Ad781Ef300D7bC5E1b43E79bfCb306) (wSBD) and [`0x8bC2A65Bb263f419ad2896748a7b2ca687Ff6c1E`](https://testnet.bscscan.com/address/0x8bC2A65Bb263f419ad2896748a7b2ca687Ff6c1E) (wSHERPA).
- 23 December, without the fixes: `BridgeMinter` [`0x97444BcAec0cb3dB78827b810b802CBB38398740`](https://testnet.bscscan.com/address/0x97444BcAec0cb3dB78827b810b802CBB38398740).

## Ethereum Sepolia (chain ID 11155111)

**Old contracts** (commit `b66901b`), without the audit fixes. Current oracles don't work with them.

| Contract | Address |
|---|---|
| `BridgeMinter` | [`0x5a851b1831145830D9fe60CC2e3bc0299c85676f`](https://sepolia.etherscan.io/address/0x5a851b1831145830D9fe60CC2e3bc0299c85676f) |
| `BridgeVault` | [`0xbfa76fC543E71e20B17aE696e6a387DDFf2C89a5`](https://sepolia.etherscan.io/address/0xbfa76fC543E71e20B17aE696e6a387DDFf2C89a5) |
| wSTEEM (SteemVM STEEM) | [`0xbe710E4BFF07bb5863e0c99609D15A226012e90a`](https://sepolia.etherscan.io/address/0xbe710E4BFF07bb5863e0c99609D15A226012e90a) |
| wSBD (SteemVM Steem Backed Dollars) | [`0xf6fC641f741D8A9ADB392dC6bf02Ae3AD3d0603F`](https://sepolia.etherscan.io/address/0xf6fC641f741D8A9ADB392dC6bf02Ae3AD3d0603F) |
| wSHERPA (SteemVM Sherpa) | [`0x843A44eD55B592ec51df0D2038e93A924fB8a102`](https://sepolia.etherscan.io/address/0x843A44eD55B592ec51df0D2038e93A924fB8a102) |

Earlier Sepolia deployments are retired.

## SteemVM side

The SteemVM contracts for these tests run on a private test network (`SteemVM-Testnet-81631`, EVM chain ID 81631), which has no public
RPC. Nothing is deployed on SteemVM mainnet (81630).
