# SteemVM bridge contracts

Smart contracts for the bridge between [SteemVM](https://github.com/blazeapps007/SteemVirtualMachine-EVM) (EVM chain ID 81630)
and BNB Chain (56). SteemVM's validators sign every transfer, with weights that follow their stake.

**Not ready for mainnet.** An [internal audit](audits/2026-12-23-internal/README.md) (23 December 2026, run by AI, not independent) found 4 High and 14
Medium problems. All 4 High and 12 Medium ones are [fixed](audits/2026-12-23-internal/FIXES.md); nobody independent has checked that yet. So far the bridge has run on testnets only. Addresses: [DEPLOYMENTS.md](DEPLOYMENTS.md).

| Contract | Chain | Job |
|---|---|---|
| `SvmBridgeCustody` | SteemVM | Holds the locked tokens and the fees |
| `SvmBridgeHub` | SteemVM | Transfers, confirmations, signatures and messengers |
| `SvmBridgeVotes` | SteemVM | Proposals, and which votes still count |
| `SvmBridgeTokens` | SteemVM | The list of tokens validators have approved |
| `SvmBridgeFees` | SteemVM | What sending costs, and who is owed what |
| `SvmBridgeSets` | SteemVM | Validator keys and weights |
| `SvmBridgeRpcs` | SteemVM | The BNB Chain nodes the oracles read |
| `BridgeMinter` | BNB Chain | Checks signatures, mints and burns |
| `BridgeVault` | BNB Chain | Holds locked tokens that come from BNB Chain |
| `WrappedToken` | Both | A bridged token, such as wSTEEM |

A **messenger** is a validator that carries signed messages from SteemVM to BNB Chain. The audit report still calls it a relayer.

## Fees

Coming from BNB Chain is free. Going there costs:

- **Bridge fee:** 0.10% of the amount, in the same token. 25% goes to the treasury, 25% to the validators by weight, 50% to the messenger that delivers.
- **Messenger fee:** the gas on BNB Chain plus 10%, paid in STEEM in the same transaction. Validators report the cost, and the middle report counts.

The fee contract and these changes were written after the audit.

The full design is in `docs/evm-bridge/SPEC.md` in the SteemVM repository.

## Get the code

This repository is a submodule of the SteemVM repository, at `contracts/evm-bridge`. The tests and scripts use files from there: the
shared test vectors, the ABIs and the Go oracle. So clone that one:

```sh
git clone https://github.com/blazeapps007/SteemVirtualMachine-EVM.git
cd SteemVirtualMachine-EVM
git submodule update --init
cd contracts/evm-bridge
```

If the folder is missing, switch to the branch that has the bridge first.

## Build and test

You need Docker. Foundry runs in a pinned image.

```sh
./install-deps.sh    # OpenZeppelin and forge-std, at pinned commits
./forge.sh test
./export-abi.sh      # after an ABI change: updates oracle/evmbridge/abi in the SteemVM repository
```

`testnet/testnet.sh` runs a five-validator test network and bridges it to a local chain, Sepolia or BNB testnet.

## Changing the contracts

Commit and push here first. Then, in the SteemVM repository, commit the new submodule version together with any changed ABIs or vectors.

## License

MIT, see [LICENSE](LICENSE).
