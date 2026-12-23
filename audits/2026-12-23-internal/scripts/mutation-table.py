"""raw/mutation-survivors.md: each mutant the 89 existing tests missed, with its verdict."""
import json
from collections import Counter
D='/repo/audit/raw/'
def load(f):
    R=[json.loads(l) for l in open(D+f)]
    for m in R:
        if m['status']=='error' and any(x in m.get('out','') for x in ('[FAIL','failing test')): m['status']='killed'
    return R
base=load('mutation-results.jsonl'); later={}
for f in ('mutation-results-new-tests.jsonl','mutation-results-3.jsonl','mutation-results-4.jsonl'):
    for m in load(f):
        if m['id'] not in later or m['status']=='killed': later[m['id']]=m
E='Equivalent'; G='Second protection'; M='Mock can\'t show it'
V={15:(E,'asset 4294967295 is never listed, so the call is refused either way'),39:(E,'an empty page either way'),40:(E,'both sides are equal then'),68:(E,'writes the same value'),
427:(E,'an equal number was applied before, which the line above refuses'),513:(E,'an equal number was carried before; `a.carried` skips it'),516:(E,'both sides are equal then'),
536:(E,'openNonce and lastNonce are both zero or both set when the status is None'),595:(E,'still refused, by the number check or as BadAction'),
598:(E,'an unpause vote can only exist while paused, and only one can pass'),605:(E,'_confirm checks it again; only an empty list gets past, with no effect'),606:(E,'same as 605'),608:(E,'same as 605'),623:(E,'each caller checks it first'),
782:(E,'the extra entry is empty and never matches'),831:(E,'both sides are equal then'),841:(E,'the extra entry is empty and never matches'),844:(E,'height 0 is older than the grace period on a running chain'),
851:(E,'every signer is found before the end'),857:(E,'the difference is 0 either way'),930:(E,'the check for `jailed` skips bonded validators too; costs more gas'),1088:(E,'signers are unique'),
1109:(E,'an empty list has total stake 0, refused further down'),1110:(E,'dividing by zero reverts instead; stakes are never 0'),
947:(M,'the mock ignores paging'),948:(M,'the mock ignores paging'),956:(M,'the mock ignores paging')}
for i in (171,174): V[i]=(G,'state is written first and the vault has its own guard')
for i in (284,286): V[i]=(G,'only the minter can call, and it has its own guard')
for i in (641,644,647,664): V[i]=(G,'custody has its own guard and state is written first')
out=['| ID | Where | Change | Verdict | Killed by, or reason |','|---|---|---|---|---|']; c=Counter(); left=Counter(); esc=lambda s:' '.join(s.split()).replace('|','\\|')
for m in sorted(base,key=lambda m:(m['file'],m['line'],m['id'])):
    if m['status']!='survived': continue
    l=later[m['id']]
    if l['status']=='killed': v,why='Missing test','`'+'`, `'.join(x for x in l['by'][:1])+'`' if l['by'] else 'new tests'; assert m['id'] not in V,m['id']
    else: v,why=V.pop(m['id']); left[m['file']]+=1
    c[v]+=1; old=esc(m['old'])[:70]; out.append(f"| {m['id']} | {m['file']}:{m['line']} | `{old}` to `{esc(m['new']) or '(removed)'}` | {v} | {why} |")
assert not V,V
open(D+'mutation-survivors.md','w').write('\n'.join(out)+'\n'); print(c)
t=Counter(); k=Counter()
for m in base:
    if m['status']!='stillborn': t[m['file']]+=1; k[m['file']]+=m['status']=='killed'
for f in t: print(f"| {f} | {t[f]} | {k[f]} ({100*k[f]/t[f]:.0f}%) | {t[f]-left[f]} ({100*(t[f]-left[f])/t[f]:.0f}%) |")
T,K,L=sum(t.values()),sum(k.values()),sum(left.values()); print(T,K,100*K/T,T-L,100*(T-L)/T)
