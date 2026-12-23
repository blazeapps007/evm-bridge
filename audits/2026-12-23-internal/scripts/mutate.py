#!/usr/bin/env python3
"""Small source mutator for contracts/evm-bridge/src. Every mutant is compiled (no optimizer, no via_ir: about 4 s) and
run against a test directory. usage: mutate.py list | run <out.jsonl> <workers> [ids-file]
Kinds: ROR comparison, LCR and/or, AOR arithmetic, RVR removed revert, MOD removed modifier, SBR removed statement,
BLR flipped bool, CON changed constant."""
import json, os, re, shutil, subprocess, sys, threading, queue
BASE = '/w/contracts/evm-bridge'
FILES = ['BridgeMinter.sol','BridgeVault.sol','SvmBridgeCustody.sol','SvmBridgeHub.sol','SvmBridgeRpcs.sol','SvmBridgeSets.sol',
         'SvmBridgeTokens.sol','WrappedToken.sol','lib/Apportion.sol','lib/BridgeTypes.sol','lib/RollingNet.sol']
def blank(s):  # comments and strings to spaces, same length
    def f(m): return re.sub(r'[^\n]', ' ', m.group(0))
    s = re.sub(r'//[^\n]*|/\*.*?\*/', f, s, flags=re.S)
    return re.sub(r'"[^"\n]*"', lambda m: '"' + ' '*(len(m.group(0))-2) + '"', s)
def mutants():
    out = []
    for fn in FILES:
        src = open(f'{BASE}/src/{fn}').read(); b = blank(src)
        def add(kind, a, z, new):
            line = src.count('\n', 0, a) + 1
            out.append(dict(id=len(out), file=fn, line=line, kind=kind, a=a, z=z, old=src[a:z], new=new,
                            ctx=src.split('\n')[line-1].strip()))
        for m in re.finditer(r'(?<= )(<=|>=|==|!=|<|>)(?= )', b):
            for n in {'<':['<='],'<=':['<'],'>':['>='],'>=':['>'],'==':['!='],'!=':['==']}[m.group()]: add('ROR', *m.span(), n)
        for m in re.finditer(r'(?<= )(&&|\|\|)(?= )', b): add('LCR', *m.span(), '||' if m.group()=='&&' else '&&')
        for m in re.finditer(r'(?<= )(\+=|-=|\+|-|\*|/|%)(?= )', b):
            add('AOR', *m.span(), {'+=':'-=','-=':'+=','+':'-','-':'+','*':'/','/':'*','%':'*'}[m.group()])
        for m in re.finditer(r'\bif \((?:[^;{}])*?\)\s+revert [\w.]+\([^;]*?\);', b): add('RVR', *m.span(), '')
        for m in re.finditer(r'(?<=\{)\s*revert [\w.]+\([^;]*?\);', b): add('RVR', *m.span(), '')
        for m in re.finditer(r'\b(onlyRelayer|nonReentrant|onlyHub|live|notPaused|onlyController|onlyMinter)\b', b):
            if b[:m.start()].rstrip().endswith('modifier') or 'function ' not in b[b.rfind(';',0,m.start()):m.start()]: continue
            add('MOD', *m.span(), '')
        for m in re.finditer(r'(?m)^[ \t]+(\S[^\n{}]*;)[ \t]*$', b):
            t = m.group(1)
            if re.match(r'(emit|return|revert|if|else|for|while|using|error|event|import|assembly|mstore|_;|continue|break|abi\.)\b', t) or t == '_;': continue
            if re.match(r'(u?int\d*|bool|address|bytes\d*|string|mapping|[A-Z][\w.]*)(\[\])*\s+[\w ]+[;=]', t) or t.startswith('mapping'): continue
            if t.count('(') != t.count(')') or re.match(r'[\w ]+;', t) or re.match(r'\w+[),]', t): continue
            add('SBR', *m.span(1), '')
        for m in re.finditer(r'\b(true|false)\b', b): add('BLR', *m.span(), 'false' if m.group()=='true' else 'true')
        for m in re.finditer(r'constant (THRESHOLD|PAUSE_THRESHOLD|FAST_UNPAUSE_THRESHOLD|TOTAL_WEIGHT|TOLERANCE|ACTION_LIFETIME|MAX_NONCE_JUMP|MIN_PROVIDERS) = ([\d_]+(?: days)?);', b):
            s, e = m.span(2); add('CON', s, e, m.group(2)+' + 1'); add('CON', s, e, m.group(2)+' - 1')
        for m in re.finditer(r'(<= 24|1 hours|0x7FFF[0-9A-F]+|10_000|\* 9\b|\* 10\b|> 64|> 16|> 18|> 32|< 12|> 128|, 500,|> 31)', b):
            t = m.group(); n = re.search(r'\d[\dA-Fx_]*', t); v = n.group()
            add('CON', m.start()+n.start(), m.start()+n.end(), v[:-1]+('1' if v[-1] in '0' and v.startswith('0x') else str((int(v[-1],16)+1)%10)))
    return out
def run(outfile, workers, ids=None, tests='test'):
    ms = [m for m in mutants() if ids is None or m['id'] in ids]
    done = set()
    if os.path.exists(outfile): done = {json.loads(l)['id'] for l in open(outfile)}
    q = queue.Queue(); [q.put(m) for m in ms if m['id'] not in done]
    lock = threading.Lock()
    def work(k):
        root = f'/m{k}'; d = f'{root}/contracts/evm-bridge'
        if not os.path.exists(d): shutil.copytree('/w', root)
        while True:
            try: m = q.get_nowait()
            except queue.Empty: return
            p = f"{d}/src/{m['file']}"; src = open(f"{BASE}/src/{m['file']}").read()
            open(p, 'w').write(src[:m['a']] + m['new'] + src[m['z']:])
            try:
                r = subprocess.run(['forge','test','--fail-fast','--fuzz-seed','1'], cwd=d, capture_output=True, text=True, timeout=300)
                o = r.stdout + r.stderr
                fails = re.findall(r'\[FAIL[^\]]*\] (\w+)', o)
                st = 'stillborn' if 'Compiler run failed' in o or 'Compilation failed' in o else 'survived' if r.returncode == 0 and 'tests passed' in o else 'killed' if fails else 'error'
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
        for m in ms: print(m['id'], m['file'], m['line'], m['kind'], repr(m['old'][:70]), '->', repr(m['new']))
    else:
        ids = set(json.load(open(sys.argv[4]))) if len(sys.argv) > 4 else None
        run(sys.argv[2], int(sys.argv[3]), ids)
