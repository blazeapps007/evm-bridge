"""Writes raw/slither-triage.md: one row for each of the 97 Slither results, with the verdict and the reason."""
import re
t=open('/repo/audit/raw/slither-checklist.md').read()+'\n\n'
det={};where={}
M96="SvmBridgeCustody.sol#L191"
for sec in re.split(r'^## ',t,flags=re.M)[1:]:
    name=sec.split('\n')[0]
    for m in re.finditer(r'ID-(\d+)\n(.*?)\n\nsrc/(\S+)',sec,re.S): det[int(m[1])]=name; where[int(m[1])]=m[3]
det.setdefault(96,"cache-array-length"); where.setdefault(96,M96)
FP,AC='False positive','Accepted'
V={0:(FP,'`from` is `msg.sender` of SvmBridgeHub.bridgeOut; only the controller can call lock'),
1:(FP,'`from` is `msg.sender` of BridgeMinter.returnTokens; only the controller can call lock'),
2:(AC,'only release and payFee reach it, both controller only; release is bounded by balance and daily limit, payFee by `fees`'),
3:(FP,'compares a hash and an enum with zero, no balance'),4:(FP,'compares a relayer status, no balance'),5:(FP,'zero stake or zero key check, no balance'),
6:(FP,'external call is the vault or token the bridge itself created, or a listed token\'s decimals(); constructor or 75% vote only'),
7:(FP,'calls custody and the wrapped token created here; listing is guarded by its caller, a validator vote'),
8:(FP,'calls custody and tokens, both fixed bridge contracts that call nothing outside; validators only'),
20:(FP,'the missing values aren\'t needed there'),21:(FP,'the missing values aren\'t needed there'),
22:(AC,'`nextKey` ignored: only the first 500 bonded validators are read. SteemVM has far fewer (I-3)'),
23:(AC,'deployment parameter; a zero start validator set or home chain address is visible at once and nothing is locked yet'),
24:(AC,'deployment parameter'),25:(AC,'deployment parameter'),26:(AC,'deployment parameter'),27:(AC,'deployment parameter'),
28:(AC,'setController can only be called by governance; zero would stop the hub until governance sets it again'),29:(AC,'deployment parameter'),
55:(FP,'reward comes after the state change that matters (`voted`, `applied`), callee is SvmBridgeSets'),
56:(AC,'the token\'s transferFrom runs before the withdrawal is written; nonReentrant; the id comes from the counter after the call'),
57:(FP,'callees are bridge contracts'),58:(FP,'callees are the vault and the token'),59:(FP,'callees are custody and the new wrapped token'),
**{i:(FP,'only the order of events; callees are bridge contracts') for i in range(60,67)},
87:(AC,'`mstore(array, n)` only shortens arrays that were allocated longer; checked by hand'),
88:(AC,'rewardPool is written once for each paid relayer in the batch'),89:(AC,'counter written in a loop the caller sizes'),
90:(AC,'style: a list of action kinds'),91:(AC,'style: a list of action kinds'),92:(AC,'style; checked by exhaustive and fuzz tests instead'),
93:(AC,'plain transfer of native STEEM; the result is checked, reentrancy guard on every path'),
94:(AC,'style'),95:(AC,'style: bytecode constants'),96:(AC,'gas only; the list grows by validator vote')}
for i in range(9,20): V[i]=(FP,'starts at zero on purpose')
loops={30:'constructor',31:'constructor',47:'constructor',44:'constructor',39:'one call for each listed token; list grows by 75% vote',40:'one call for each listed wrapped token in a migration; list grows by 75% vote',
41:'view',48:'view',33:'one staking call for each member, at most 500',38:'one staking call for each member, at most 500',43:'one staking call for each member, at most 500',49:'one staking call for each member, at most 500'}
for i in range(30,55): V[i]=(AC,loops.get(i,'batch sized by the caller, callee is a bridge contract'))
hrs='block time against a wait of hours or days; a proposer can move it by seconds'
flag='flagged because the value comes from a call that also reads the time; no time comparison of its own'
for i in range(67,87): V[i]=(AC,hrs)
for i in (67,68,70,72,73,75,80,81,82,85,86): V[i]=(FP,flag)
out=['| ID | Detector | Where | Verdict | Reason |','|---|---|---|---|---|']
for i in sorted(det): out.append(f'| {i} | {det[i]} | {where[i]} | {V[i][0]} | {V[i][1]} |')
open('/repo/audit/raw/slither-triage.md','w').write('\n'.join(out)+'\n')
from collections import Counter
print(len(det),set(range(97))-set(det),Counter(V[i][0] for i in det))
