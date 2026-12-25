#!/usr/bin/env bash
# Replays the shortest failing sequence of a Medusa or Echidna log in Foundry and prints which rule broke at which step.
#   ./replay.sh corpus/medusa-BridgeFuzz/log.txt
#   ./replay.sh corpus/mutant-medusa-01-double-delivery.log ../fuzz-01-double-delivery     on the planted bug's code
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
log=$(realpath "$1")
cd "${2:-$here}"
mkdir -p test
[ "$PWD" = "$here" ] || cp "$here/test/Names.sol" test/
python3 - "$log" <<'PY'
import re, sys
calls = []
for line in open(sys.argv[1], errors="replace"):
    m = re.match(r"\s*(?:(\d+)\) )?BridgeFuzz\.(\w+)(\([\w,]*\))?\(([^)]*)\)", line)
    # Each sequence in the log is shorter than the one before: keep the last.
    if "Call sequence" in line or (m and m[1] == "1"):
        calls = []
    if m:
        calls.append(f"f.{m[2]}({m[4].replace('True', 'true').replace('False', 'false')});")
body = "\n".join(f"        at({i + 1}); {c}" for i, c in enumerate(calls))
open("test/Replay.t.sol", "w").write("""// SPDX-License-Identifier: MIT
pragma solidity ^0.8.28;

import {Test, console} from "forge-std/Test.sol";
import {BridgeFuzz} from "../src/BridgeFuzz.sol";
import {Names} from "./Names.sol";

contract ReplayTest is Test {
    BridgeFuzz f;
    uint256 step;
    uint256 old;

    function at(uint256 next) internal {
        uint256 b = f.broken() & ~old;
        for (uint8 p; p < 24; ++p) {
            if (b >> p & 1 == 1) console.log(string.concat("BROKE ", Names.props()[p], " / code / at step"), f.code(p), step);
        }
        (old, step) = (old | b, next);
    }

    function test_replay() public {
        f = new BridgeFuzz();
%s
        at(0);
    }
}
""" % body)
PY
FOUNDRY_VIA_IR=false FOUNDRY_OPTIMIZER=false FOUNDRY_OUT=out-test FOUNDRY_CACHE_PATH=cache-test forge test --match-contract ReplayTest --isolate -vv | grep -E "BROKE|PASS|FAIL|rror"
