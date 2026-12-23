import json
d=json.load(open('/r/solc-list.json'))
print([(b['longVersion'],b['sha256']) for b in d['builds'] if b['version']=='0.8.28'],'latest',d['latestRelease'])
v=json.load(open('/r/solidity-bugs-by-version.json'));b={x['name']:x for x in json.load(open('/r/solidity-bugs.json'))}
print(v['0.8.28'])
for n in v['0.8.28']['bugs']:
    x=b[n]; print('\n##',n,x.get('introduced'),x.get('fixed'),x.get('severity'),x.get('conditions')); print(x['description'])
