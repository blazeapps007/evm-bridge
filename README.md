# SteemVM bridge contracts

Smart contracts for the bridge between [SteemVM](https://github.com/blazeapps007/SteemVirtualMachine-EVM) (EVM chain ID 81630)
and BNB Chain (56). SteemVM's validators sign every transfer, with weights that follow their stake.

**On mainnet since 27 December 2026, closed until the validators open it.** Addresses: [DEPLOYMENTS.md](DEPLOYMENTS.md).

**No independent audit.** The [second internal audit](audits/2026-12-24-internal/README.md) (24 December 2026, run by AI, not independent) found no way to steal funds, but 5 High and 13 Medium problems,
most of them about the bridge being stopped or its alarm failing. **[All High and all but one of the Medium ones are fixed](audits/2026-12-24-internal/FIXES.md)**, and nobody independent has checked the fixes. The High findings of the [first audit](audits/2026-12-23-internal/README.md) are [fixed](audits/2026-12-23-internal/FIXES.md).

The launch was [rehearsed on 26 December 2026](Final_reharsal_report.md) with a copy of SteemVM mainnet and a local BNB chain. A [second rehearsal](Launch_rehearsal_report.md) on 27 December covers the shorter launch, where validators only update their oracle.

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
| `BridgeProxy` | Both | The fixed address in front of each contract above, except `WrappedToken` |

A **messenger** is a validator that carries signed messages from SteemVM to BNB Chain. The first audit report still calls it a relayer.

## Fees

Coming from BNB Chain is free. Going there costs:

- **Bridge fee:** 0.10% of the amount, in the same token. 25% goes to the treasury, 25% to the validators by weight, 50% to the messenger that delivers.
- **Messenger fee:** the gas on BNB Chain plus 10%, paid in STEEM in the same transaction. Validators report the cost, and the middle report counts.

A transfer to BNB Chain must be worth at least **$5**, at the prices SteemVM's validators vote on. Messengers pay for validator set updates and settings themselves.

## Validators

The validators BNB Chain trusts follow the stake on SteemVM. How a new set gets there depends on the weight that signed it:

| Signed by | Takes effect after | Can a pause stop it? |
|---|---|---|
| 90% | 6 hours | No. So a thief can't keep out the owners' new keys |
| 75% | 6 hours | Yes |
| Two thirds | 28 days | Yes. This is the way out if more than a quarter of the weight is gone for good |

So two thirds of the weight can take over the BNB side, but everyone can see it coming for 28 days.

## Upgrades

Validators can replace a contract's code by vote. Its address, funds and open transfers stay.

- It takes 75% of the weight and a wait of 48 hours. There is no admin key.
- A pause (67%) cancels every upgrade that waits.
- Every contract has a release number (`bridgeRelease()`), and only the next one is accepted. So no release can be skipped, and an old one can't come back.
- Before `BridgeMinter` hands over to new code, it checks that this still knows the validators and accepts their signatures.
- Oracles vote only for code whose hash is in their own release.
- Storage may only grow at the end. `./check-storage.sh` compares it with the last release, and demands a new release number for changed code.
- wSTEEM and the other tokens can't be upgraded.

The [second audit](audits/2026-12-24-internal/reviews/3-upgrades.md) covers the upgrades. It wasn't independent.

## The first tokens

STEEM, SBD and SHERPA from SteemVM are wSTEEM, wSBD and wSHERPA on BNB Chain. USDC and WBNB from BNB Chain are bnb.USDC and wBNB on SteemVM: a chain's own coin gets a w, other tokens the chain's short form. Validators list more by vote.

## Opening a new bridge

A new bridge starts paused, with a snapshot of the validators' stake as its first validator set. The oracle release contains the hub's address and the transactions that created the contracts. Each validator's oracle compares every contract with the released code, and votes to open the bridge if all of it is right: 90% of the weight opens it at once, 75% after 48 hours. `steem-oracle-go bridge verify-deployment` shows the same check.

## No maximum

There is no cap and no daily limit at the start, though validators can vote for one. Until they do, whoever steals the keys of validators with 75% of the
weight can mint or release any amount until the other oracles pause the bridge. In tests that took 28 to 42 seconds.

[HOW_IT_WORKS.md](HOW_IT_WORKS.md) explains every contract, who may call what, and what happens when something goes wrong. The full design, oracles included, is in `docs/evm-bridge/SPEC.md` in the SteemVM repository.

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
./check-storage.sh   # after a build: an upgrade would keep the storage intact
./export-abi.sh      # after any change: updates the ABIs and code hashes in oracle/evmbridge of the SteemVM repository
```

`testnet/testnet.sh` runs a five-validator test network and bridges it to a local chain, Sepolia or BNB testnet.

## Changing the contracts

Commit and push here first. Then, in the SteemVM repository, commit the new submodule version together with any changed ABIs or vectors.

## License

MIT, see [LICENSE](LICENSE).
