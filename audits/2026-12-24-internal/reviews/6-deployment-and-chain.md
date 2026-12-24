# Second audit: deployments, builds, supply chain, gas and the chain below

Source: the contracts and the Go oracle of branch `release/v0.0.9a`, unchanged. Date: 24 December 2026.

**Result.** What runs on BNB testnet is exactly this source, and the build is reproducible. The serious problems are where the contracts meet
SteemVM's staking precompile: an outsider with little money can stop all validator set updates.

| ID | Severity | Who | Title |
|---|---|---|---|
| R-1 | High | Anyone, with about 20 STEEM, which they get back | Once 20 members of the set have left, no set update can start |
| R-2 | Medium | Anyone, with about 90 STEEM, which they get back | With about 90 to 100 members, a set update no longer fits in one transaction |
| R-3 | Medium | Anyone, with patience | About 1,300 unbonded validators with long descriptions do the same |
| R-4 | Low | Anyone | The $5 minimum can be switched off for one's own transfer |
| R-5 | Low | Anyone | STEEM returned to a module account is never paid, and each attempt costs the validators gas |
| R-6 | Low | The deployer | Transfers open before BNB's side exists, and no program checks what was deployed there |
| R-7 | Low | – | The deployment tool saves nothing until the end and can't deploy to mainnet |
| R-8 | Info | – | Pins that aren't checked, and releases without a checksum |
| R-9 | Info | – | The mocks hide everything above |

No finding lets an outsider take funds.

The Go tests run the compiled contracts on the real SteemVM app, with the real staking, price and SBD precompiles. They are in
`oracle/go/evmbridge/audit2_runtime/audit2_runtime_test.go`, in a package of their own because `app` and `vectors_test.go` both define the flag
`update`. They need the compiled contracts (`forge.sh build`, or `EVM_BRIDGE_OUT`). This copy lacks the package `steemvm/docs`, which `app` needs,
so a two-line stand-in, `docs/docs.go`, was added. Leave that file out when the tests move to the main repository.

---

## Findings

### R-1 High: once 20 members of the set have left, no set update can start

**Who:** anyone. **Where:** `contracts/evm-bridge/src/SvmBridgeSets.sol:175-192` (`stakesNow`), used by `propose` and `updateNeeded`.

cosmos/evm allows 20 precompile calls per transaction (`x/vm/types`, `MaxPrecompileCalls`); the 21st reverts. `stakesNow` makes one call for the
bonded validators, then one more for every member of the active set that isn't bonded any more. With 20 such members `startSetUpdate` always reverts.
The members stay in the set until an update removes them, and no update can start, so this doesn't end by itself.

**Scenario.**
1. An outsider creates 20 validators with 1 STEEM each. 13 of 100 places are used on mainnet, so all are bonded at once. The identity check needs an
   active Steem name link only when a validator is created or changes its name. By reading `msg_server_confirm_name.go:39-70`, one Steem account can
   be linked to a new address again and again, so one account may be enough.
2. The next automatic set update takes them in, with the smallest weight each. They need no bridge key and no node.
3. They unbond, or are jailed because they run no node.
4. From then on, `startSetUpdate` fails for everyone.

**Effect.** Weights no longer follow stake. New validators can't join and those who left keep their weight. Above all, **stolen or lost bridge keys can't be
replaced any more**. Transfers go on. The way out is a vote for new code of `SvmBridgeSets` (75%, 48 hours, and a new release), or an
upgrade by the chain itself. If enough old members have gone, the 75% may be out of reach. It takes no funds by itself, which is an argument for Medium. It is High here because it
disables a safety function, for almost nothing, and doesn't end by itself.

**Proof:** `TestAudit2SetUpdatesStopWhenTwentyMembersLeave`, passes. With 19 leavers the update works (about 1.15 million gas). With 20 it reverts with
"max calls to precompiles (20) reached", and still does 30 days later.

