# Semgrep with the Decurity rules: verdicts

97 rules, 16 files, 246 results. None is a problem. `semgrep.txt` lists every result.

| Rule | Results | Verdict | Reason |
|---|---|---|---|
| missing-assignment | 81 | False positive | Every one is a line that declares a custom error, which the rule mistakes for an expression without effect |
| state-variable-read-in-a-loop | 48 | Accepted | Gas only |
| unnecessary-checked-arithmetic-in-loop | 47 | Accepted | Gas only; checked arithmetic is the safer choice here |
| use-nested-if | 40 | Accepted | Gas only |
| array-length-outside-loop | 18 | Accepted | Gas only |
| missing-array-lengths-check | 9 | False positive | SvmBridgeCustody.init runs once in the proxy's constructor: a short list of caps or limits reverts, and SvmBridgeTokens.init compares both with the token list. In SvmBridgeSets and Apportion both arrays come from `stakesNow`, which gives them one length |
| non-payable-constructor | 2 | Accepted | Gas only |
| locked-eth-in-contract | 1 | False positive | SvmBridgeCustody pays STEEM out with a call in assembly (`_send`), which the rule doesn't see |
