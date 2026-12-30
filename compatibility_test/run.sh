#!/usr/bin/env bash
# The same question to hero_router in Rust and to blood_router, both running here. Only what both can know is compared:
# Rust also reads the checkouts, and keeps services that are gone.
set -euo pipefail
BIN=${BIN:-../target/hrouter} OURS=${OURS:-blood_router}
"$BIN" services > /dev/null
python3 - "$BIN" "$OURS" <<'P'
import json, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
bin_, ours = sys.argv[1:]
def ask(svc, domain, method, params=None):
    try: r = subprocess.run([bin_, 'call', svc, domain, method] + ([json.dumps(params)] if params is not None else []), capture_output=True, text=True, timeout=10)
    except subprocess.TimeoutExpired: return f'{svc} gives no answer in 10 s'
    return json.loads(r.stdout) if r.returncode == 0 else r.stderr.strip()
bad = same = 0
def compare(what, a, b):
    global bad, same
    if a == b: same += 1
    else: bad += 1; print(f'WRONG {what}\n  rust  {str(a)[:300]}\n  blood {str(b)[:300]}')
# Questions that change nothing go eight at a time, and are compared at the end.
crew, asked = ThreadPoolExecutor(8), []
def both(what, d, m, p=None, pick=lambda x: x): asked.append((what, pick, crew.submit(ask, 'hero_router', d, m, p), crew.submit(ask, ours, d, m, p)))
# Not the title and description: Rust takes those from a checkout, we from what the service carries.
fields = ['service_id', 'version', 'domains', 'methods_count', 'status', 'source_kind', 'protocols', 'sse_count']
brief = lambda x: {f: sorted(x[f]) if f == 'domains' else x[f] for f in fields}
rust = {x['service_id']: x for x in ask('hero_router', 'services', 'service_brief_find', {'filter': {'status': 'healthy'}})}
blood = {x['service_id']: x for x in ask(ours, 'services', 'service_brief_find', {'filter': {'status': 'healthy'}})}
both_have = sorted((rust.keys() & blood.keys()) - {'hero_router', ours})
both_have = [s for s in both_have if not s.startswith('test_')]
assert len(both_have) >= 3, both_have
for name in both_have: compare(name, brief(rust[name]), brief(blood[name]))
print(f'{len(both_have)} services; only Rust: {sorted(rust.keys() - blood.keys())}, only Blood: {sorted(blood.keys() - rust.keys())}')
both('whoami', 'router', 'whoami'); both('router_whoami', 'router', 'router_whoami')
both('router_info', 'router', 'router_info', pick=lambda x: (x['os'], x['arch'], x['user']))
both('surface_get', 'router', 'surface_get', {'name': 'hero_db'}, lambda x: (x['name'], x['api'], x['domains'], x['server_types']))
both('surface_get of nothing', 'router', 'surface_get', {'name': 'nope'})
for q in [{'service': 'hero_db', 'domain': 'system', 'method': 'nope'}, {'service': 'hero_db'}, {'service': 'nope'}, {'service': 'hero_proc', 'domain': 'system', 'method': 'ping'}]:
    both(f'probe {q}', 'services', 'service_probe', {'req': q}, lambda x: (x['answers'], x['serves_method'], x['error']))
both('unknown service', 'services', 'service_get', {'service_id': 'nope'})
both('user_mine', 'users', 'user_mine')
both('unknown user', 'users', 'user_view_get', {'user_key': '7e57' + '0' * 36})
both('no user key', 'users', 'user_view_get', {'user_key': 'x'})
for q in [{}, {'anonymous': True}, {'user_key': '7e57' + '0' * 36}, {'user_key': 'x'}, {'router_key': 'x'}, {'anonymous': True, 'user_key': '7e57' + '0' * 36}, {'hero': '../x'}]:
    def pick(x):
        return x if isinstance(x, str) else {k: v for k, v in x.items() if k not in ('rpc_session', 'ends_at')}
    a, b = (ask(s, 'sessions', 'session_open_local', {'req': {'service': 'test_compare', **q}}) for s in ('hero_router', ours))
    compare(f'session {q}', pick(a), pick(b))
    for s, x in (('hero_router', a), (ours, b)):
        if isinstance(x, dict): ask(s, 'sessions', 'session_close', {'rpc_session': x['rpc_session']})
for m, p in [('vault_list', None), ('vault_get', {'key': '0'}), ('vault_get', {'key': 'test_nope'}), ('vault_get', {'key': '70000'}), ('vault_foundry_repos', None), ('vault_contents', {'vid': 0}),
             ('vault_contents', {'vid': 9999}), ('vault_preview', {'repos': [{'foundry': {'name': 'default'}}, {'git': {'url': 'u'}}, {'foundry': {'name': 'test_not_here'}}]}), ('vault_preview', {'repos': [{}]}),
             ('vault_osis', {'req': {'vid': 9999, 'category': 'x'}}), ('vault_osis', {'req': {'vid': 0, 'category': 'A b'}}), ('vault_reset', {'confirm': 'no'}), ('vault_archive', {'vid': 0}), ('vault_remove', {'vid': 0}),
             ('vault_repo_add', {'req': {'vid': 0, 'name': 'x'}}), ('vault_instance_create', {'req': {'vid': 0, 'category': 'x', 'instance': 'y'}}), ('vault_share', {'req': {'vid': 0, 'peer': {}}}), ('vault_shares', {'vid': 0}),
             ('vault_incoming', None), ('vault_decline', {'id': 'x'}), ('vault_copy', {'req': {'id': 'x', 'name': 'y'}})]:
    both(f'{m} {p}', 'vault', m, p)
