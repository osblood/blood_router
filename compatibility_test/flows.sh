#!/usr/bin/env bash
# The documents about flows (hflow, jsflow, pyflow) of every service and every domain: ours beside those of hero_router.
# Only asks. A domain of which hero_router has older definitions is left out, and said. Usage: flows.sh [our service name]
set -euo pipefail
cd "$(dirname "$0")/.."
python3 - "${1:-test_hero_router_blood}" <<'P'
import difflib, json, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor
ours = sys.argv[1]
def ask(who, domain, method, params):
    for left in [2, 1, 0]:
        r = subprocess.run(['target/hrouter', 'call', who, domain, method, json.dumps(params)], capture_output=True, text=True, timeout=60)
        if r.returncode == 0: return json.loads(r.stdout)
        if left and 'answer' in r.stderr: time.sleep(1); continue
        return 'refused: ' + re.sub(r'^error: ', '', r.stderr.strip())
def fnv(x):
    h = 0xcbf29ce484222325
    for b in x.encode(): h = ((h ^ b) * 0x100000001b3) & 0xffffffffffffffff
    return f'{h:016x}'
def anew(x): return json.dumps(x, sort_keys=True, separators=(',', ':'), ensure_ascii=False)
# The mark is of the definitions as they are written: hero_router writes them anew with sorted names.
def even(x): return re.sub(r'(hash `?)[0-9a-f]{16}', r'\1', x)
running = set.intersection(*[{s['service'] for s in ask(who, 'catalog', 'catalog_service_list', {'loc': {'location': 'local'}}) if not s['service'].startswith('test_')} for who in ['hero_router', ours]]) - {'hero_router', ours}
old, jobs, again = [], [], []
def plan(s):
    all_, same = json.loads(ask(ours, 'services', 'metadata_openrpc', {'req': {'hero': '', 'service': s}})), True
    out = []
    for d, spec in all_.items():
        if fnv(anew(spec)) not in str(ask('hero_router', 'codegen', 'hflow_interface', {'req': {'service': s, 'domain': d}})): old.append(f'{s}.{d}'); same = False; continue
        out += [(s, d, f'{l}_{p}') for l in ['hflow', 'jsflow', 'pyflow'] for p in ['interface', 'instructions', 'instructions_naked', 'code']]
    if same: out += [(s, None, f'{l}_{p}') for l in ['hflow', 'jsflow', 'pyflow'] for p in ['interface', 'instructions', 'instructions_naked', 'code']]
    return out
with ThreadPoolExecutor(6) as pool:
    for some in pool.map(plan, sorted(running)): jobs += some
    jobs += [(s, d, m) for m in ['hflow_code', 'pyflow_interface'] for s, d in [('nope', None), ('nope', 'x'), ('hero_db', 'nope')]]
    def one(j):
        s, d, m = j
        q = {'req': {'service': s, **({'domain': d} if d else {})}}
        a, b = ask('hero_router', 'codegen', m, q), ask(ours, 'codegen', m, q)
        # hero_router takes a service that is busy for one that is gone, for some seconds.
        if even(a) != even(b): again.append(j); time.sleep(4); a, b = ask('hero_router', 'codegen', m, q), ask(ours, 'codegen', m, q)
        return j, even(a), even(b)
    good, wrong = 0, 0
    for j, a, b in pool.map(one, jobs):
        if a == b: good += 1; continue
        wrong += 1
        if wrong <= 12: print(f'WRONG {j}'); print('\n'.join(l[:300] for l in list(difflib.unified_diff(a.split('\n'), b.split('\n'), 'hero_router', 'ours', n=0, lineterm=''))[2:14]))
print(f'hero_router has older definitions of {len(old)} domains: not compared: {", ".join(old)}')
print(f'asked a second time: {again}')
print(f'FLOWS: {good} the same, {wrong} not')
sys.exit(1 if wrong else 0)
P
