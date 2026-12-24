#!/usr/bin/env bash
# Semgrep with every Decurity rule for Solidity (security, performance and best practices). Image audit2-tools.
R=/repo/contracts/evm-bridge/audits/2026-12-24-internal/raw
rm -rf /sg && mkdir -p /sg && cp -r /repo/contracts/evm-bridge/src /sg/ && cd /sg
git -C /opt/decurity rev-parse HEAD > $R/semgrep-rules-commit.txt
timeout 900 /opt/semgrep/bin/semgrep scan --metrics=off --disable-version-check --config /opt/decurity/solidity --json --output $R/semgrep.json src > $R/semgrep-run.txt 2>&1
echo "exit $?" >> $R/semgrep-run.txt
python3 - <<'P'
import json
R='/repo/contracts/evm-bridge/audits/2026-12-24-internal/raw/'
d=json.load(open(R+'semgrep.json')); o=open(R+'semgrep.txt','w')
from collections import Counter
c=Counter((r['check_id'].split('.')[-1],r['extra']['severity']) for r in d['results'])
print(len(d['results']),'results,',len(d['errors']),'errors',file=o)
for k,v in c.most_common(): print(v,*k,file=o)
for e in d['errors'][:20]: print('ERROR',e.get('message','')[:200].replace('\n',' '),file=o)
for r in sorted(d['results'],key=lambda r:(r['check_id'],r['path'],r['start']['line'])): print(r['check_id'].split('.')[-1],r['path'],r['start']['line'],open('/sg/'+r['path']).read().split('\n')[r['start']['line']-1].strip()[:120],sep=' | ',file=o)
P
