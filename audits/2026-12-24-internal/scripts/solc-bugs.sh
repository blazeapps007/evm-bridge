# The official list of known bugs, for 0.8.28: https://github.com/ethereum/solidity/blob/develop/docs/bugs.json
mkdir -p /r && cd /r && U=https://raw.githubusercontent.com/ethereum/solidity/develop/docs
curl -fsS $U/bugs.json -o b.json; curl -fsS $U/bugs_by_version.json -o v.json; curl -fsS https://binaries.soliditylang.org/linux-amd64/list.json -o l.json
python3 - <<'P'
import json
d=json.load(open('/r/l.json')); v=json.load(open('/r/v.json')); b={x['name']:x for x in json.load(open('/r/b.json'))}
print('latest release', d['latestRelease']); print([(x['longVersion'],x['sha256']) for x in d['builds'] if x['version'] in ('0.8.28',d['latestRelease'])])
for k in sorted((k for k in v if k.startswith('0.8.') or k.startswith('0.9')), key=lambda k:[int(p) for p in k.split('.')])[-14:]: print(k, v[k]['released'], v[k]['bugs'])
for n in v['0.8.28']['bugs']:
    x=b[n]; print('\n##',n,'introduced',x.get('introduced'),'fixed',x.get('fixed'),'severity',x.get('severity'),'conditions',x.get('conditions')); print(x['summary']); print(x['description'])
P