# Only what reads nothing and writes nothing on the real Hero: keys that are not there, and what is refused.
for m, p in [('secret_get_by_key', {'key': 'TEST_NOPE'}), ('secret_get_by_key', {'key': ' '}), ('secret_get', {'sid': 'TEST_NOPE'}), ('secret_exists', {'sid': 'TEST_NOPE'}), ('secret_query', {'filter': {'key': 'TEST_NOPE*'}}),
             ('secret_key_list', {'filter': {'key': 'TEST_NOPE*'}}), ('secret_rotate', {'request': {'key': 'TEST_NOPE', 'value': 'x'}}), ('secret_rotate', {'request': {'key': 'PATH_TEST', 'value': 'x'}}),
             ('secret_details_set', {'req': {'key': 'TEST_NOPE', 'description': 'x'}}), ('secret_scope_set', {'req': {'key': 'TEST_NOPE', 'scope': 'shared'}}), ('setting_get', {'key': 'TEST_NOPE'}), ('setting_get', {'key': 'TEST_NOPE_UPDATE'}),
             ('secret_export', {'request': {'passphrase': 'short'}}), ('secret_export', {'request': {'passphrase': 'long enough words', 'keys': ['TEST_NOPE']}}), ('secret_references', {'key': 'TEST_NOPE'}), ('secret_references', {'key': 'FORGE_TOKEN'}),
             ('secret_find', {'params': {'key': {'op': 'eq', 'value': 'TEST_NOPE'}}}), ('secret_take_back', {'key': 'TEST_NOPE'}), ('secret_give', {'req': {'key': 'TEST_PORT', 'value': 'x'}}), ('secret_share_add', {'req': {'router_key': 'x'}})]:
    both(f'{m} {p}', 'secrets', m, p)
# A service without intent of its own has another line here (from what it carries, not from a checkout), so services are not compared.
def hits(x): return x if isinstance(x, str) else [(h['scope'], h['module'], h.get('domain'), h.get('method'), round(h['score'], 5), h['matched'], h['summary'], h['route'], h.get('redirect')) for h in x if h['scope'] == 'method']
ours_too = (blood.keys() & rust.keys()) - {'hero_router', ours}
# The test services of others come and go while this runs.
ours_too = type(ours_too)(s for s in ours_too if not s.startswith('test_'))
# hero_router keeps what it read of an earlier build with the same methods. Where it still has another `stale`, which counts 0.9, the scores differ.
cover = [{m['module']: m for m in ask(s, 'intent', 'intent_coverage') if m['module'] in ours_too} for s in ('hero_router', ours)]
older = {n for n in ours_too if cover[0].get(n, {}).get('stale') != cover[1].get(n, {}).get('stale')}
if older: print(f'hero_router has an older intent of {sorted(older)}: scores not compared')
for n in sorted(ours_too): compare(f'intent coverage of {n}', *({k: v for k, v in c.get(n, {}).items() if k != 'stale'} for c in cover))
for name in sorted(ours_too - older):
    for q in ['restart a service that crashed', 'list all users', 'delete a file', 'how do I find a document by its title']:
        both(f'intent {name}: {q}', 'intent', 'intent_match', {'args': {'query': q, 'module': name, 'limit': 5}}, hits)
for q in [{'query': ' '}, {'query': 'x', 'scope': 'y'}, {'query': 'x', 'module': 'nope'}, {'query': 'x', 'module': 'hero_proc', 'domain': 'nope'}]: both(f'intent {q}', 'intent', 'intent_match', {'args': q})
both('no such caller', 'usage', 'caller_get', {'id': 'x'}); both('no calls', 'usage', 'usage_detail', {'q': {'pubkey': 'ab', 'direction': 'in'}})
both('echo', 'mycelium', 'echo', {'payload': 'a'})
for ip in ['10.0.0.1', '2001:db8::1', 'x', '']: both(f'address {ip}', 'mycelium', 'address_resolve', {'ip': ip})
# When a service was last used is of each router itself.
def beds(x): return x if isinstance(x, str) else (x['never_sleep'], [{k: v for k, v in s.items() if k not in ('last_request', 'in_flight', 'sleeps_in_secs')} for s in x['services']])
both('who may sleep', 'lazy', 'lazy_list', None, beds)
for s in ['hero_planner', 'hero_db', 'hero_code', 'hero_browser', 'hero_agent_coder', 'nope']: both(f'wake plan of {s}', 'lazy', 'wake_plan', {'service': s})
# hero_router keeps a client on its disk and does not look whether the service is another build since. The mark in the client
# says of which definitions it is: only when those are of today the two must be the same. Its mark is of the definitions
# written anew with sorted names, so ours is another. One of its remarks may end in a quote too many, which we escape.
import re
def client(x): return re.sub(r'(hash: )[0-9a-f]{16}', r'\1', x).replace('\\""""', '""""')
def fnv(x):
    h = 0xcbf29ce484222325
    for b in x.encode(): h = ((h ^ b) * 0x100000001b3) & 0xffffffffffffffff
    return f'{h:016x}'