**Fix.** Never let the number of precompile calls depend on the set. For example, look up at most 10 missing members and count the others as gone; or read
the jailed ones with one more list call, `validators("BOND_STATUS_UNBONDING", …)`. Also consider a minimum stake for a place in the set.
Read R-2 and R-3 before choosing.

### R-2 Medium: with about 90 to 100 members, a set update no longer fits in one transaction

**Who:** anyone, with 1 STEEM for each free place. **Where:** `SvmBridgeSets.sol:186-190`, `_build`, `_store`.

The search for each old member among the new ones is quadratic, and storing a set costs a few slots per member. SteemVM allows 16,777,216 gas per
transaction (EIP-7825). Measured on the real precompiles, as the smallest gas limit that works:

| Members | `startSetUpdate` | with the longest descriptions | `start` | `reportFee` |
|---|---|---|---|---|
| 6 | 0.92 M | 0.98 M | 0.82 M (5 members) | 0.15 M |
| 13 | 1.79 M | 1.98 M | 1.64 M (12) | 0.21 M |
| 21 | 2.85 M | 3.18 M | 2.62 M (20) | 0.27 M |
| 50 | 7.67 M | 8.69 M | 6.88 M (49) | 0.50 M |
| 80 | 13.40 M | 15.55 M | 11.70 M (79) | 0.74 M |
| 90 | 16.70 M (99.5%) | too much | 14.51 M (89) | 0.82 M |
| 100 | **18.19 M (108%)** | too much | 15.63 M (99) | 0.90 M |

The figures move by about 2% from run to run, because the addresses are random. With the longest descriptions, `start` is at the limit with 89 members and over it with 99.

The first audit's L-7 knew this as a matter of growth, "test again before 70 validators". New is that an outsider can bring it about on purpose. Going
from 6 to 99 members in one step still fits (16.29 M). The next update, from 99 to 100, needs 18.90 M and fails. If the outsider's validators then leave,
R-1 takes over. Governance can also lower the number of validator places, but that pushes members out and so can cause R-1.

**Proof:** `TestAudit2SetUpdatesStopWhenAllSlotsAreTaken`, passes; the table comes from `TestAudit2HubGas`.

**Fix.** Mark the bonded ones in a mapping or sort both lists, instead of the double loop; pack signer and weight into one slot; or split the update over
several transactions. A cap on the set's size or a minimum stake (say 0.1% of the total) stops the attack at once.

### R-3 Medium: unbonded validators make set updates dearer, without limit

**Who:** anyone. **Where:** `SvmBridgeSets.sol:174-175`.

`validators("BOND_STATUS_BONDED", …)` reads **every** validator record of the chain and then filters. Records of validators that were never bonded cost gas too,
12,082 each with the longest texts. x/staking accepted a validator with 0.000000000000000001 STEEM, and nobody else can remove it.

| Unbonded validators | `startSetUpdate` with 7 members |
|---|---|
| 200 | 3.47 M |
| 800 | 10.7 M |
| 1,200 | 15.5 M (93%) |
| 1,400 | **18.0 M (107%)** |

Each needs its own name link when it's created, which validators have to attest, so this takes about 1,300 Steem transfers of at least 0.001 STEEM and
is easy to notice. That work is why it is Medium. More members means fewer extra records are needed. Unlike R-1, new contract code
doesn't help as long as it uses this call.

**Proof:** `TestAudit2UnbondedValidatorsMakeSetUpdatesDearer`, passes. It creates the validators through x/staking directly, without the name check.

**Fix.** Read the list in pages over several transactions, or let the chain serve it: the planned precompile `0x…0903` can read bonded validators by power,
which doesn't touch the others.

### R-4 Low: the $5 minimum can be switched off for one's own transfer

**Who:** anyone. **Where:** `contracts/evm-bridge/src/SvmBridgeTokens.sol:184-209`.

