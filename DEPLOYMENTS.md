# Deployed contracts

**Testnets only. There is no mainnet deployment yet**, so any "SteemVM bridge" on BNB Chain mainnet is not ours. The tokens below have
no value.

## BNB testnet (chain ID 97)

These are the current contracts (commit `bb94c06`), deployed on 25 December 2026. They have the [fixes from the second audit](audits/2026-12-24-internal/FIXES.md), which nobody independent has checked,
except the last four (H-5, M-15, L-24 and L-47: who may replace the validator set). Those are in the code since later that day and come with release 2 of three contracts. The waits are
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
