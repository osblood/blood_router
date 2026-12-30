#!/usr/bin/env bash
# This router and two others over the network between Heroes; nodes.sh starts what they need. One is the hero_router in Rust
# of this account: it is only asked what it refuses, or an echo. The other is a second one of ours, which gives rights.
set -euo pipefail
BIN=$1 SERVICE=$2 OTHER=$3
good=0
call() { timeout 60 "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
far() { timeout 60 "$BIN" call "$OTHER" "$@" 2>&1 || true; }
is() {
  if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:600}"; exit 1; fi
}
DOOR=$HOME/hero/var/sockets/local/$SERVICE/rpc.sock
RUST=$HOME/hero/var/sockets/local/hero_router/rpc.sock
get() { curl -sS -m 60 --unix-socket "$DOOR" "$@" 2>&1 || true; }
rpc() { local at=$1 body=$2; shift 2; get "http://localhost$at" -H 'content-type: application/json' -d "$body" "$@"; }
q() { printf '{"jsonrpc":"2.0","id":7,"method":"%s","params":%s}' "$1" "${2:-{\}}"; }
MARK=$(date +%s%N | tail -c 9)

is "its node is in use" "$(call mycelium node_enable)" "a['enabled'] and len(a['node_pubkey']) == 64 and a['peer_count'] >= 1 and a['node_ip'].startswith('5')"
US=$(call mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
IP=$(call mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_ip"])')
THEM=$("$BIN" call hero_router mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
is "its peers and ways" "$(call mycelium peer_list)" "len(a) >= 1 and a[0]['state'] == 'alive'"
is "its ways" "$(call mycelium route_list)" "len(a['routes']) >= 1 and all(r['selected'] in (True, False) for r in a['routes'])"
is "a key by its address" "$(call mycelium address_resolve "{\"ip\":\"$IP\"}")" "a == '$US'"
THEIRS=$("$BIN" call hero_router mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_ip"])')
is "and theirs" "$(call mycelium address_resolve "{\"ip\":\"$THEIRS\"}")" "a == '$THEM'"
is "not an address of the network" "$(call mycelium address_resolve '{"ip":"192.168.1.1"}')" "'is not a mycelium overlay address (400::/7)' in a"
is "a way measured, to the router in Rust" "$(call mycelium net_test "{\"req\":{\"destination\":\"$THEM\",\"payload_bytes\":65536}}")" "a['reachable'] and a['payload_bytes'] == 65536 and a['rtt_ms'] < 5000 and a['throughput_mbps'] > 0"
is "the way to ourselves is none" "$(call mycelium net_test "{\"req\":{\"destination\":\"$US\",\"payload_bytes\":10}}")" "not a['reachable'] and 'is this node itself' in a['error']"
is "and from there to us" "$("$BIN" call hero_router mycelium net_test "{\"req\":{\"destination\":\"$US\",\"payload_bytes\":65536}}")" "a['reachable'] and a['payload_bytes'] == 65536"

ROW=$(call remoting remote_router_set "{\"data\":{\"pubkey\":\"$THEM\",\"name\":\"test-rust-$MARK\",\"ui_source_local\":false}}" | tr -d '"')
is "the other one of ours has a node too" "$(far mycelium node_enable)" "a['enabled'] and a['node_pubkey'] != '$US'"
FAR=$(far mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
SELF=$(call remoting remote_router_set "{\"data\":{\"pubkey\":\"$FAR\",\"name\":\"test-far-$MARK\",\"ui_source_local\":false}}" | tr -d '"')
R=/test-rust-$MARK
O=/test-far-$MARK
sleep 3.2
is "the other router says what we may not" "$(rpc $R/hero_router/api/router/rpc "$(q router_info)")" "a['status'] == 403 and 'has no access to hero_router/router/router_info' in a['error']"
is "and so for a page" "$(get http://localhost$R/hero_proc/ui/)" "a['status'] == 403"
is "and for a stream" "$(get "http://localhost$R/hero_proc/api/logs/events?job_sid=x" -H 'accept: text/event-stream')" "a['status'] == 403"
is "who am I there" "$(get http://localhost$R/auth/whoami)" "isinstance(a, dict) and 'error' not in a"
is "what a name leads to" "$(get http://localhost$R/)" "a['destination'] == '$THEM' and a['rpc'] == '$R/<service>/api/<domain>/rpc'"
is "its MCP does not cross" "$(get -o /dev/null -w '%{http_code}' http://localhost$R/hero_proc/mcp -d '{}')" "a == 501"
is "a call that says for whom" "$(rpc /local/hero_router/api/router/rpc "{\"jsonrpc\":\"2.0\",\"id\":7,\"destination\":\"$THEM\",\"method\":\"router_info\",\"params\":{}}")" "a['status'] == 403"
is "not by an address" "$(rpc /local/hero_router/api/router/rpc '{"jsonrpc":"2.0","id":7,"destination":"400::1","method":"router_info","params":{}}')" "a['status'] == 400 and 'not an IPv6 address' in a['error']"
is "nor twice" "$(rpc $R/hero_router/api/router/rpc "{\"jsonrpc\":\"2.0\",\"id\":7,\"destination\":\"$THEM\",\"method\":\"router_info\",\"params\":{}}")" "a['status'] == 400 and 'remove the \`destination\` field' in a['error']"

# The router in Rust asks us. Nothing is stored there for it: the call itself says where it goes.
from_rust() { curl -sS -m 60 --unix-socket "$RUST" http://localhost/local/hero_router/api/router/rpc -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"destination\":\"$US\",\"method\":\"$1\",\"params\":{}}"; }
is "a key without rights is refused" "$(from_rust router_info)" "'has no access to hero_router/router/router_info' in str(a)"
GRANT=$(call remoting access_grant_set "{\"data\":{\"subject\":\"$THEM\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"router\",\"method\":\"router_info\"}]}}" | tr -d '"')
is "with the right it gets our answer" "$(from_rust router_info)" "a['id'] == 7 and a['result']['pid'] > 1"
is "and no other method" "$(from_rust router_status)" "'has no access to hero_router/router/router_status' in str(a)"

# The other one of ours, which may give rights.
is "nor may we, without a right" "$(rpc $O/hero_proc/api/system/rpc "$(q ping)")" "a['status'] == 403"
OWN=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"access\":[{\"service\":\"hero_proc\",\"domain\":\"*\",\"method\":\"*\"},{\"service\":\"hero_router\",\"domain\":\"router\",\"method\":\"*_get\"},{\"service\":\"hero_router\",\"domain\":\"aimodels\",\"method\":\"*\"},{\"service\":\"hero_router\",\"domain\":\"ui\",\"method\":\"bundle\"}]}}" | tr -d '"')
is "a call goes and comes" "$(rpc $O/hero_proc/api/system/rpc "$(q ping)")" "a['id'] == 7 and 'result' in a"
is "more calls in one" "$(rpc $O/hero_proc/api/system/rpc "[$(q ping),$(q nope)]")" "len(a) == 2 and 'result' in a[0] and 'error' in a[1]"
is "a call without a method" "$(rpc $O/hero_proc/api/system/rpc '{"id":1}')" "a['status'] == 400 and a['error'] == 'a JSON-RPC call names its method'"
is "the definitions are the same" "$([ "$(get http://localhost$O/hero_proc/api/jobs/openrpc.json | sha256sum)" = "$(get http://localhost/local/hero_proc/api/jobs/openrpc.json | sha256sum)" ] && echo '"same"' || get http://localhost$O/hero_proc/api/jobs/openrpc.json | head -c 300)" "a == 'same'"
BIG=$(get http://localhost/local/hero_router/ui/ | grep -oE '[^" ]*\.wasm' | head -1 || true)
if [ -n "$BIG" ]; then
  NAME=${BIG##*/ui/}; NAME=${NAME#./}
  is "a page in many pieces is the same" "$([ "$(get http://localhost$O/hero_router/ui/$NAME | sha256sum)" = "$(get http://localhost/local/hero_router/ui/$NAME | sha256sum)" ] && get http://localhost$O/hero_router/ui/$NAME -o /dev/null -w '%{size_download}')" "a > 1048576"
  is "a piece that was asked for" "$(get http://localhost$O/hero_router/ui/$NAME -H 'range: bytes=10-29' -o /dev/null -w '[%{http_code},%{size_download}]')" "a == [206, 20]"
else echo "skip  a big page: hero_router has no pages in this account"; fi
ID=test_far_$MARK
EVENTS=$(curl -sSN -m 20 --unix-socket "$DOOR" "http://localhost$O/hero_router/api/aimodels/events?call_id=$ID" & sleep 1; far aimodels ai_chat_start "{\"req\":{\"name\":\"test_nowhere\",\"call_id\":\"$ID\",\"messages\":[{\"role\":\"user\",\"content\":\"x\",\"tool_call_id\":\"\"}]}}" >/dev/null; wait)
is "a stream, live, from there" "$(printf %s "$EVENTS" | python3 -c 'import json,sys; print(json.dumps([json.loads(l[6:])["event"] for l in sys.stdin if l.startswith("data: ")]))')" "len(a) >= 1 and a[-1] in ('chat.error', 'chat.failed', 'chat.done')"
is "a service there knows who asks" "$(get "http://localhost$O/hero_proc/api/logs/events?job_sid=x" -H 'accept: text/event-stream')" "'only this box itself and the administrators' in a"
is "no stream there" "$(get "http://localhost$O/hero_proc/api/nope/events" -H 'accept: text/event-stream' -o /dev/null -w '%{http_code}')" "a >= 400"

is "the calls are counted" "$(call usage usage_keys '{"q":{"direction":"in"}}')" "any(k['pubkey'] == '$THEM' and k['total']['denied'] >= 2 and k['total']['allowed'] >= 1 for k in a)"
is "where they went" "$(call usage usage_by_service "{\"q\":{\"direction\":\"out\",\"pubkey\":\"$THEM\"}}")" "any(t['target'] == 'hero_router/router/router_info' and t['counters']['denied'] >= 2 for t in a)"
is "by the hour" "$(call usage usage_detail "{\"q\":{\"direction\":\"in\",\"pubkey\":\"$THEM\"}}")" "len(a['hours']) == 48 and a['hours'][47]['counters']['calls'] + a['hours'][46]['counters']['calls'] == a['key']['total']['calls']"
is "the refused ones" "$(call usage usage_events '{"q":{"denied_only":true}}')" "len(a) >= 4 and all(e['status'] in (401, 403) for e in a) and sum('reason' in e for e in a) >= 3"
is "who called" "$(call usage caller_list)" "any(c['id'] == '$THEM' and c['label'] == 'test-rust-$MARK' and c['allowed'] >= 1 and c['top_targets'] for c in a)"

call remoting access_grant_delete "{\"sid\":\"$GRANT\"}" >/dev/null
far remoting access_grant_delete "{\"sid\":\"$OWN\"}" >/dev/null
for r in "$ROW" "$SELF"; do call remoting remote_router_delete "{\"sid\":\"$r\"}" >/dev/null; done
sleep 3.2
is "a name that is gone" "$(get -o /dev/null -w '%{http_code}' http://localhost$O/hero_proc/ui/)" "a == 404"
is "and the right too" "$(from_rust router_info)" "'has no access' in str(a)"
is "the node is not used any more" "$(call mycelium node_disable)$(call mycelium net_test "{\"req\":{\"destination\":\"$THEM\",\"payload_bytes\":10}}")" "'mycelium transport is disabled' in a and '\"enabled\":false' in a.replace(' ', '')"
echo "all $good steps good"