If the price can't be read, only the small fixed minimum counts. A contract that makes 20 precompile calls before `bridgeOut` uses up the
transaction's allowance, so the price read fails. The messenger fee is still due, so nobody carries such transfers at a loss, but the limit that
validators voted for doesn't hold.

**Proof:** `TestAudit2DollarMinimumCanBeSkipped`, passes: 1 STEEM (about $0.04) is refused after 19 calls and accepted after 20.

**Fix.** Tell "no price published" from "the call failed", and revert on the second. That can't block returns, because only transfers to BNB read the price.
Related: `listed()` makes one call per priced token, so from the 21st on it shows the fixed minimum.

### R-5 Low: STEEM returned to a module account is never paid

**Who:** anyone who returns STEEM to such an address, by mistake or on purpose. **Where:** `contracts/evm-bridge/src/SvmBridgeCustody.sol:153-159`, `281-285`.

The spec says STEEM that a recipient doesn't accept can be claimed later. For a module account the transfer succeeds inside the EVM, and cosmos/evm refuses
it only when the transaction is saved ("not allowed to receive funds"). So the whole payout fails, after a simulation that says it
works. Nothing becomes claimable, and each attempt costs the validator its gas. The oracles stop after three attempts and then try once a day. Many
such returns would cost each validator a little every day and could use up a bridge key down to the 0.1 STEEM reserve, which stops automatic payouts but not signing.

**Proof:** `TestAudit2PayoutToModuleAccountFailsAtCommit`, passes.

**Fix.** Let the oracle skip module accounts and give up after a few failures; let the website refuse them. In the contract, a payout that failed could
be booked as unclaimed by a vote.

### R-6 Low: transfers open before BNB's side exists, and no program checks it

**Who:** the deployer, by mistake or on purpose. **Where:** `SvmBridgeHub.sol:204-220` and `245-250`; `contracts/evm-bridge/tool/main.go`, `deploy` and `minter`.

The hub accepts transfers as soon as `start` has run. At that time `BridgeMinter`'s address is only a prediction from the deployer's next nonces on
BNB. One other transaction from that account, even a failed one, and nothing can ever be created there. Transfers already made stay locked until
an upgrade returns them. Also, nothing compares the code at that address with the release. `checkCode` in `oracle/go/evmbridge/upgrade.go`
does this for upgrades only. So everyone relies on people doing step 5 of SPEC §12, while the contracts already accept funds.

**Proof:** `test_audit2_transfersOpenBeforeTheOtherSideExists` in `contracts/evm-bridge/test/audit/Runtime.t.sol`, passes with the real compiler settings.

**Fix.** Start paused, so that the 75% vote to open the bridge is each validator's confirmation of the check. Let the oracle refuse to sign until both
proxies, their code, the set, the hub and the custody address on BNB match, and add an operator command that prints this comparison.

### R-7 Low: the deployment tool isn't ready for mainnet

**Where:** `contracts/evm-bridge/tool/main.go`, `testnet/testnet.sh`.

What is good: every address is worked out first and compared with the receipt. Each proxy is set up in its own creation transaction, so nobody can come
first. Receipts and the chain ID on both sides are checked. The key is never printed.

What is missing:

1. It refuses chain 81630, takes one validator's bridge key from `keys.json`, and knows only the testnets' settings.
2. `deploy.json` is written at the end. After a failure half way, the addresses exist only in the printed output. Running `deploy` again starts over with new
   addresses, which costs only gas. A failure in `minter` after its first transaction can't be repeated, because the nonce has moved; then SteemVM's side
   has to be deployed again too.
3. After 180 seconds it reports "not mined", although the transaction may still land and move the nonce.
4. It never reads back the code or the settings, and it accepts any waits, even zero.
5. The key comes from an environment variable. For mainnet, use a new account that does nothing else, with a hardware wallet if possible.
6. `testnet.sh deploy` runs `minter` again on a second run. That fails safely at the nonce check.

**Fix.** Save after every step and continue from there; check code hashes and settings at the end; refuse waits below the spec's on chain 56; print the
unsigned transactions for a hardware wallet.

