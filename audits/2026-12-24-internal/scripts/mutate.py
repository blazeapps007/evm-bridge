#!/usr/bin/env python3
"""Small source mutator for contracts/evm-bridge/src, adapted from audits/2026-12-23-internal/scripts/mutate.py to the
upgradable contracts. Each mutant changes one place, is compiled (no optimizer, no via_ir) and run against the tests.

usage: mutate.py list
       mutate.py sample <n> <seed> <ids.json>
       mutate.py run <out.jsonl> <workers> [ids.json|-] [match-contract regex|-] [/w or /f]
       mutate.py survivors <out.jsonl> <ids.json>

Kinds: ROR comparison, LCR and/or, AOR arithmetic, RVR removed revert, MOD removed modifier, SBR removed statement,
CND condition forced to true or false, BLR flipped bool, CON changed constant.
Expects the copies /w and /f that prepare.py makes (see mutation.sh)."""
import json, os, random, re, shutil, subprocess, sys, threading, queue
BASE = '/w/contracts/evm-bridge'
FILES = ['BridgeMinter.sol', 'BridgeProxy.sol', 'BridgeVault.sol', 'SvmBridgeCustody.sol', 'SvmBridgeFees.sol', 'SvmBridgeHub.sol',
         'SvmBridgeRpcs.sol', 'SvmBridgeSets.sol', 'SvmBridgeTokens.sol', 'SvmBridgeVotes.sol', 'Upgradable.sol', 'WrappedToken.sol',
         'lib/Apportion.sol', 'lib/BridgeTypes.sol', 'lib/RollingNet.sol']
MODS = 'onlyMessenger|nonReentrant|onlyHub|live|notPaused|onlyController|onlyMinter|initializer'
CONSTS = ('THRESHOLD|PAUSE_THRESHOLD|FAST_UNPAUSE_THRESHOLD|TOTAL_WEIGHT|MAX_BRIDGE_FEE|MAX_TOKENS|MAX_AMOUNT|TOLERANCE|ACTION_LIFETIME|PAUSE_LIFETIME|'
          'CLOCK_SKEW|VOTE_LIFETIME|PAUSE_VOTE_LIFETIME|USE_LIFETIME|MAX_MIN_USD|PER_DAY|PRICE_LIFETIME|PRICE_GAS|PAYOUT_GAS|TREASURY_SHARE|'
          'VALIDATOR_SHARE|REPORT_LIFETIME|REPORT_QUORUM|MIN_PROVIDERS')
def blank(s):
    """Comments and strings to spaces, same length. One pass, so "https://" isn't taken for a comment."""
    def f(m):
        t = m.group(0)
        return '"' + ' ' * (len(t) - 2) + '"' if t[0] == '"' else re.sub(r'[^\n]', ' ', t)
    return re.sub(r'"[^"\n]*"|//[^\n]*|/\*.*?\*/', f, s, flags=re.S)
def close(b, i):
    """Index after the bracket that closes the one at i."""
    d = 0
    for k in range(i, len(b)):
        d += (b[k] == '(') - (b[k] == ')')
        if d == 0: return k + 1
