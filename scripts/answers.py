#!/usr/bin/env python3
"""What the router of this account says of everything that a takeover must keep, as one fingerprint for each question: no
value is written or shown. answers.py PROGRAM save FILE [SERVICE] | answers.py PROGRAM compare FILE [SERVICE]"""
import concurrent.futures, hashlib, json, os, subprocess, sys
ASK = """remoting info_get|remoting access_list|remoting remote_view_list|remoting access_grant_list_full|remoting admin_invite_list_full
remoting remote_router_list_full|remoting router_profile_list_full|users user_view_list|users user_list_full|secrets secret_key_list {"filter":{}}
secrets secret_list_full|sshkeys sshkey_list|droppool pool_list_full|droppool known_pool_list_full|droppool member_list_full
droppool pool_invitation_list_full|droppool store_config_list_full|aimodels ai_alias_list_full|aimodels ai_connection_list_full
aimodels ai_model_list_full|aimodels ai_role_list|deployer deploy_node_list_full|deployer deploy_pool_list_full|deployer deploy_record_list_full
deployer deploy_stack_list_full|mycelium config_get|mycelium node_status|signing master_list|signing chain_key_list {"chain":"stellar"}|signing bond_list
vault vault_list""".replace("\n", "|").split("|")
# What passes, or is seen anew after a start.
PASSING = {"state", "last_seen", "usage_in", "usage_out", "checked_at", "rtt_ms", "peer_count", "started_at", "uptime_secs", "listen_port", "online", "reachable", "version",
           "peers", "routes", "since", "heard_at", "about", "last_access", "last_used", "last_seen_at", "traffic", "free_mbytes", "generation"}
CONFIG_ONLY = {"mycelium node_status": {"node_pubkey", "address", "enabled", "mode"}}


def still(x, only=None):
    if isinstance(x, dict): return {k: still(v) for k, v in x.items() if k not in PASSING and v not in (None, [], "") and (only is None or k in only)}
    if isinstance(x, list): return sorted((still(v) for v in x), key=lambda v: json.dumps(v, sort_keys=True))
    return x


def ask(q):
    r = subprocess.run([sys.argv[1], "call", sys.argv[4] if len(sys.argv) > 4 else "hero_router", *q.split()], capture_output=True, text=True, timeout=30)
    if r.returncode: return [r.stderr.strip()[:12], -1]
    v = still(json.loads(r.stdout), CONFIG_ONLY.get(q))
    return [hashlib.sha256(json.dumps(v, sort_keys=True).encode()).hexdigest(), len(v) if isinstance(v, (list, dict)) else 1]


with concurrent.futures.ThreadPoolExecutor(8) as pool: now = dict(zip(ASK, pool.map(ask, ASK)))
if sys.argv[2] == "save":
    with os.fdopen(os.open(sys.argv[3], os.O_CREAT | os.O_TRUNC | os.O_WRONLY, 0o600), "w") as f: json.dump(now, f)
    print(len(now), "answers kept,", sum(1 for a in now.values() if a[1] < 0), "refused")
else:
    was = json.load(open(sys.argv[3]))
    other = [q for q in ASK if was[q] != now[q]]
    for q in other: print(f"OTHER {q}: {was[q][1]} parts before, {now[q][1]} after")
    print(len(ASK) - len(other), "the same,", len(other), "not")
    sys.exit(1 if other else 0)
