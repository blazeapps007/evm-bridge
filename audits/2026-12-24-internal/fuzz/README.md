# Stateful fuzzing of the upgradable bridge

> **Adapted to the [fixed](../FIXES.md) contracts on 25 December 2026.** The audit's own runs used [the version before](https://github.com/blazeapps007/evm-bridge/tree/9b19a92/audits/2026-12-24-internal/fuzz), on the code of `5e6043c`.
> The bridge now starts paused, code has release numbers, and there are rules and planted bugs for the fixes that added new behaviour, among them validator sets signed by two thirds or by 90%. Result: [`raw/fuzz-fixed-code.txt`](../raw/fuzz-fixed-code.txt).

One harness for Echidna, Medusa and Foundry. It deploys both sides in one EVM, every contract behind the real `BridgeProxy`, with mocks for the
staking precompile (`0x…0800`) and the prices (`0x…0902`), four tokens (STEEM, SBD, SHERPA, and USDT with 6 decimals, whose home is BNB) and five
validators with known keys (up to eight later). The fuzzer calls the steps that users, validators and messengers take, in any order, with part of
the validators taking part, plus steps of badly behaving ones.

| File | |
|---|---|
| `src/World.sol` | Deployment, the model the contracts are compared with, the 24 rules, and the checks after every action |
| `src/Steps.sol` | One checked function per real step |
| `src/Live.sol` | The liveness runs |
| `src/BridgeFuzz.sol` | The 48 actions the fuzzer calls, and the properties |
| `src/BridgeFuzzReach.sol` | Claims that each important step never succeeds. Every claim must fail, which shows the fuzzer gets deep |
| `src/V2.sol`, `src/Mocks.sol` | A next version of all nine contracts with one more variable; tokens, precompiles and hostile recipients |
| `mutants/` | 38 injected bugs, to show that the properties catch bugs |
| `test/` | `Smoke`: every step and procedure works. `Stats`: random runs that count successful steps. `Long`: Foundry's own fuzzer |

## Running it

You need a container with forge, crytic-compile, `echidna` 2.4.0, `medusa` 1.5.1 and solc 0.8.28; [`Dockerfile.tools`](../../2026-12-23-internal/scripts/Dockerfile.tools)
makes one. From this folder, after `./install-deps.sh` in the root of the repository:

    ./prepare.sh                                   # copy the contracts to src/gen and build once (4 to 12 minutes, via_ir)
    ./run.sh medusa  BridgeFuzz 2700               # seconds
    ./run.sh echidna BridgeFuzz 2700
    ./run.sh echidna BridgeFuzzReach 600           # every claim should fail
    ./mutants.sh medusa 400                        # every injected bug
    ./replay.sh corpus/medusa-BridgeFuzz/log.txt   # a failing sequence once more in Foundry: which rule broke, at which step
    SEED=1234 CALLS=50000 ./run.sh echidna         # Echidna takes a seed only with a number of calls

Foundry needs its own output folder, or it would overwrite the build that the fuzzers read:

    export FOUNDRY_OUT=out-test FOUNDRY_CACHE_PATH=cache-test FOUNDRY_VIA_IR=false FOUNDRY_OPTIMIZER=false
    forge test --match-contract SmokeTest -vv
    FOUNDRY_INVARIANT_RUNS=300 FOUNDRY_INVARIANT_DEPTH=300 forge test --match-contract LongTest --fuzz-seed 1 -vv
    RUNS=60 STEPS=200 SEED=1 forge test --match-contract StatsTest -vv

Corpus, coverage and logs go to `corpus/`, or `$CORPUS_DIR`.

## What is checked

After every action: wrapped tokens plus transfers on their way equal what is locked; balances cover locked, fees and unclaimed STEEM; the fee books
add up; nothing is delivered or paid twice; caps, daily limits (own rolling window) and the minimum hold; weights sum to 10000 with sorted, unique
signers; both sides have the same validator set or one update between them. For every step that succeeds, the harness checks from its own records
that it was allowed: weight, waits, pauses, order, caller. Votes, upgrades and strangers' calls are compared with a fingerprint of all readable
state before and after.

**Liveness** (`live(what, pick, keep, few)`): from the state the fuzzer reached, validators do a whole procedure: pause, unpause, change the
validator set, upgrade the hub, upgrade the minter, deliver an open transfer, pay out an open return, become a messenger. They are everybody, or
(`few`) the smallest group that keeps 75% in the set of both sides, and the others then do nothing. For a validator set, two thirds are sometimes enough: the others are
jailed, and the rest replaces the set after 28 days. They may first do what oracles do by
themselves, vote to raise a limit that is in the way, and wait. If a step is refused, the property of that procedure fails with the number of the
step. The whole run may take 45 days at most; the longest seen before that slow way existed was 5 days. Afterwards the state is restored, or kept if `keep` is set.

## How the obstacles were solved

- **Two chains in one EVM.** Echidna (hevm) has no cheatcode for the chain ID. `prepare.sh` copies the contracts to `src/gen` and replaces
  `block.chainid` by `uint256(56)` in `BridgeMinter.sol` (three places). It also makes `isMainnet()` true, so that the waits are those of the main chains. Those are
  the only differences. What the fuzzers find is confirmed by a
  Foundry test on the unchanged contracts (`test/audit/Fuzz.t.sol`).
- **Time.** Fuzzers disagree on how `warp` survives a transaction, so the harness keeps its own clock and sets it before every action. BNB's clock is
  up to 90 seconds ahead or behind.
- **Speed.** One combined property (`all_properties_hold`) is several times faster than 24. `replay.sh` names the broken rule; `EACH=1` tests them
  one by one.
- **Size and gas.** The harness contains every contract, far more than 24 KB, and one action can be a whole procedure: size checks are off, the
  limit is 3 billion gas per call.
- **Medusa** didn't keep code placed with `etch` during construction, so its configuration deploys the mocks (`predeployedContracts`).
- **Signatures.** Echidna's `sign` may return a high `s`, which the bridge refuses; the harness normalises it.

## What it can't show

Two real chains, their nodes, RPCs and the Go oracle; gas costs on them; the real precompiles; signatures over a wrong domain (covered by the unit
tests); and anything that needs longer sequences than the runs had.