def mutants():
    out = []
    for fn in FILES:
        src = open(f'{BASE}/src/{fn}').read().replace('\r\n', '\n'); b = blank(src)
        def add(kind, a, z, new):
            line = src.count('\n', 0, a) + 1
            out.append(dict(id=len(out), file=fn, line=line, kind=kind, a=a, z=z, old=src[a:z], new=new,
                            ctx=src.split('\n')[line-1].strip()))
        for m in re.finditer(r'(?<=\s)(<=|>=|==|!=|<|>)(?= )', b):
            for n in {'<':['<='],'<=':['<'],'>':['>='],'>=':['>'],'==':['!='],'!=':['==']}[m.group()]: add('ROR', *m.span(), n)
        for m in re.finditer(r'(?<=\s)(&&|\|\|)(?= )', b): add('LCR', *m.span(), '||' if m.group()=='&&' else '&&')
        for m in re.finditer(r'(?<= )(\+=|-=|\+|-|\*|/|%)(?= )', b):
            add('AOR', *m.span(), {'+=':'-=','-=':'+=','+':'-','-':'+','*':'/','/':'*','%':'*'}[m.group()])
        for m in re.finditer(r'\bif \(', b):
            z = close(b, m.end() - 1); rest = b[z:]
            r = re.match(r'\s*(\{\s*)?revert [\w.]+\((?:[^;])*?\);(\s*\})?', rest)
            els = b[:m.start()].rstrip().endswith('else')
            if r and not els:
                add('RVR', m.start(), z + r.end(), '')
            else:
                add('CND', m.end(), z - 1, 'false'); add('CND', m.end(), z - 1, 'true')
        for m in re.finditer(r'\belse (revert [\w.]+\([^;]*?\);)', b): add('RVR', *m.span(1), '{}')
        for m in re.finditer(r'else \{\s*(revert [\w.]+\([^;]*?\);)', b): add('RVR', *m.span(1), '')
        for m in re.finditer(r'\b(' + MODS + r')\b', b):
            if b[:m.start()].rstrip().endswith('modifier') or 'function ' not in b[max(b.rfind(c, 0, m.start()) for c in ';}{'):m.start()]: continue
            add('MOD', *m.span(), '')
        # {value: x} and the like must not split a statement
        c = re.sub(r'\{(value|salt|gas): [^{}]*\}', lambda m: '~' + m.group()[1:-1] + '~', b)
        for m in re.finditer(r'(?<=[;{}])\s*([^;{}\s][^;{}]*;)', c):
            t = m.group(1)
            if re.match(r'(emit|return|revert|if|else|for|while|using|error|event|import|pragma|assembly|mstore|_;|continue|break|modifier|function|abi\.)\b', t) or t == '_;': continue
            if re.match(r'(u?int\d*|bool|address|bytes\d*|string|mapping|[A-Z][\w.]*)(\[\w*\])*( payable)?\s+[\w ]+[;=]', t) or t.startswith('mapping'): continue
            if not re.search(r'(^|[^<>=!])=([^=]|$)|\(|\+\+|--|^delete', t): continue  # the middle of a for
            if t.count('(') != t.count(')') or re.match(r'\w+;', t) and not t.startswith('delete'): continue
            if re.match(r'\(\s*(,\s*)*(u?int|bool|address|bytes|[A-Z][\w.]*(\[\])* (memory|storage))', t): continue # declares variables
            add('SBR', *m.span(1), '')
        for m in re.finditer(r'\b(true|false)\b', b): add('BLR', *m.span(), 'false' if m.group()=='true' else 'true')
        for m in re.finditer(r'constant (' + CONSTS + r') = ([^;]+);', b):
            s, e = m.span(2); add('CON', s, e, '(' + m.group(2) + ') + 1'); add('CON', s, e, '(' + m.group(2) + ') - 1')
        for m in re.finditer(r'(<= 24\b|1 hours\b|0x7FFF[0-9A-F]+|10_000\b|\* 9\b|\* 10\b|> 64\b|> 16\b|> 18\b|> 32\b|< 12\b|> 128\b|, 500,|> 31\b|/ 32\b|60_000\b|< 96\b|1e18\b|<< 32\b|>> 32\b|>> 160\b|!= 42\b|== 32\b|2 \* set|n < 32\b|i < 42\b|<= 57|<= 70|<= 102|>= 48|>= 65|>= 97|value > 1\b|status == 3|status != 3|status == 0|status != 0|value == 1\b)', b):
            t = m.group(); n = re.search(r'(?<![\w])\d[\dA-Fx_e]*', t); v = n.group()
            if b[b.rfind('\n', 0, m.start()):m.start()].count('constant ') and not v.startswith('0x'): continue
            new = v[:-1] + '1' if v.startswith('0x') else v + ' + 1'
            add('CON', m.start()+n.start(), m.start()+n.end(), new if v.startswith('0x') else '(' + new + ')')
    return out
