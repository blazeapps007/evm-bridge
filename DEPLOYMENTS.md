# Deployed contracts

**Testnets only. There is no mainnet deployment yet**, so any "SteemVM bridge" on BNB Chain mainnet is not ours. The tokens below have
no value.

## BNB testnet (chain ID 97)

**One version behind:** these contracts can't be upgraded and have no minimum in dollars. The current code hasn't been deployed here yet.

The contracts have the [audit fixes](audits/2026-12-23-internal/FIXES.md) and the bridge fee (commit `6c5f528`). Deployed and tested on 24 December 2026.

| Contract | Address |
|---|---|
| `BridgeMinter` | [`0x5a851b1831145830D9fe60CC2e3bc0299c85676f`](https://testnet.bscscan.com/address/0x5a851b1831145830D9fe60CC2e3bc0299c85676f) |
| `BridgeVault` | [`0x98F341d722A4dE2800488cDE8389A7e7E61E26CA`](https://testnet.bscscan.com/address/0x98F341d722A4dE2800488cDE8389A7e7E61E26CA) |
| wSTEEM (SteemVM STEEM) | [`0x496809cd43F151f8330434E4b6af75Ab177E9d02`](https://testnet.bscscan.com/address/0x496809cd43F151f8330434E4b6af75Ab177E9d02) |
| wSBD (SteemVM Steem Backed Dollars) | [`0x5ca8486347Ad781Ef300D7bC5E1b43E79bfCb306`](https://testnet.bscscan.com/address/0x5ca8486347Ad781Ef300D7bC5E1b43E79bfCb306) |
| wSHERPA (SteemVM Sherpa) | [`0x8bC2A65Bb263f419ad2896748a7b2ca687Ff6c1E`](https://testnet.bscscan.com/address/0x8bC2A65Bb263f419ad2896748a7b2ca687Ff6c1E) |

This `BridgeMinter` replaced [`0x8cC3E3dcc17eF1d5C2bc3eC296C9Bca8dCc4d882`](https://testnet.bscscan.com/address/0x8cC3E3dcc17eF1d5C2bc3eC296C9Bca8dCc4d882)
in a contract replacement test. The vault and tokens stayed the same. The `BridgeMinter` on Sepolia below happens to have the same address, but it's an older contract
on another chain.

**Retired:** the deployment of 23 December, without the fixes (`BridgeMinter` [`0x97444BcAec0cb3dB78827b810b802CBB38398740`](https://testnet.bscscan.com/address/0x97444BcAec0cb3dB78827b810b802CBB38398740)).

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
