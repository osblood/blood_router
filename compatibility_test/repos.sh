#!/usr/bin/env bash
# The documents that both routers make of the schemas in ~/hero/code, for services that do not run here. hero_router is only
# asked for what it read before (`repos_read_at`): it reads nothing now. A repository that has other schemas since then is
# named, and not compared.
set -euo pipefail
exec python3 - "$HOME/hero/var/sockets/local" "${OURS:-blood_router}" "$HOME/hero/code" <<'PY'
import datetime, http.client, json, os, re, socket, subprocess, sys, time
folder, ours, code = sys.argv[1:4]
class Unix(http.client.HTTPConnection):
    def __init__(self, path): super().__init__('localhost', timeout=110); self.path = path
    def connect(self): self.sock = socket.socket(socket.AF_UNIX); self.sock.settimeout(110); self.sock.connect(self.path)
def ask(router, method, params):
    c = Unix(f'{folder}/{router}/rpc.sock')
    c.request('POST', f'/local/{router}/api/catalog/rpc', json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params}), {'Content-Type': 'application/json'})
    a = json.loads(c.getresponse().read())
    if 'error' in a: raise SystemExit(f'{router} {method}: {a["error"]}')
    return a['result']
here = {'loc': {'location': 'local'}}
at = time.time(); mine = ask(ours, 'location_rescan_repos', here)
print(f'read in {time.time() - at:.1f} s: {mine["services"]} services, {mine["declared"]} of them declared, {mine["methods"]} methods')
since = next(x for x in ask('hero_router', 'location_list', {}) if x['location'] == 'local')['repos_read_at']
def rows(r): return {x['service']: x for x in ask(r, 'catalog_service_list_all', here)}
A, B = rows(ours), rows('hero_router')
# Another build of hero_router called some services after the wrong socket.
B = {n.removesuffix('_rpc_bin'): dict(x, service=n) for n, x in B.items()}
quiet = sorted(n for n in B if not B[n]['live'])
when = datetime.datetime.fromisoformat(since).timestamp()
# What is newer on the disk than that reading, or is not there any more: by the service it names.
known, changed = set(), set()
for d in os.listdir(code):
    try: manifest = open(f'{code}/{d}/hero_repo.toml').read()
    except OSError: continue
    names = {d, *re.findall(r'(?m)^\s*name\s*=\s*"([^"]+)"', manifest), *re.findall(r'"(\w+)/[\w.]+\.sock"', manifest)}
    known |= names
    times = [os.stat(f'{code}/{d}/hero_repo.toml').st_mtime]
    for at_, folders, files in os.walk(f'{code}/{d}'):
        folders[:] = [f for f in folders if f not in ('.git', 'target', 'node_modules')]
        times += [os.stat(os.path.join(at_, f)).st_mtime for f in files if f.endswith('.oschema') or f == 'intent.otoml']
    # Moving a folder leaves the times of its files.
    log = subprocess.run(['git', '-C', f'{code}/{d}', 'log', '-1', '--format=%h', f'--since={since}', '--', 'hero_repo.toml', '*.oschema', '*intent.otoml'], capture_output=True, text=True).stdout
    if log or max(times) > when: changed |= names
same = bad = 0; missing = []; newer = []
def text(d): return json.dumps(d, sort_keys=True)
for n in quiet:
    if n in changed or n not in known: newer.append(n); continue
    if n not in A: missing.append(n); continue
    if A[n]['live']: continue
    for k in ('domains', 'methods', 'version', 'title', 'description'):
        if A[n][k] == (B[n][k].removesuffix('_rpc_bin') if k == 'title' else B[n][k]): same += 1
        else: bad += 1; print('OTHER', n, k, str(A[n][k])[:200], '|', str(B[n][k])[:200])
    for d in B[n]['domains']:
        if d not in A[n]['domains']: continue
        a, b = (json.loads(ask(r, 'catalog_domain_openrpc', {'dom': {'location': 'local', 'service': x[n]['service'], 'domain': d}})) for r, x in ((ours, A), ('hero_router', B)))
        if text(a) == text(b): same += 1; continue
        bad += 1
        def first(a, b, at=''):
            if type(a) != type(b): return f'{at}: {str(a)[:120]} | {str(b)[:120]}'
            if isinstance(a, dict):
                for k in sorted(set(a) | set(b)):
                    if a.get(k) != b.get(k): return first(a.get(k), b.get(k), f'{at}.{k}')
            if isinstance(a, list):
                for i in range(max(len(a), len(b))):
                    if i >= len(a) or i >= len(b): return f'{at}: {len(a)} | {len(b)} items'
                    if a[i] != b[i]: return first(a[i], b[i], f'{at}[{i}]')
            return f'{at}: {str(a)[:200]} | {str(b)[:200]}'
        print('OTHER', n, d, first(a, b))
only = sorted(n for n in A if not A[n]['live'] and n not in B)
print(f'changed or gone since {since[:19]}, not compared: {newer}\nnot in ours: {missing}\nonly in ours: {only}')
print(f'REPOS: {same} the same, {bad} not')
sys.exit(1 if bad or missing else 0)
PY