CORE = re.compile(r'only(Messenger|Hub|Controller|Minter)|initializer|THRESHOLD|Delay|delay|readyAt|LIFETIME|[Uu]pgrad|minUsd|minAmount|minimum|[Ff]ee|paused|weight|msg\.sender|_pause|lifted')
def sample(n, seed):
    """Every mutant on a line about access, thresholds, waits, fees, the minimum, pauses or upgrades, then random ones up to n."""
    ms = mutants(); core = [m['id'] for m in ms if CORE.search(m['ctx']) or m['kind'] in ('MOD', 'CON') or m['file'] in ('BridgeProxy.sol', 'Upgradable.sol')]
    rest = [m['id'] for m in ms if m['id'] not in set(core)]
    random.Random(seed).shuffle(rest)
    return sorted(core + rest[:max(0, n - len(core))])
def run(outfile, workers, ids=None, match=None, base='/w'):
    ms = [m for m in mutants() if ids is None or m['id'] in ids]
    done = set()
    if os.path.exists(outfile): done = {json.loads(l)['id'] for l in open(outfile)}
    todo = [m for m in ms if m['id'] not in done]
    random.Random(1).shuffle(todo) # so a stopped run is still a fair sample
    q = queue.Queue(); [q.put(m) for m in todo]
    lock = threading.Lock()
    def work(k):
        root = f'{base}{k}'; d = f'{root}/contracts/evm-bridge'
        if not os.path.exists(d): shutil.copytree(base, root)
        while True:
            try: m = q.get_nowait()
            except queue.Empty: return
            p = f"{d}/src/{m['file']}"; src = open(f"{BASE}/src/{m['file']}").read().replace('\r\n', '\n')
            open(p, 'w').write(src[:m['a']] + m['new'] + src[m['z']:])
            cmd = ['forge','test','--fail-fast','--fuzz-seed','1','-j','2','--no-match-test','test_publishedCode']
            if match: cmd += ['--match-contract', match]
            elif m['file'] != 'lib/Apportion.sol': cmd += ['--no-match-contract', 'ApportionAuditTest|DeliveryGas']
            else: cmd += ['--no-match-contract', 'DeliveryGas']
            m.pop('out', None)
            try:
                r = subprocess.run(cmd, cwd=d, capture_output=True, text=True, timeout=400)
                o = r.stdout + r.stderr
                fails = [x or y for x, y in re.findall(r'\[FAIL[^\n]*?\] (?:(\w+)\(|(invariant_\w+))', o)]
                st = 'stillborn' if 'Compiler run failed' in o or 'Compilation failed' in o else 'survived' if r.returncode == 0 and 'tests passed' in o else 'killed' if fails or '[FAIL' in o else 'error'
                if st == 'error': m['out'] = o[-600:]
                m['by'] = fails[:2]
            except subprocess.TimeoutExpired: st = 'killed'; m['by'] = ['timeout']
            open(p, 'w').write(src)
            with lock:
                open(outfile, 'a').write(json.dumps({**m, 'status': st}) + '\n')
    ts = [threading.Thread(target=work, args=(k,)) for k in range(workers)]
    [t.start() for t in ts]; [t.join() for t in ts]
if __name__ == '__main__':
    if sys.argv[1] == 'list':
        ms = mutants(); from collections import Counter
        print(len(ms), Counter(m['kind'] for m in ms), Counter(m['file'] for m in ms))
        for m in ms: print(m['id'], m['file'], m['line'], m['kind'], repr(m['old'][:90]), '->', repr(m['new']))
    elif sys.argv[1] == 'sample':
        json.dump(sample(int(sys.argv[2]), int(sys.argv[3])), open(sys.argv[4], 'w'))
    elif sys.argv[1] == 'survivors':
        json.dump([m['id'] for m in map(json.loads, open(sys.argv[2])) if m['status'] in ('survived', 'error')], open(sys.argv[3], 'w'))
    else:
        ids = set(json.load(open(sys.argv[4]))) if len(sys.argv) > 4 and sys.argv[4] != '-' else None
        run(sys.argv[2], int(sys.argv[3]), ids, sys.argv[5] if len(sys.argv) > 5 and sys.argv[5] != '-' else None, *sys.argv[6:7])
