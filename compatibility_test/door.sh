#!/usr/bin/env bash
# The same GETs to the HTTP door of hero_router in Rust and to ours: code, headers and text. It only reads.
# Left out, because they are known:
# - the title and the line about a service: ours come from the service, theirs from the manifest in its checkout;
# - the content type of an answer without a text: our http library always names one;
# - a text in a Python client that ends in a quote: theirs is no Python then ("""a "b""""), ours has a \\ before it.
set -euo pipefail
export OURS
exec python3 -I - <<'PY'
import os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
ours = os.environ['OURS']; base = os.path.expanduser('~/hero/var/sockets/local')
ME = [ours, 'hero_router']
def get(who, path, *more):
    p = subprocess.run(['curl', '-sS', '-m', '20', '-i', '--unix-socket', f'{base}/{who}/rpc.sock', *more, 'http://localhost' + path], capture_output=True)
    if p.returncode: return None
    head, _, body = p.stdout.partition(b'\r\n\r\n')
    lines = head.decode('latin1').split('\r\n'); h = {}
    for l in lines[1:]:
        k, _, v = l.partition(': '); h[k.lower()] = v
    return int(lines[0].split()[1]), h, body
def same(path, *more, body=True, clean=None):
    got = [get(w, path.replace('{me}', w), *more) for w in ME]
    if None in got: return 'none', path, 'no answer from ' + ME[got.index(None)]
    out = []
    for w, (code, h, b) in zip(ME, got):
        b = b.replace(w.encode(), b'{me}') if '{me}' in path or path.count('/') < 3 else b
        if clean: b = clean(b)
        if not b: h.pop('content-type', None)
        out.append((code, {k: h.get(k, '').replace(w, '{me}') for k in ('content-type', 'location', 'etag', 'cache-control', 'content-disposition', 'content-encoding', 'content-range', 'allow')}, b if body else b''))
    if out[0] == out[1]: return 'same', path, ''
    for i, what in enumerate(('code', 'headers', 'text')):
        if out[0][i] != out[1][i]:
            a, b = out[0][i], out[1][i]
            if what == 'text':
                n = next((k for k in range(min(len(a), len(b))) if a[k] != b[k]), min(len(a), len(b)))
                a, b = a[max(0, n - 50):n + 70], b[max(0, n - 50):n + 70]
            return 'not', path + ' ' + ' '.join(more), f'{what}: ours {a!r}, theirs {b!r}'
def no_title(b):
    b = re.sub(rb'<title>.*?( \xe2\x80\x94| \xc2\xb7)', rb'<title>\1', b, count=1)
    b = re.sub(rb'(bi-(?:plug me-2|diagram-3 me-1)"></i>)[^<\n]*\n', rb'\1\n', b)
    b = re.sub(rb'(Domains: [^\n]*\n) *(<p class="text-muted mb-0">.*?</p>)?\n', rb'\1', b, count=1, flags=re.S)
    return b.replace(b'\\""""', b'""""')
fixed = ['/', '/local', '/local/', '/local/hero_proc', '/local/hero_proc?a=1', '/local/test_nope', '/local/.x', '/local/test_nope/ui', '/other/x/ui', '/other', '/auth/whoami', '/auth/login', '/local/hero_proc/nope', '/local/hero_proc/api/nope/events', '/local/hero_proc/api/jobs/rpc',
         '/local/hero_proc/js/nope', '/local/hero_proc/python/nope', '/local/hero_proc/hflow/nope', '/local/hero_proc/jsflow/nope', '/local/hero_proc/pyflow/nope', '/local/hero_proc/html/a/b', '/local/hero_proc/html/nope', '/local/test_nope/docs', '/local/test_nope/html', '/local/test_nope/js/client.js',
         '/static/shared/css/bootstrap.min.css', '/static/shared/js/bootstrap.bundle.min.js', '/local/docs/hero_proc', '/local/api/hero_proc', '/local/hero_proc/hdag/interface.hflow']
services = [s for s in ('hero_proc', 'hero_db', 'hero_planner', 'hero_proxy', 'hero_indexer') if os.path.exists(f'{base}/{s}/rpc.sock')]
jobs = [(p, (), dict(clean=no_title)) for p in fixed]
for s in services:
    r = f'/local/{s}'
    jobs += [(r + p, (), dict(clean=no_title)) for p in ('/docs', '/api', '/api/health.json', '/html', '/js/client.js', '/js/interface.js', '/python/client.py', '/python/interface.py', '/hflow/interface.hflow', '/jsflow/interface.d.ts', '/pyflow/interface.pyi', '/hflow/instructions.md')]
    page = get('hero_router', r + '/ui/')
    if page and page[0] == 200:
        files = sorted(set(re.findall(rb'(?:src|href)="(?:\./|/local/' + s.encode() + rb'/ui/)?([\w./-]+\.(?:js|css|wasm))"', page[2])))[:3]
        jobs += [(f'{r}/ui{p}', (), {}) for p in ('', '/', '/index.html', '/some/view', '/nope.js', '/../x')]
        jobs += [(f'{r}/ui/', ('-H', 'x-forwarded-prefix: /front'), {}), (f'{r}/ui/', ('-H', 'accept-encoding: br, gzip'), {})]
        for f in files:
            u = f'{r}/ui/{f.decode()}'
            jobs += [(u, (), {}), (u, ('-H', 'accept-encoding: br, gzip'), {}), (u, ('-H', 'accept-encoding: gzip'), {}), (u, ('-H', 'range: bytes=10-19'), {}), (u, ('-H', 'range: bytes=-5'), {}), (u, ('-H', 'range: bytes=99999999999-'), {})]
            e = get('hero_router', u)
            if e and e[1].get('etag'): jobs.append((u, ('-H', 'if-none-match: ' + e[1]['etag']), {}))
with ThreadPoolExecutor(6) as pool: said = list(pool.map(lambda j: same(j[0], *j[1], **j[2]), jobs))
for state, path, why in said:
    if state != 'same': print(state, path, why[:420])
n = {k: sum(s[0] == k for s in said) for k in ('same', 'not', 'none')}
print(f"pages: {n['same']} the same, {n['not']} not, {n['none']} without an answer; services {', '.join(services)}")
sys.exit(1 if n['not'] or n['same'] < 50 else 0)
PY
