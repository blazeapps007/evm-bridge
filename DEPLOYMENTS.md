# Deployed contracts

**Testnets only. There is no mainnet deployment yet**, so any "SteemVM bridge" on BNB Chain mainnet is not ours. The tokens below have
no value.

## BNB testnet (chain ID 97)

These are the current, upgradable contracts (commit `18073cc`), deployed and tested on 24 December 2026. The
[second audit](audits/2026-12-24-internal/README.md) looked at exactly this code. **The [fixes](audits/2026-12-24-internal/FIXES.md) aren't in these contracts,** and they can't be upgraded to them, so new ones will replace them. The waits are shorter than on mainnet: upgrades take 10 minutes here, 48 hours there.

| Contract | Address |
|---|---|
| `BridgeMinter` | [`0x7568969834d7ad42c5ece2E91260790fb230120A`](https://testnet.bscscan.com/address/0x7568969834d7ad42c5ece2E91260790fb230120A) |
| `BridgeVault` | [`0xED9c880318Da4C9A0C7BcaF225d9489c34750357`](https://testnet.bscscan.com/address/0xED9c880318Da4C9A0C7BcaF225d9489c34750357) |
| wSTEEM (SteemVM STEEM) | [`0x8A6FaAFb601396F1F2da99d5BCd97CB4d29E16ea`](https://testnet.bscscan.com/address/0x8A6FaAFb601396F1F2da99d5BCd97CB4d29E16ea) |
| wSBD (SteemVM Steem Backed Dollars) | [`0x8115135fBC865fe69D4e4a96839B16eaEeE0Bb13`](https://testnet.bscscan.com/address/0x8115135fBC865fe69D4e4a96839B16eaEeE0Bb13) |
| wSHERPA (SteemVM Sherpa) | [`0x6E626634cBfB9858bBC2606d0e13831F7b621982`](https://testnet.bscscan.com/address/0x6E626634cBfB9858bBC2606d0e13831F7b621982) |

**Tested here, 24 December 2026:**

| Check | Result |
|---|---|
| Minimum of $5 | 100 STEEM, 12 SBD and 31,000 SHERPA refused; 200 STEEM, 20 SBD and 60,000 SHERPA arrived minus the 0.10% fee |
| Returns | STEEM, SBD and SHERPA paid out on SteemVM in full. A token from BNB, listed by vote, went both ways through the vault |
| Same transfer delivered twice at once | [One succeeded](https://testnet.bscscan.com/tx/0x3c797f08c5cccff9d4c793b448c241c78be75209dadb6636ca0e1d17c60799ef), [the other was refused](https://testnet.bscscan.com/tx/0x8d99e3d693eeeb89c9a959d25b41882934fbdc9bbdaa2201adee2b60c361c71f) |
| Calls by strangers | All 84 refused |
| Upgrades by vote (83% of the weight, 10-minute wait) | `BridgeMinter` and the hub on SteemVM got new code at the same addresses. Nothing in them changed, and transfers both ways worked before, during and after |
| Validator set update after a stake change | Took effect on both chains, paid for by a messenger |
| Takeover drill: a thief with 75% of the keys plants [new code](https://testnet.bscscan.com/tx/0xf4cd2e988d8375250fd91f2de8f9f2e8f348e4d7118534701ef15297a06cb2ba) and its own validator set | Paused after 30 seconds; both were deleted |
| Upgrading while paused | `BridgeVault` got new code by a vote made during that pause. After the bridge reopened, transfers both ways worked |

In the upgrade tests the new code was a second copy of the same code. The drill that mints tokens without backing wasn't run here, because
it would leave these tokens unbacked. Prices came from a fixed local copy of the CoinGecko answer.

**Retired, don't use:**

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