import os
def definitions(s, d): return subprocess.run(['curl', '-sS', '-m', '10', '--unix-socket', os.path.expanduser(f'~/hero/var/sockets/local/{ours}/rpc.sock'), f'http://localhost/local/{s}/api/{d}/openrpc.json'], capture_output=True, text=True, check=True).stdout
stale_clients = []
for s in sorted(ours_too):
    text = ''
    for d in ask(ours, 'services', 'service_get', {'service_id': s})['domains']:
        text += json.dumps(json.loads(definitions(s, d)), sort_keys=True, separators=(',', ':'), ensure_ascii=False)
    today = fnv(text)
    for tongue in ['python', 'js']:
        if today not in ask('hero_router', 'codegen', f'{tongue}_client', {'req': {'service': s}}): stale_clients.append(f'{s} ({tongue})'); continue
        for m in [f'{tongue}_client', f'{tongue}_interface']: both(f'{m} of {s}', 'codegen', m, {'req': {'service': s}}, client)
print(f'hero_router has an older client of {stale_clients}: not compared')
for m in ['python_client', 'js_interface']:
    for q in [{'service': 'hero_proc', 'domain': 'jobs'}, {'service': 'hero_db', 'domain': 'nope'}, {'service': 'nope'}, {'service': 'nope', 'domain': 'x'}]: both(f'{m} {q}', 'codegen', m, {'req': q}, client)
# The services that can be here. What runs may change between two questions, so states are compared in one table and may differ for a service or two.
for s in ['test_nope', 'core', 'base', 'hero_db', 'lab', 'proc', 'router', 'storage', '*', 'hero_', 'desktop']: both(f'selector {s}', 'servicedir', 'selector_resolve', {'selector': s})
for m in ['tag_list', 'currency_list', 'core_deps_status']: both(m, 'servicedir', m, {'names': []} if m == 'currency_list' else None)
a, b = ({d['name']: d for d in ask(s, 'servicedir', 'deployment_list')} for s in ('hero_router', ours))
compare('names of the deployments', sorted(a), sorted(b))
# Both have the lists of the `lab` they were built with.
older = [k for k in a if k in b and {s['name'] for s in a[k]['services']} != {s['name'] for s in b[k]['services']}]
for k in a:
    if k in b and k not in older: compare(f'deployment {k}', a[k], b[k])
print(f'built with other lists of {older}: not compared'); assert len(older) < len(a) / 2
for s in ['core', 'base', 'test_nope']: both(f'deployment {s}', 'servicedir', 'deployment_get', {'name': s})
for s in ['hero_db', 'test_nope']: both(f'entry {s}', 'servicedir', 'entry_get', {'name': s})
a, b = (ask(s, 'servicedir', 'catalog_get') for s in ('hero_router', ours))
compare('names of the catalog', [e['name'] for e in a['entries']], [e['name'] for e in b['entries']])
state_of = ('state', 'pid', 'restarts', 'error')
moved = []
theirs = {e['name']: e for e in b['entries']}
for x in a['entries']:
    y = theirs.get(x['name'], {})
    if x != y and all(x[k] == y.get(k) for k in x if k not in state_of): moved.append(x['name'])
    else: compare(f"catalog {x['name']}", x, y)
assert len(moved) <= 2, moved
compare('manifests that cannot be read', sorted(w.split(': ')[0] for w in a['warnings']), sorted(w.split(': ')[0] for w in b['warnings']))
for q in [{}, {'query': 'router'}, {'tag': 'core'}, {'deployment': 'core'}, {'local': True, 'offset': 10, 'limit': 5}, {'state': 'not_installed', 'limit': 500}, {'deployment': 'test_nope'}]:
    both(f'page {q}', 'servicedir', 'catalog_page', {'args': q}, lambda x: x if isinstance(x, str) else (x['total'], x['counts'], [e['name'] for e in x['entries']]))
both('no job', 'servicedir', 'job_get', {'job_id': 'test_nope'}); both('no jobs', 'servicedir', 'action_run', {'request': {'names': [], 'action': 'stop'}})
both('no bulk of the core', 'servicedir', 'action_run', {'request': {'names': ['test_nope', 'hero_db'], 'action': 'stop'}})
both('no such action', 'servicedir', 'action_run', {'request': {'names': ['test_nope'], 'action': 'refresh'}})
for what, pick, a, b in asked: compare(what, pick(a.result()), pick(b.result()))
print(f'{same} the same, {bad} not'); sys.exit(1 if bad else 0)
P