### R-8 Informational: pins and releases

- `install-deps.sh` compares only the commit, not changed files (already I-14), and `OZ_COMMIT`, `FS_COMMIT` and `FOUNDRY_IMAGE` in the environment replace
  the pins silently.
- The Foundry image is pinned by digest. `golang:1.26.11-trixie`, `debian:trixie-slim` and the node image are pinned by tag only.
- Both library tags are unsigned, so the pinned commits are what protects you. Keep them.
- `code.json` covers the nine upgradable contracts, but not `BridgeProxy` and `WrappedToken`. Their hash changes with their constructor values, so publish the
  code with those places zeroed.
- An equal code hash doesn't show that the constructor ran, which is what locks the bare code. The tool's `code … test` skips it. An unlocked bare
  contract endangers nothing found here, but check it anyway (step 5 below).
- Oracle releases: the only compose file in this copy builds from the source on the validator's machine. There is no signature or checksum to compare.
  `.github` and the main compose file aren't in this copy, so the real release process wasn't checked. Publish image digests and signed tags,
  because `code.json` is only as trustworthy as the oracle that carries it.
- `govulncheck` 1.11.0, database of 16 December 2026. In the bridge package four entries are reachable. Three are in Go's `net/http` (GO-2026-7052, 7051, 7049:
  too much CPU use, and connection reuse through an HTTPS proxy); Go 1.26.12 fixes them. The fourth, GO-2026-5932, only says that `openpgp`, which the
  Cosmos client pulls in, is unmaintained. None gives access to keys. For the whole oracle and the tool the scan only went down to packages, because the full one needed too
  much memory: 19 entries, among them `pion/dtls`, `pion/stun` and `go-jose`, all from the chain's own dependencies. GO-2025-3684 lists every version of cosmos/evm, but its
  [advisory](https://github.com/advisories/GHSA-mjfq-3qr2-6g84) names only 0.1.0. Build the release with Go 1.26.12 and `golang.org/x/net` 0.64.0.

### R-9 Informational: where the mocks differ from the real chain

| Real chain | Mocks in `test/Base.t.sol` |
|---|---|
| 20 precompile calls per transaction | No limit (R-1, R-4) |
| Gas for every validator record, also unbonded ones | Cheap storage reads (R-2, R-3) |
| Module accounts are refused at the end of the transaction | Any address accepts STEEM (R-5) |
| `validator` reverts for the zero address | Returns an empty record |
| `validators` uses the status and page it's given | Ignores both |
| SBD is the precompile `0x…0901` | A normal ERC-20 |

**Fix.** Run the Go tests of this audit in CI next to the Foundry tests.

---

## Checked, no problem found

**1. What runs on BNB testnet** (chain 97, block 150,361,305, read-only calls)

- Both proxies equal `BridgeProxy`, apart from the constructor values: `BridgeMinter`'s proxy may replace its own code and the vault's; no gov address on
  BNB; the part names are `minter` and `vault`. The creation transactions hold the same bytecode, with the settings inside.
- `BridgeMinter`'s two code addresses, `0xFc3e1743B7341bBfe41ef25661227c82cbeB2359` (first) and `0x16E41728255278E0874AA4a350d0159a580bde3C` (now), and
  the vault's, `0x279C916b9dD6e80c98D7221968bc446c5fEd3568` (first) and `0x50D65934f88f315F92eaEd78201cC8B6eCcb5E77` (now), equal the source byte for byte.
  The event history since creation shows no other code in use. The upgrade queued in the takeover drill pointed to the first copy and was deleted by the pause.
- The three wrapped tokens equal the source. Their eight constructor values are the name, version, chain ID, own address, their hashes and 18 decimals. Only
  `BridgeMinter` can mint.
- All four bare contracts are locked against setup, and both proxies are set up.
- State: waits of 300, 300, 600 and 300 seconds as in `testnet/bsctest.json`; no caps or daily limits; minimums as configured; not paused; nothing waiting;
  set number 2 after a stake change; two messengers. The one token not in the configuration, "TLONG", was listed by a vote in the tests that `DEPLOYMENTS.md` describes.
- The deployer has no right in any contract and isn't a messenger. Its four creation nonces match the predicted addresses.

**2. Reproducible build.** Four builds in fresh containers, two in the same folder, one under another path and one of `src` alone, gave the same bytes for all
11 contracts. All nine hashes in `code.json` and all 11 ABIs match. Different line endings change nothing, because the metadata hash is off. What
would change the hash without a source change: another compiler version, `optimizer_runs`, `via_ir`, `evm_version` or metadata settings, also through
`FOUNDRY_*` variables or another image; another OpenZeppelin version; other remappings that pick another file.

**4. Supply chain.** The pinned commits equal the official tags v5.7.0 and v1.11.0, and the files equal the official ones apart from line endings. The
compiler used has the SHA-256 from Solidity's official list (`9a0fb7e0…6f25`). The only keys in this copy are published test vectors.

**5. BNB gas.** Real transactions on anvil, equal weights, so with the most signatures:

| Members | `deliver` | `updateValidatorSet` | `pause` | `queueUpgrade` | `applyUpgrade` |
|---|---|---|---|---|---|
| 5 | 298,816 | 157,085 | 169,471 | 217,419 | 45,352 |
| 13 | 343,747 | 220,156 | 208,224 | 262,373 | 45,352 |
| 21 | 388,699 | 283,265 | 253,139 | 307,303 | 45,352 |
| 50 | 552,633 | 512,941 | 398,468 | 471,202 | 45,352 |
| 100 | 830,308 | 905,959 | 651,341 | 748,832 | 45,352 |

Highest of the runs with the rules `cancun`, `prague` and `osaka`; they differ by fewer than 150 gas. The script is `contracts/evm-bridge/test/audit/RuntimeGas.s.sol`.


- At 100 members, the most SteemVM allows, the dearest function, `updateValidatorSet`, uses 5.4% of the 16,777,216 gas that
  [BNB Chain allows per transaction](https://docs.bnbchain.org/announce/mendel-bsc/). `updateValidatorSet` grows by about 7,900 gas per member and would reach the limit
  at about 2,100. Its data of 23 KB is far below the 128 KB that nodes accept.
- `fees.go` estimates 830,000 for a delivery with 100 members and 75 signatures; the real one used 830,308. The 10% on top covers this. Only the very first
  delivery of a token costs more (71,000).
- `pauseGas` (1,500,000) is more than twice what a pause needs with 100 members.
- The block limit read on testnet was 100,587,170. For mainnet, [press reports](https://en.cryptonomist.ch/2026/09/14/bnb-smart-chain-upgrade/) say it is rising from about 55 to 70 million; not confirmed officially.
- Hub: signing or passing a pause needs at most 0.31 M with a few large signers, whatever the size of the set.

**6. Interfaces.** Field order, 18 decimals, addresses as mixed-case hex text, status values and the page size of 500 are what `SvmBridgeSets` expects. An unknown
validator comes back empty, with status 0. The old unbonding height of a validator that bonded again does no harm. Prices have 18
decimals, unknown pairs give zeros, times are in seconds, and the cost is far below `PRICE_GAS`. Giving the call too little gas to make it fail didn't look possible.

---

## Checklist: verifying a mainnet deployment as an outsider

You need Docker, the release tag, and one RPC address of your own for each chain (56 and 81630), better two from different providers.

**Before anyone sends funds**

1. **Source.** Check out the exact release tag in a new folder. Compare its commit with the one announced in two different places. Unset `OZ_COMMIT`, `FS_COMMIT`
   and every `FOUNDRY_*` variable.
2. **Build.** Run `install-deps.sh`, check `git -C lib/<name> status --porcelain` is empty for both libraries, then `forge.sh build`. Run `export-abi.sh`; `git diff`
   must show no change in `oracle/evmbridge/abi` and `code.json`.
3. **Chains.** `eth_chainId` must give 0x38 and 0x13ede.
4. **Proxies (nine: seven on SteemVM, two on BNB).** For each:
   - `eth_getCode` equals `deployedBytecode` of `BridgeProxy`, except at the places listed in `immutableReferences`. There, in order: who may replace the code, the gov
     address, and the part name as text.
   - Who may replace it: on SteemVM the hub (for the hub: itself), on BNB `BridgeMinter`'s proxy, also for the vault.
   - The gov address: `0x7b5Fe22B5446f7C62Ea27B8BD71CeF94e03f3dF2` on SteemVM, zero on BNB. `mayUpgrade(<deployer>)` must be false everywhere.
5. **Code behind them.** Read storage slot `0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc`, also call `currentCode()`; they must agree. SHA-256 of `eth_getCode`
   there must equal `code.json`. The slot `0xf0c57e16840df040f15088dc2f81fe391c3923bec73e23a9662efc9c229c6a00` must be 2^64-1 in the bare code and 1 in the proxy.
6. **History.** The transactions that created the proxies must hold your `BridgeProxy` bytecode, followed by the settings. Look for `Upgraded` events: exactly one per proxy.
7. **Links.** The hub names custody, sets, rpcs, tokens, fee book and votes, and each names the hub. `hub.minter()` and `tokens.remoteVault()` are the BNB proxies.
   `BridgeMinter` names the vault, the hub, the custody contract and 81630; the vault's `controller()` is `BridgeMinter`.
8. **Waits.** On BNB `raiseDelay`, `unpauseDelay` and `upgradeDelay` are 172800 and `setDelay` is 21600. On SteemVM: 48 hours for raises, unpausing and upgrades, `setInterval`
   86400, `jailGraceBlocks` 14400.
9. **Validator set.** `setHash()` on BNB equals `activeHash()` on SteemVM. Read that set with `getSet`: weights sum to 10000, and each weight follows the validator's
   stake. Ask validators you know whether the bridge key listed for them is theirs. The key and the operator key should be on different machines.
10. **Tokens.** The list is the same on both chains: number, home chain, address, decimals, cap, daily limit, minimum. On BNB each wrapped token sits where
    `wrappedAt(<number>)` says, its code equals `WrappedToken` outside the constructor values, `minter()` is `BridgeMinter`, and the total supply is 0.
11. **Money.** The treasury address, 0.10% bridge fee, $5 minimum, price names and rates are as announced. Nothing is locked or minted yet.
12. **Messengers.** `messengers()` on BNB is empty or holds only operator addresses of bonded validators.
13. **RPC list.** At least three providers that belong to different companies.
14. **The deployer.** Its transactions on both chains are only the creations. It appears in no list above.

**After the first transfer**

15. Send a small amount out and back. Locked funds on SteemVM equal the wrapped supply plus what is on its way.
16. Watch these events: `Upgraded`, `UpgradeQueued`, `ValidatorSetQueued`, `SettingApplied`, `Paused`. Repeat steps 5, 8 and 9 after each.

## Not checked

- SteemVM's side of the testnet deployment runs on a private network, so its bytecode, settings and code history are unverified.
- Anything on BNB mainnet; whether BNB Chain uses EIP-7623's price for data. The measurements for `prague` and `osaka` include it, and it makes no difference.
- The release process (`.github`, main compose file, published images), because it isn't in this copy.
- Linking one Steem account to many addresses (R-1, R-3) was read in the code, not run. In the tests, validators are created through x/staking without the name check.
- Hub gas with 75 equal signers for one vote. The table uses a few large ones.
- The Python and JavaScript clients. Anvil isn't BNB Chain's own node software.
- One command was refused by a permission check: a clean-up (`rm -rf out cache`) inside a container. It wasn't needed, because the copy had no build output.
