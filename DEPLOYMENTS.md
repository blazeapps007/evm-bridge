# Deployed contracts

**Testnets only. There is no mainnet deployment yet**, so any "SteemVM bridge" on BNB Chain mainnet is not ours. The tokens below have
no value.

Both deployments use the contracts as of commit `b66901b` (OpenZeppelin 5.7.0), **without the [audit fixes](audits/2026-12-23-internal/FIXES.md)**. Current
contracts and oracles don't work with them. Addresses checked on 23 December 2026.

## BNB testnet (chain ID 97)

| Contract | Address |
|---|---|
| `BridgeMinter` | [`0x97444BcAec0cb3dB78827b810b802CBB38398740`](https://testnet.bscscan.com/address/0x97444BcAec0cb3dB78827b810b802CBB38398740) |
| `BridgeVault` | [`0xF51C652D3a3D6f0Ac07238567dB2AB61c042BD7c`](https://testnet.bscscan.com/address/0xF51C652D3a3D6f0Ac07238567dB2AB61c042BD7c) |
| wSTEEM (SteemVM STEEM) | [`0x2ECFd1Ab6FAAC157Cc88EA92Ef6eA5DBe4638738`](https://testnet.bscscan.com/address/0x2ECFd1Ab6FAAC157Cc88EA92Ef6eA5DBe4638738) |
| wSBD (SteemVM Steem Backed Dollars) | [`0x02B883D6Dd70CfAb4773a79d9a520fCAbDA5DDB8`](https://testnet.bscscan.com/address/0x02B883D6Dd70CfAb4773a79d9a520fCAbDA5DDB8) |
| wSHERPA (SteemVM Sherpa) | [`0x4E21dAf7f8180b3D16B081ceBC9E09f6ECBc49bF`](https://testnet.bscscan.com/address/0x4E21dAf7f8180b3D16B081ceBC9E09f6ECBc49bF) |

This `BridgeMinter` replaced [`0xa737e2afA5C8466a89401e0e7e220829e4eA42D3`](https://testnet.bscscan.com/address/0xa737e2afA5C8466a89401e0e7e220829e4eA42D3)
in a contract replacement test. The vault and tokens stayed the same.

## Ethereum Sepolia (chain ID 11155111)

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
