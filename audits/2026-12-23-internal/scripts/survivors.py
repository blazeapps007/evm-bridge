import json,sys
R=[json.loads(l) for l in open('/repo/audit/raw/'+(sys.argv[1] if len(sys.argv)>1 else 'mutation-results.jsonl'))]
for m in R:
    if m['status']=='error' and any(x in m.get('out','') for x in ('[FAIL','failing test')): m['status']='killed'
from collections import Counter
print(len(R),Counter(m['status'] for m in R))
t=Counter(); k=Counter()
for m in R:
    if m['status']!='stillborn': t[m['file']]+=1; k[m['file']]+=m['status']=='killed'
for f in t: print(f"  {f:22} {k[f]:4}/{t[f]:4} killed {100*k[f]/t[f]:.0f}%")
for m in sorted(R,key=lambda m:(m['file'],m['line'])):
    if m['status'] in('survived','error'): print(m['status'][:4],m['id'],m['file'],m['line'],m['kind'],' '.join(m['old'].split())[:60],'->',m['new'],'|',m['ctx'][:110])
