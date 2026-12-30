#!/usr/bin/env bash
# The same requests over MCP to the door of hero_router in Rust and to that of blood_router: tool lists and calls that only read.
set -euo pipefail
BIN=${BIN:-../target/hrouter} OURS=${OURS:-blood_router}
python3 - "$BIN" "$OURS" <<'P2'
import http.client, json, os, socket, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
bin_, ours = sys.argv[1:]
class Unix(http.client.HTTPConnection):
    def __init__(self, path): super().__init__('localhost', timeout=30); self.path = path
    def connect(self): self.sock = socket.socket(socket.AF_UNIX); self.sock.settimeout(30); self.sock.connect(self.path)
def send(who, at, body, session=None, method='POST', more={}):
    c = Unix(os.path.expanduser(f'~/hero/var/sockets/local/{who}/rpc.sock'))
    c.request(method, at, body if isinstance(body, str) else json.dumps(body), {'content-type': 'application/json', **({'mcp-session-id': session} if session else {}), **more})
    r = c.getresponse(); text = r.read().decode()
    return r.status, r.getheader('mcp-session-id'), r.getheader('content-type'), text
ask = lambda method, params=None, id=1: {'jsonrpc': '2.0', 'id': id, 'method': method, **({'params': params} if params is not None else {})}
def js(x):
    try: return json.loads(x)
    except ValueError: return x
bad = same = 0
def compare(what, a, b):
    global bad, same
    if a == b: same += 1
    else: bad += 1; print(f'WRONG {what}\n  rust  {str(a)[:500]}\n  blood {str(b)[:500]}')
def mark(s): return json.loads(subprocess.run([bin_, 'call', s[0], 'catalog', 'catalog_service_get', json.dumps({'svc': {'location': 'local', 'service': s[1]}})], capture_output=True, text=True, timeout=30).stdout or '{}').get('spec_hash')
names = ['hero_proc', 'hero_db', 'hero_proxy', 'hero_doc_generator', 'hero_reflex', 'blood_office', 'hero_planner']
both_have = [n for n in names if mark(('hero_router', n)) and mark(('hero_router', n)) == mark((ours, n))]
assert len(both_have) >= 3, both_have
routers = ('hero_router', ours)
hello = ask('initialize', {'protocolVersion': '2025-03-26', 'capabilities': {}, 'clientInfo': {'name': 'test', 'version': '1'}})
def one(n):
    out = []
    for at in [f'/local/{n}/mcp', f'/local/mcp/{n}']:
        opened = [send(r, at, hello) for r in routers]
        assert all(o[0] == 200 and o[1] for o in opened), opened
        def brief(o): x = js(o[3]); x['result'].pop('instructions', None); x['result']['serverInfo'].pop('name'); return x
        out.append((f'initialize {at}', brief(opened[0]), brief(opened[1])))
        sids = [o[1] for o in opened]
        two = lambda what, body, at=at, **k: out.append((f'{what} {at}', *[(x[0], x[2] if x[3] else '', js(x[3])) for x in (send(r, at, body, s, **k) for r, s in zip(routers, sids))]))
        two('tools', ask('tools/list')); two('nothing', ask('nope')); two('no name', ask('tools/call', {})); two('no tool', ask('tools/call', {'name': 'nope__nope'}, 'a'))
        two('note', {'jsonrpc': '2.0', 'method': 'notifications/initialized'}); two('stream', ask('nope'), more={'accept': 'application/json, text/event-stream'})
        two('leave', '', method='DELETE'); two('gone', ask('tools/list'))
    return out
work = ThreadPoolExecutor(3)
for rows in work.map(one, both_have):
    for r in rows: compare(*r)
def calls(at, all):
    sids = [send(r, at, hello)[1] for r in routers]
    for tool, args in all: compare(f'{at} {tool} {args}', *[js(send(r, at, ask('tools/call', {'name': tool, 'arguments': args}), s)[3]) for r, s in zip(routers, sids)])
calls('/local/hero_proc/mcp', [('system__ping', {}), ('jobs__job_get', {'sid': 'test_nope'}), ('secrets__secret_get', {}), ('system__ping', None)])
calls('/local/mcp/hero_proc/system', [('ping', {}), ('system__ping', {}), ('nope', {})])
calls('/local/mcp', [('nope', {}), ('find_tool', {}), ('find_tool', {'query': 'x', 'scope': 'world'})])
found = [json.loads(json.loads(send(r, '/local/mcp', ask('tools/call', {'name': 'find_tool', 'arguments': {'query': 'restart a service', 'module': 'hero_proc', 'limit': 3}}), send(r, '/local/mcp', hello)[1])[3])['result']['content'][0]['text'])['hits'] for r in routers]
compare('fields of a hit', [sorted(h) for h in found[0]], [sorted(h) for h in found[1]]); compare('what was found', [(h['scope'], h['module'], h['domain'], h['method'], h['mcp'], h['route']) for h in found[0]], [(h['scope'], h['module'], h['domain'], h['method'], h['mcp'], h['route']) for h in found[1]])
# How a wrong param is named differs, the code does not.
def code(x): return x['result']['isError'], json.loads(x['result']['content'][0]['text'].split('\n', 1)[1])['code']
compare('a param is missing', *[code(js(send(r, '/local/hero_proc/mcp', ask('tools/call', {'name': 'jobs__job_get', 'arguments': {}}), send(r, '/local/hero_proc/mcp', hello)[1])[3])) for r in routers])
compare('its one tool', *[js(send(r, '/local/mcp', ask('tools/list'), send(r, '/local/mcp', hello)[1])[3]) for r in routers])
compare('no session', *[(x[0], js(x[3])) for x in (send(r, '/local/mcp', ask('tools/list')) for r in routers)])
print(f'MCP: {same} the same, {bad} not'); sys.exit(1 if bad else 0)
P2
