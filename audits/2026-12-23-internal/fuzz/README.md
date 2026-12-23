# Stateful fuzzing of the whole bridge

**This harness fits the contracts at commit `6f3e5d4`, before the [fixes](../FIXES.md).** It doesn't build with later ones.

One harness for Echidna, Medusa and Foundry. It deploys both sides in one EVM (hub, sets, RPC list, token list, custody; minter, vault, wrapped
tokens), a mock staking precompile at `0x…0800`, and five validators with known keys (up to eight later). The fuzzer calls the steps that
users, validators and relayers take, in any order, with part of the validators taking part, plus steps of badly behaving ones.

| File | |
|---|---|
| `src/World.sol` | Deployment, one function per real step, and the rules every successful step is checked against, written independently of the contracts |
| `src/BridgeFuzz.sol` | What the fuzzer calls, the liveness runs, and the 21 properties (`echidna_…`) |
| `src/BridgeFuzzKnown.sol` | The same, kept away from the problems already found. Expected result: no failure |
| `src/BridgeFuzzReach.sol` | Claims that each important step never succeeds. Expected result: every claim fails, which shows the fuzzer gets deep |
| `mutants/` | 14 injected bugs, to show that the properties catch bugs |
| `test/Smoke`, `Known`, `Codes` | Every step works; fixed sequences for the known problems; which code means what |
| `test/Stats.t.sol` | Random runs in Foundry that count successful steps |

## Running it

You need a container with forge, crytic-compile, `echidna` 2.4.0 and `medusa` 1.5.1 (and solc 0.8.28). From this folder, after `./install-deps.sh` in the root of the repository:

    ./prepare.sh                                   # copy the contracts to src/gen and build once (2 to 4 minutes, via_ir)
    ./run.sh medusa  BridgeFuzz 1500               # seconds
    ./run.sh echidna BridgeFuzz 1500
    SEED=1234 CALLS=50000 ./run.sh echidna BridgeFuzz   # Echidna takes a seed only with a number of calls
    ./run.sh medusa  BridgeFuzzKnown 1500
    ./mutants.sh medusa 300                        # every injected bug
    FOUNDRY_OUT=out-test FOUNDRY_CACHE_PATH=cache-test RUNS=700 SEED=5 KNOWN=true forge test --match-test test_stats -vv

(`forge test` needs its own output folder: it would overwrite the build that the fuzzers read.)

Corpus, coverage and logs go to `corpus/`.

## How the obstacles were solved

- **Two chains in one EVM.** Echidna (hevm) has no cheatcode for the chain ID. `prepare.sh` copies the contracts to `src/gen` and replaces
  `block.chainid` by `uint256(56)` in `BridgeMinter.sol` (two places). That is the only difference; every problem found is confirmed
  by a Foundry test on the unchanged contracts ([`test/audit/FuzzFindings.t.sol`](https://github.com/blazeapps007/evm-bridge/tree/6f3e5d4436cca4af65fbc77610ab39c62c860c23/test/audit/FuzzFindings.t.sol)).
- **Size.** The harness contains every contract, far more than 24 KB: `codeSize: 0xffffffff` (Echidna), `codeSizeCheckDisabled` (Medusa).
- **Gas.** One action can be a whole procedure (up to about 25 million): transaction limit 3 billion, block limit 12 billion.
- **via_ir.** Kept, with the contracts' own settings, so the fuzzed code is what the compiler makes for deployment. One forge build with
  `--build-info` serves all tools (`--ignore-compile`), instead of 2 minutes per start.
- **Time.** Fuzzers disagree on how `warp` survives a transaction, so the harness keeps its own clock and sets it before every action.
- **Medusa** didn't keep code placed with `etch` during construction, so its configuration deploys the staking mock (`predeployedContracts`).
- **Signatures.** Echidna's `sign` may return a high `s`, which the bridge refuses; the harness normalises it.

## Liveness

`live(what, pick, keep)` starts from the state the fuzzer has reached and lets validators with 100% of the weight do a whole procedure:
pause; unpause; change the validator set; deliver an open transfer; pay out an open return; migrate; add a relayer. It first does what
oracles do by themselves (confirm what BNB already did), may vote to raise a limit that is in the way, and may wait a fixed number of times
(48 hours for a raise or an unpause, 25 hours for the daily limit, 7 days for a migration). If any step is refused, the property for that
procedure fails with the number of the step. Afterwards the state is restored, or kept if `keep` is set.
