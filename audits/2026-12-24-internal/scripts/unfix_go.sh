#!/bin/bash
# Takes one oracle fix after another out of a scratch copy and runs the tests that should notice.
# In a Go container with the repository at /repo: bash unfix_go.sh
set -u
ONLY=${1:-.}
mkdir -p /w && cp -r /repo/{app,docs,oracle,precompiles,proto,x,go.mod,go.sum,cmd} /w/ 2>/dev/null
cd /w/oracle/go/evmbridge || exit 1
try() { # name | file | perl edit | tests
  grep -qE "$ONLY" <<<"$1" || return
  cp "$2" /tmp/saved.go
  perl -0pi -e "$3" "$2"
  if cmp -s "$2" /tmp/saved.go; then echo "$1 | NOT APPLIED"; return; fi
  out=$(cd /w && timeout 300 go test ./oracle/go/evmbridge/ -run "$4" 2>&1)
  if grep -q '^FAIL' <<<"$out"; then
    f=$(grep -o -- '--- FAIL: [A-Za-z0-9_]*' <<<"$out" | sort -u | sed 's/--- FAIL: //' | paste -sd' ')
    echo "$1 | FAILED: ${f:-did not compile: $(grep -m2 '\.go:' <<<"$out")}"
  else echo "$1 | nothing failed"; fi
  cp /tmp/saved.go "$2"
}
try 'H-1 no gas ceiling for payouts' hub.go 's/h\.send\(ctx, h\.key, 0, payGas,/h.send(ctx, h.key, 250_000, maxTxGas,/' 'PayoutGas|FailedPayouts'
try 'H-1 no reserve on the bridge key' hub.go 's/if have\.Cmp\(bridgeKeyReserve\) < 0/if have.Cmp(bridgeKeyReserve) < -1/' 'PayoutGas|FailedPayouts'
try 'H-1 failed payouts are repeated' runner.go 's/r\.lost\[key\] < maxLost/true/' 'PayoutGas|FailedPayouts'
try 'H-4 no alarm for an unknown set in use' runner.go 's/if active \{\r?\n/if active && false {\n/' '.'
try 'H-4 no alarm for an unknown set that waits' runner.go 's/if queued \{\r?\n/if queued && false {\n/' '.'
try 'H-4 only messengers carry a pause' messenger.go 's/if !j\.urgent \|\| !isRevert\(err, "OnlyMessenger"\)/if true/' 'MemberCarriesAPause'
try 'M-6 no tolerance' types.go 's/WeightTolerance      = 50/WeightTolerance      = 0/' 'CheckWeights|Audit2M6'
try 'M-12 one reading is enough' decide.go 's/readings = 3/readings = 1/' 'Alarm|Suspicions'
try 'M-12 a node that is behind may accuse' runner.go 's/if r\.age > nodeNotSecure/if false/' 'Alarm'
try 'M-12 a node far behind is used' runner.go 's/if r\.age > nodeTooOld/if false/' 'StaleNode'
try 'M-13 one read per vote' hub.go 's/const size = 100/const size = 1/' 'ReadsAreBatched'
try 'L-7 no limit on gas' hub.go 's/min\(estimate\+estimate\/2\+spare, limit\)/estimate+estimate\/2+spare/' 'GasLimit'
try 'L-15 both providers must agree on a pause' messenger.go 's/\(yes < len\(got\) && !j\.urgent\)/yes < len(got)/' 'OneProvider'
try 'L-15 a pause waits for two answers' messenger.go 's/onTwoOrOne\(l\.ctx, l\.remote, j\.urgent, ask\)/onTwoOrOne(l.ctx, l.remote, false, ask)/' 'OneProvider|Audit2L15'
try 'L-15 a pause counts against the budget' messenger.go 's/free: j\.urgent/free: false/' 'OneProvider'
