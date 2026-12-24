#!/usr/bin/env python3
"""Puts the raw results together: python3 survivors.py <raw folder> writes survivors.md there and prints the table."""
import collections, json, sys

D = sys.argv[1]
load = lambda n: {r['id']: r for r in map(json.loads, open(f'{D}/{n}'))}
fast, slow, new, again = (load(f'mutants-{n}.jsonl') for n in ('fast', 'slow', 'new-tests', 'new-tests-2'))
new.update(again)

WHY = {}
def why(kind, text, *ids):
    for i in ids: WHY[i] = (kind, text)
E, S, M = 'equivalent', 'second protection', "can't be seen with the stand-ins"
why(E, 'both sides are equal at that point, or the loop looks at one empty entry more', 746, 1084, 1098, 1111, 1094, 1268, 567, 52, 1009, 1457, 1714, 1017, 1105, 568, 1433, 51, 17)
why(E, 'the count is done again in full anyway', 891, 893)
why(E, 'only saves a second look: a member that is not jailed is skipped later', 1165, 1208)
why(E, "marks address zero as known; STEEM, the only token with it, can't be listed twice", 210)
why(E, 'the open vote is never zero again after the first request', 777)
why(E, 'an event or a mint of zero more', 613, 460)
why(E, 'runs the code in use again, whose onUpgrade does nothing', 846)
why(E, 'splits less than 10,000 of the smallest unit a little earlier', 615, 561)
why(S, 'the caller or the next function checks the membership too', 848, 854, 860, 898)
why(S, 'the numbers are changed before the call goes out, and custody or the token has its own lock', 932, 491, 241, 379, 237, 910, 913, 916, 381)
why(S, 'an empty set fails a moment later (no active members, or division by zero)', 1735, 1736)
why(S, "an address without code can't answer with 32 bytes", 358)
why(S, 'without a price or a minimum the next lines give the same result; a rate of zero needs an odd first setting', 1306, 1307, 1339)
why(M, 'how the staking precompile pages its answer', 1224, 1225, 1236)
why(M, 'one unit of gas more or less, or a larger margin', 1406, 1407, 538, 539, 540, 541, 408, 438)

files = collections.OrderedDict()
rows, bad = [], []
for i, r in sorted(fast.items()):
    f = files.setdefault(r['file'], collections.Counter())
    f['all'] += 1
    if r['status'] == 'stillborn': f['invalid'] += 1; continue
    if r['status'] == 'killed': f['old'] += 1; continue
    if slow[i]['status'] in ('killed', 'stillborn'): f['old'] += 1; how = 'noticed by the existing tests in the second pass'
    elif new[i]['status'] == 'killed': f['new'] += 1; how = 'missing test, now there: `' + (new[i]['by'] or ['?'])[0] + '`'
    elif i in WHY: f[WHY[i][0]] += 1; how = f'{WHY[i][0]}: {WHY[i][1]}'
    else: f['open'] += 1; how = '**not explained**'; bad.append(i)
    cell = lambda s: '`' + ' '.join(s.split()).replace('|', '\\|')[:80] + '`' if s.strip() else '(taken out)'
    rows.append(f"| {i} | {r['file']}:{r['line']} | {cell(r['old'])} | {cell(r['new'])} | {how} |")
with open(f'{D}/survivors.md', 'w', newline='\n') as o:
    o.write('# Changes the first pass did not notice\n\nMade by `scripts/survivors.py`.\n\n| No. | Where | Code | Changed to | Verdict |\n|---|---|---|---|---|\n' + '\n'.join(rows) + '\n')
cols = ['all', 'invalid', 'old', 'new', E, S, M, 'open']
print('| File | ' + ' | '.join(cols) + ' |')
t = collections.Counter()
for n, f in sorted(files.items(), key=lambda x: -x[1]['all']):
    t.update(f); print(f'| `{n}` | ' + ' | '.join(str(f[c]) for c in cols) + ' |')
print('| **All** | ' + ' | '.join(str(t[c]) for c in cols) + ' |')
print('not explained:', bad)
