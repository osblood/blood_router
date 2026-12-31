#!/usr/bin/env bash
# This router and two others over the network between Heroes; nodes.sh starts what they need. One is the hero_router in Rust
# of this account: it is only asked what it refuses, or an echo. The other is a second one of ours, which gives rights.
set -euo pipefail
. "$(dirname "$0")/mac.sh"
NONE='{}'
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
q() { printf '{"jsonrpc":"2.0","id":7,"method":"%s","params":%s}' "$1" "${2:-$NONE}"; }
MARK=$(date +%s%N | tail -c 9)

is "its node is in use" "$(call mycelium node_enable)" "a['enabled'] and len(a['node_pubkey']) == 64 and a['peer_count'] >= 1 and a['node_ip'][0] in '45'"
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
is "is it there" "$(call vault vault_router_check "{\"key\":\"$THEM\"}")" "a['reachable'] and not a['own'] and a['rtt_ms'] >= 1 and a['name'] == 'test-rust-$MARK'"
is "one that nobody has is not" "$(call vault vault_router_check "{\"key\":\"$(printf '7e%.0s' $(seq 32))\"}")" "not a['reachable'] and a['error']"
is "its repositories are asked in Foundry" "$(call vault vault_foundry_remote "{\"key\":\"$THEM\"}")" "'ask Foundry itself' in a"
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

# Who is behind a key: the other side says it itself. Only what the network proved is believed: the key.
is "the router in Rust introduces itself" "$(curl -sS -m 60 --unix-socket "$RUST" http://localhost/local/hero_router/api/remoting/rpc -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"destination\":\"$US\",\"method\":\"introduce\",\"params\":{\"profile\":{\"name\":\" test rust \",\"person\":\"test\\u202eperson\",\"location\":\"$(printf 'x%.0s' $(seq 300))\"}}}")" "a['id'] == 7 and isinstance(a['result'], dict)"
is "and that is with its row" "$(call remoting remote_view_get "{\"pubkey\":\"$THEM\"}")" "a['about']['name'] == 'test rust' and a['about']['person'] == 'testperson' and len(a['about']['location']) == 200 and a['remote']['name'] == 'test-rust-$MARK'"
is "nobody introduces this Hero to itself" "$(call remoting introduce '{"profile":{"name":"x"}}')" "'this is for other routers' in str(a)"

# The other one of ours, which may give rights.
is "nor may we, without a right" "$(rpc $O/hero_proc/api/system/rpc "$(q ping)")" "a['status'] == 403"
OWN=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"access\":[{\"service\":\"hero_proc\",\"domain\":\"*\",\"method\":\"*\"},{\"service\":\"hero_router\",\"domain\":\"router\",\"method\":\"*_get\"},{\"service\":\"hero_router\",\"domain\":\"aimodels\",\"method\":\"*\"},{\"service\":\"hero_router\",\"domain\":\"ui\",\"method\":\"bundle\"}]}}" | tr -d '"')
is "we say who we are" "$(call remoting info_set '{"profile":{"name":"test near","person":"test person","contact":"test contact '"$MARK"'"}}')" "a['profile']['person'] == 'test person'"
for _ in $(seq 40); do HEARD=$(far remoting remote_view_get "{\"pubkey\":\"$US\"}"); case $HEARD in *"test contact $MARK"*) break;; esac; sleep 0.5; done
is "and the other one of ours hears it" "$HEARD" "a['about']['name'] == 'test near' and a['about']['person'] == 'test person' and a['about']['contact'] == 'test contact $MARK'"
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

# Packed calls to a service of another Hero, over a socket of this one.
packed() { python3 "$(dirname "$0")/packed.py" "$@"; }
SOCKETS=$HOME/hero/var/sockets
idof() { "$BIN" services "$1" | awk -v m="$2" '$1 == m { print $2 }'; }
sess() { call sessions session_open_local "{\"req\":$1}" | python3 -c 'import json,sys; print(bytes(json.load(sys.stdin)["rpc_session"]).hex())'; }
PING=$(idof hero_proc system/ping) SECRET=$(idof hero_proc jobs/job_get)
is "a session for nothing there" "$(call sessions session_open_local "{\"req\":{\"service\":\"test\",\"hero\":\"test-far-$MARK\"}}")" "'name the services to call' in a"
is "and for a Hero nobody knows" "$(call sessions session_open_local '{"req":{"service":"test","hero":"test-nobody","clients":[{"service":"hero_proc","commit":[]}]}}')" "'knows no Hero' in a"
S1=$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]},{\"service\":\"hero_router\",\"commit\":[]}]}")
AT=$SOCKETS/test-far-$MARK/hero_proc/rpc_bin.sock
is "what its socket says" "$(packed "$AT" info)" "a['status'] == 0 and a['bytes'] > 9"
is "a packed call goes and comes" "$(packed "$AT" call "$S1" "$PING")" "a['status'] == 0"
is "a hundred, one after the other" "$(packed "$AT" call "$S1" "$PING" "" 100)" "a['status'] == 0 and a['times'] == 100"
# What runs there, in our catalog.
CAT="{\"loc\":{\"location\":\"test-far-$MARK\"}}"
is "its definitions are read" "$(call catalog location_rescan "$CAT")" "a['kind'] == 'remote' and a['state'] == 'ready' and a['services'] >= 1 and a['methods'] > 50"
is "a service of it" "$(call catalog catalog_service_get "{\"svc\":{\"location\":\"test-far-$MARK\",\"service\":\"hero_proc\"}}")" "a['location'] == 'test-far-$MARK' and a['live']"
is "a document of it is the one we have" "$([ "$(call catalog catalog_domain_openrpc "{\"dom\":{\"location\":\"test-far-$MARK\",\"service\":\"hero_proc\",\"domain\":\"system\"}}" | sha256sum)" = "$(call catalog catalog_domain_openrpc '{"dom":{"location":"local","service":"hero_proc","domain":"system"}}' | sha256sum)" ] && echo '"same"')" "a == 'same'"
is "nothing changed there" "$(call catalog location_check "{\"req\":{\"locations\":[\"test-far-$MARK\"]}}")" "len(a) == 1 and a[0]['error'] == '' and not a[0]['stale'] and a[0]['hash'] == a[0]['live_hash'] != ''"
is "a service that runs there" "$(call catalog catalog_service_wait "{\"req\":{\"location\":\"test-far-$MARK\",\"service\":\"hero_proc\",\"timeout_ms\":20000}}")" "a['service'] == 'hero_proc' and a['live']"
is "ours is not mixed with it" "$(call catalog location_list)" "[x['location'] for x in a].count('local') == 1 and 'test-far-$MARK' in [x['location'] for x in a]"
is "a Hero without a name here" "$(call catalog location_rescan '{"loc":{"location":"test-nobody"}}')" "'this router knows no Hero' in str(a)"
# A Hero that is not there, and many programs that ask about it and leave: that must not hold up the others.
DEAD=$(call remoting remote_router_set "{\"data\":{\"pubkey\":\"$(printf '7d%.0s' $(seq 32))\",\"name\":\"test-dead-$MARK\",\"ui_source_local\":false}}" | tr -d '"')
SD=$(sess "{\"service\":\"test\",\"hero\":\"test-dead-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]}]}")
python3 - "$SOCKETS/test-dead-$MARK/hero_proc/rpc_bin.sock" "$SD" "$PING" <<'P'
import socket, struct, sys
def ask(body):
    s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.sendall(struct.pack("<I", len(body)) + body); s.close()
for _ in range(60): ask(b"\x26\x01")
for _ in range(30): ask(b"\x22" + bytes.fromhex(sys.argv[2]) + bytes.fromhex(sys.argv[3]) + b"\x01")
P
T0=$(date +%s%N)
is "a Hero that is not there holds up nobody" "$(packed "$AT" call "$S1" "$PING" "" 20)" "a['status'] == 0 and a['times'] == 20"
is "and that was quick" "$(( ($(date +%s%N) - T0) / 1000000 ))" "a < 5000"
call remoting remote_router_delete "{\"sid\":\"$DEAD\"}" > /dev/null
is "an error of the service" "$(packed "$AT" call "$S1" "$SECRET" test_nobody_has_this)" "a['status'] != 0 and a['text']"
is "one of 5 MB, in pieces" "$(packed "$AT" call "$S1" "$SECRET" @5000000)" "(a['status'] == 1 or a['status'] == 4 and 'hero_proc refused hero_proc/' in a['text']) and a['text'] and 'large' not in a['text'] and 'piece' not in a['text']"
is "a method that is none" "$(packed "$AT" call "$S1" 0011223344556677)" "a['status'] == 14"
is "without a session" "$(packed "$AT" call "$(printf '0%.0s' $(seq 32))" "$PING")" "a['status'] == 3"
is "with one for this Hero" "$(packed "$AT" call "$(sess '{"service":"test"}')" "$PING")" "a['status'] == 4"
is "for a person who is none there" "$(packed "$AT" call "$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]}],\"user_key\":\"$(printf '7e%.0s' $(seq 20))\"}")" "$PING")" "a['status'] == 14 and 'not a device of that user' in a['text']"
is "for a visitor" "$(packed "$AT" call "$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]}],\"anonymous\":true}")" "$PING")" "a['status'] == 4"
is "its definitions" "$(packed "$AT" meta 1 | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["status"]))')" "a == 0"
is "what runs there" "$(call services metadata_list "{\"hero\":\"test-far-$MARK\"}")" "any(s['service'] == 'hero_proc' for s in a) and not any(s['service'] == 'hero_db' for s in a)"
is "what a service there carries" "$(call services metadata_file_list "{\"req\":{\"hero\":\"test-far-$MARK\",\"service\":\"hero_proc\"}}")" "any(f['path'].endswith('service.otoml') for f in a)"
is "one we may not ask" "$(call services metadata_openrpc "{\"req\":{\"hero\":\"test-far-$MARK\",\"service\":\"hero_db\"}}")" "'no such service for you' in a or 'does not offer' in a or 'no grant' in a"
# hero_router in Rust knows us not: it opens what is open to every key, and no more.
OPENLY=$(idof hero_router services/service_list) CLOSED=$(idof hero_router router/router_info)
S2=$(sess "{\"service\":\"test\",\"hero\":\"test-rust-$MARK\",\"clients\":[{\"service\":\"hero_router\",\"commit\":[]},{\"service\":\"hero_proc\",\"commit\":[]}]}")
AT2=$SOCKETS/test-rust-$MARK/hero_router/rpc_bin.sock
is "a packed call to the router in Rust" "$(packed "$AT2" call "$S2" "$OPENLY")" "a['status'] == 0 and a['bytes'] > 100"
is "and one it refuses" "$(packed "$AT2" call "$S2" "$CLOSED")" "a['status'] in (4, 14)"
is "a service it does not open" "$(packed "$SOCKETS/test-rust-$MARK/hero_proc/rpc_bin.sock" call "$S2" "$PING")" "a['status'] == 14 and a['text']"
is "what it carries itself" "$(call services metadata_file_list "{\"req\":{\"hero\":\"test-rust-$MARK\",\"service\":\"hero_router\"}}")" "any(f['path'] == 'services/hero_router/service.otoml' for f in a)"

is "the calls are counted" "$(call usage usage_keys '{"q":{"direction":"in"}}')" "any(k['pubkey'] == '$THEM' and k['total']['denied'] >= 2 and k['total']['allowed'] >= 1 for k in a)"
is "where they went" "$(call usage usage_by_service "{\"q\":{\"direction\":\"out\",\"pubkey\":\"$THEM\"}}")" "any(t['target'] == 'hero_router/router/router_info' and t['counters']['denied'] >= 2 for t in a)"
is "by the hour" "$(call usage usage_detail "{\"q\":{\"direction\":\"in\",\"pubkey\":\"$THEM\"}}")" "len(a['hours']) == 48 and a['hours'][47]['counters']['calls'] + a['hours'][46]['counters']['calls'] == a['key']['total']['calls']"
is "the refused ones" "$(call usage usage_events '{"q":{"denied_only":true}}')" "len(a) >= 4 and all(e['status'] in (401, 403) for e in a) and sum('reason' in e for e in a) >= 3"
is "who called" "$(call usage caller_list)" "any(c['id'] == '$THEM' and c['label'] == 'test-rust-$MARK' and c['allowed'] >= 1 and c['top_targets'] for c in a)"

# A port of this machine for the other one: under /local there stands what it has.
PORT=$(call remoting connection_open "{\"name\":\"test-far-$MARK\"}" | python3 -c 'import json,sys; a=json.load(sys.stdin); print(a["port"] if a["listening"] and a["url"] == "http://127.0.0.1:%d/local/" % a["port"] else a)')
at() { curl -sS -m 60 "$@" 2>&1 || true; }
is "a port for another Hero" "$PORT" "19000 <= a < 19900"
is "the same one again" "$(call remoting connection_open "{\"name\":\"test-far-$MARK\"}")" "a['port'] == $PORT and a['listening']"
is "and in the list" "$(call remoting connection_list)" "any(c['port'] == $PORT and c['pubkey'] == '$FAR' and c['listening'] for c in a)"
is "a call through it" "$(at http://127.0.0.1:$PORT/local/hero_proc/api/system/rpc -H 'content-type: application/json' -d "$(q ping)")" "a['id'] == 7 and 'result' in a"
is "it is them who say what we may" "$(at http://127.0.0.1:$PORT/local/hero_router/api/router/rpc -H 'content-type: application/json' -d "$(q router_status)")" "a['status'] == 403"
is "who am I, there" "[$(at http://127.0.0.1:$PORT/auth/whoami),$(get http://localhost$O/auth/whoami)]" "a[0] == a[1]"
is "a browser goes to its pages" "$(at -o /dev/null -w '["%{http_code}","%{redirect_url}"]' http://127.0.0.1:$PORT/)" "a == ['303', 'http://127.0.0.1:$PORT/local/hero_router/ui/']"
is "and from a name to the page of it" "$(at -o /dev/null -w '["%{http_code}","%{redirect_url}"]' "http://127.0.0.1:$PORT/local/hero_proc?a=1")" "a == ['303', 'http://127.0.0.1:$PORT/local/hero_proc/ui/?a=1']"
is "the page knows where it stands" "$(at http://127.0.0.1:$PORT/local/hero_router/ui/ | grep -c "/test-far-$MARK" || true)" "a == 0"
OURS_AT=$(call router router_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["tcp_listeners"][0].split(":")[-1])')
is "our own port stays ours" "$(at http://127.0.0.1:$OURS_AT/health)" "a['service'] == '$SERVICE'"
is "a name that is no address of this machine" "$(at -o /dev/null -w '%{http_code}' -H "host: example.com:$PORT" http://127.0.0.1:$PORT/local/hero_proc/api/system/rpc -d "$(q ping)")" "a == 403"

far remoting access_grant_delete "{\"sid\":\"$OWN\"}" >/dev/null

text() { python3 -c 'import json,sys
v = json.load(sys.stdin)
for k in sys.argv[1:]: v = v[int(k)] if isinstance(v, list) else v[k]
print(v)' "$@"; }
# Messages: from us to the other one, on topics with a name of this test.
T=test.$MARK
b() { printf %s "$1" | base64 -w0; }
send() { call messages message_publish "{\"req\":{\"destination\":\"$1\",\"topic\":\"$2\",\"payload\":\"$(b "$3")\",\"reply_timeout_secs\":${4:-0}}}"; }
take() { far messages message_receive "{\"req\":{\"topic\":\"$T\",\"timeout_secs\":${1:-0},\"peek\":${2:-false}}}"; }
state() { call messages message_status "{\"message_id\":\"$1\"}"; }
is "a topic of the router itself" "$(call messages topic_subscribe '{"topic":"hero.rpc"}')$(send "$FAR" hero.drop.x y)" "a.count('is reserved: the router reads it itself') == 2"
is "not to an address" "$(send "400::1" "$T" x)" "'not an IPv6 address (400::1)' in a"
is "somebody asks for a topic" "$(far messages topic_subscribe "{\"topic\":\"$T\"}")" "a == ['$T']"
is "and we may not write there" "$(send "$FAR" "$T" x 10)" "'destination router refused the message (no grant for topic)' in a"
ID=$(send "$FAR" "$T" x | text message_id); sleep 1
is "it says so later when nobody waits" "$(state "$ID")" "a['state'] == 'refused' and a['reason'].endswith('(no grant for topic)') and a['bytes_total'] == 1"
is "nobody at the router in Rust has the topic, and it says nothing" "$(send "$THEM" "$T" x 3)" "a['replied'] is False and len(a['message_id']) == 16"
WRITE=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"messages\",\"method\":\"*\"}]}}" | tr -d '"')
ID=$(send "$FAR" "$T" "hello there" | text message_id); sleep 1
is "with the right it arrives" "$(state "$ID")" "a['state'] in ('received', 'read') and a['bytes_acked'] == 11 and a['deadline'] > a['created']"
is "to look at it" "$(take 2 true)" "a['found'] and a['message']['message_id'] == '$ID' and a['message']['source_pubkey'] == '$US' and a['message']['topic'] == '$T' and a['message']['payload'] == '$(b "hello there")'"
is "to take it" "$(take 2)" "a['found'] and a['message']['message_id'] == '$ID'"
is "once" "$(take)" "a['found'] is False"
is "a question and its answer" "$( (sleep 1; Q=$(take 5 | text message message_id); far messages message_reply "{\"req\":{\"message_id\":\"$Q\",\"payload\":\"$(b "an answer")\"}}" >/dev/null) & send "$FAR" "$T" "a question" 15; wait)" "a['replied'] and a['reply'] == '$(b "an answer")'"
is "an answer to nothing" "$(far messages message_reply '{"req":{"message_id":"0123456789abcdef","payload":""}}')" "'-32002' in a"
EVENTS=$(curl -sSN -m 5 --unix-socket "$HOME/hero/var/sockets/local/$OTHER/rpc.sock" "http://localhost/local/$OTHER/api/messages/events?topic=$T" 2>/dev/null & sleep 1.5; send "$FAR" "$T" "live" >/dev/null; wait)
is "who watches sees it at once" "$(printf %s "$EVENTS" | python3 -c 'import json,sys; print(json.dumps([json.loads(l[6:]) for l in sys.stdin if l.startswith("data: ")]))')" "len(a) == 1 and a[0]['payload'] == '$(b live)' and a[0]['source_pubkey'] == '$US'"
is "and then it does not wait" "$(take)" "a['found'] is False"
is "the counts" "$(far messages topic_list)" "any(t['topic'] == '$T' and t['delivered'] >= 3 and t['refused'] >= 2 and t['queued'] == 0 for t in a)"
is "a topic that is given up" "$(far messages topic_unsubscribe "{\"topic\":\"$T\"}")$(send "$FAR" "$T" x 10)" "a.startswith('[]') and 'unavailable: no subscriber for topic' in a"
far remoting access_grant_delete "{\"sid\":\"$WRITE\"}" >/dev/null

# Pairing. We become an admin of the other one with a password of it, with an invite, and as the person who owns this Hero.
con() { call remoting pairing_connect "{\"req\":{\"pubkey\":\"$1\",\"secret\":\"$2\",\"device\":\"test device\"}}"; }
mine() { rpc $O/hero_router/api/remoting/rpc "$(q access_mine)"; }
is "nothing to pair with before a password" "$(far remoting pairing_code_show)$(con "$FAR" 0123456789ABCDEFGHJKMNPQRSTVWXYZ)" "'code' not in a.split('}')[0].replace('null','') .replace('\"code\"','') and 'pairing refused: check that the pairing secret is valid' in a"
is "not with ourselves" "$(con "$US" x)" "'own key; use \`local\` instead' in a"
is "the router in Rust reads our words and refuses" "$(con "$THEM" 0123456789ABCDEFGHJKMNPQRSTVWXYZ)" "'pairing refused: check that the pairing secret is valid' in a"
CODE=$(far remoting pairing_code_new | text code)
is "a wrong password" "$(con "$FAR" "0${CODE:1}x")" "'pairing refused' in a"
is "a password makes us an admin there" "$(con "$FAR" "${CODE:0:9}-${CODE:9}")" "a['remote']['name'] == 'test-far-$MARK' and a['state']['reachable'] and a['state']['granted']['role'] == 'admin'"
is "and only once" "$(con "$FAR" "$CODE")" "'pairing refused' in a"
is "what it noted" "$(far remoting pairing_history)" "a[0]['outcome'] == 'used' and a[0]['device'] == 'test device'"
is "the right of it" "$(far remoting access_list)" "any(g['subject'] == '$US' and g['admin'] and g['granted_by'] == 'router' and g['note'] == 'paired test device' and g.get('expires_at') is None for g in a)"
is "an admin may ask it" "$(rpc $O/hero_router/api/router/rpc "$(q router_info)")" "a['result']['pid'] > 1"
drop() { local g; g=$(far remoting access_list | python3 -c "import json,sys; print(next(g['sid'] for g in json.load(sys.stdin) if g['subject'] == '$US'))"); far remoting access_grant_delete "{\"sid\":\"$g\"}" >/dev/null; }
drop
is "and may not when that is taken" "$(mine)" "a['result']['role'] != 'admin'"
# A key may try five times at once, and then once a second.
sleep 6
INVITE=$(far remoting admin_invite_new "{\"req\":{\"name\":\"test-$MARK\",\"ttl_secs\":600,\"max_uses\":1,\"grant_ttl_secs\":3600}}")
is "an invite" "$INVITE" "a['invite']['state'] == 'open' and len(a['secret']) == 27"
is "lets us in" "$(con "$FAR" "$(printf %s "$INVITE" | text secret)")" "a['state']['granted']['role'] == 'admin'"
is "for an hour" "$(far remoting access_list)" "any(g['subject'] == '$US' and g['admin'] and g.get('expires_at') and g['invite_sid'] == '$(printf %s "$INVITE" | text invite sid)' for g in a)"
is "and nobody after that" "$(con "$FAR" "$(printf %s "$INVITE" | text secret)")" "'pairing refused' in a"
is "it is used up" "$(far remoting admin_invite_get "{\"sid\":\"$(printf %s "$INVITE" | text invite sid)\"}")" "a['state'] == 'used_up' and a['uses'] == 1 and a['last_key'] == '$US'"
far remoting admin_invite_delete "{\"sid\":\"$(printf %s "$INVITE" | text invite sid)\"}" >/dev/null
drop

sleep 4
# A person: a master and a working key here, its user as admin here, and as a user there.
is "nobody owns this Hero yet" "$(call users user_connect_to "{\"router_key\":\"$FAR\"}")" "'this Hero has no admin user' in a"
M=$(call signing master_create "{\"req\":{\"label\":\"test_n_$MARK\",\"user_ids\":[\"Test Person <test@example.com>\"],\"passphrase\":\"test pass\",\"kdf\":{\"kdf_memory_kib\":1024,\"kdf_iterations\":1,\"kdf_parallelism\":1}}}" | tr -d '"')
PERSON=$(call signing master_get "{\"id\":\"$M\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["public_fingerprint"].lower())')
OWNER=$(call users user_set "{\"data\":{\"user_key\":\"$PERSON\",\"name\":\"test person\",\"admin\":true}}" | tr -d '"')
is "without a working key it cannot sign" "$(call users user_connect_to "{\"router_key\":\"$FAR\"}")" "'holds no working key of an admin user' in a"
call signing master_unlock "{\"req\":{\"id\":\"$M\",\"passphrase\":\"test pass\"}}" >/dev/null
call signing working_create "{\"req\":{\"master_id\":\"$M\",\"purpose\":\"sign\",\"provider\":\"software_vault\",\"label\":\"test_n_$MARK\"}}" >/dev/null
ENR=$(call signing working_enrollment_list "{\"master_id\":\"$M\"}" | text 0 id)
is "a working key" "$(call signing working_approve "{\"req\":{\"enrollment_id\":\"$ENR\",\"confirm\":true}}")" "a is True"
is "known there by name only" "$(call users user_connect_to "{\"router_key\":\"$FAR\"}")" "a['user_key'] == '$PERSON' and a['admitted'] is False and a['admin'] is False"
is "it is no admin there" "$(mine)" "a['result']['role'] != 'admin'"
THERE=$(far users user_set "{\"data\":{\"user_key\":\"$PERSON\",\"name\":\"test person\",\"admin\":true}}" | tr -d '"')
is "its device is theirs when they become a user" "$(far users user_view_get "{\"user_key\":\"$PERSON\"}")" "'$US' in str(a)"
is "and is an admin" "$(mine)" "a['result']['role'] == 'admin'"
is "to connect again is good" "$(call users user_connect_out "{\"name\":\"test-far-$MARK\"}")" "a['admitted'] and a['admin'] and a['user_key'] == '$PERSON'"
is "a device that was removed" "$(far users user_device_remove "{\"req\":{\"user_key\":\"$PERSON\",\"router_key\":\"$US\"}}")$(call users user_connect_to "{\"router_key\":\"$FAR\"}")" "'this device was removed from this person; pair it again' in a"
is "no connecting without a key of a router" "$(call users user_connect '{"req":{"certificate":"x","statement":"x","signature":"x"}}')" "'carries no router key to connect' in a"
is "words of nobody" "$(rpc $O/hero_router/api/users/rpc "$(q user_connect '{"req":{"certificate":"x","statement":"hero-connect v1\nmycelium=1","signature":"x"}}')")" "a['error']['code'] == -32001"

# A new device of this person: a link key shown on one side and scanned on the other.
CERT=$(call signing person_certificate "{\"person\":\"$PERSON\"}")
bond() { far signing bond_list | python3 -c "import json,sys; print(json.dumps(next(b for b in json.load(sys.stdin) if b['bond_id'] == '$1')))"; }
offer() { far signing bond_offer "{\"req\":{\"role\":\"joiner\",\"device\":\"test phone\"}}"; }
connect() { call signing bond_connect "{\"req\":{\"link_key\":\"$1\",\"role\":\"approver\",\"device\":\"test desk\",\"person\":\"$PERSON\"}}"; }
LINK=$(offer); KEY=$(printf %s "$LINK" | text link_key); B=$(printf %s "$LINK" | text bond_id)
is "a link key is shown" "$LINK" "a['link_key'].startswith('hero-link:v1:$FAR:') and len(a['bond_id']) == 32"
is "a link key that is not whole" "$(connect "${KEY%?}")" "'copied incompletely' in a"
V=$(connect "$KEY")
is "scanned, and it asks for a yes" "$V" "a['stage'] == 'enrolled' and a['action'] == 'confirm' and a['peer_device'] == 'test phone' and len(a['code']) == 6"
is "the same six digits there" "$(bond "$B")" "a['code'] == '$(printf %s "$V" | text code)' and a['person'] == '$PERSON' and a['action'] == 'wait'"
is "a link key works once" "$(connect "$KEY")" "'already used here' in a"
is "no yes without a person" "$(call signing bond_confirm "{\"req\":{\"bond_id\":\"$B\",\"approve\":true}}")" "'needs confirm = true' in a"
is "a yes" "$(call signing bond_confirm "{\"req\":{\"bond_id\":\"$B\",\"approve\":true,\"confirm\":true,\"heroes\":[{\"name\":\"test desk\",\"router_key\":\"$US\"}]}}")" "a['stage'] == 'done' and a['working_expires_at'] != ''"
V=$(bond "$B"); W1=$(printf %s "$V" | text working_id)
is "the other device has its key" "$V$(far signing working_get "{\"id\":\"$W1\"}")" "'\"stage\": \"done\"' in a and '$US' in a and '\"status\":\"active\"' in a.replace(': ', ':')"

# The other way round: the side with the master shows the key.
LINK=$(call signing bond_offer "{\"req\":{\"role\":\"approver\",\"device\":\"test desk\",\"person\":\"$PERSON\"}}"); B=$(printf %s "$LINK" | text bond_id)
is "scanned by the new device" "$(far signing bond_connect "{\"req\":{\"link_key\":\"$(printf %s "$LINK" | text link_key)\",\"device\":\"test phone\"}}")" "a['stage'] == 'enrolled' and a['role'] == 'joiner'"
is "it waits" "$(far signing bond_sync "{\"bond_id\":\"$B\"}")" "a['stage'] == 'enrolled'"
is "said yes" "$(call signing bond_confirm "{\"req\":{\"bond_id\":\"$B\",\"approve\":true,\"confirm\":true,\"validity_secs\":3600}}")" "a['stage'] == 'approved'"
V=$(far signing bond_sync "{\"bond_id\":\"$B\"}"); W2=$(printf %s "$V" | text working_id)
is "it asks, and has it" "$V" "a['stage'] == 'done' and a['working_expires_at'] != ''"
is "both know" "$(call signing bond_sync "{\"bond_id\":\"$B\"}")" "a['stage'] == 'done'"

LINK=$(offer); B=$(printf %s "$LINK" | text bond_id); connect "$(printf %s "$LINK" | text link_key)" >/dev/null; W=$(bond "$B" | text working_id)
is "a no" "$(call signing bond_confirm "{\"req\":{\"bond_id\":\"$B\",\"reason\":\"not mine\"}}")" "a['stage'] == 'refused' and a['reason'] == 'not mine'"
is "is told, and the key is gone" "$(bond "$B")$(far signing working_get "{\"id\":\"$W\"}")" "'not mine' in a and 'not found' in a"
LINK=$(offer); B=$(printf %s "$LINK" | text bond_id); connect "$(printf %s "$LINK" | text link_key)" >/dev/null
is "one can stop" "$(call signing bond_cancel "{\"bond_id\":\"$B\"}")$(bond "$B")" "a.count('cancelled') >= 2 and 'cancelled by test desk' in a"

# A guest Hero: a key for an hour, asked for by the one that starts it.
LINK=$(far signing bond_offer "{\"req\":{\"role\":\"joiner\",\"device\":\"test pool\",\"guest\":true,\"site\":\"test site\",\"site_url\":\"https://test.example\"}}"); B=$(printf %s "$LINK" | text bond_id)
is "a guest bond" "$(connect "$(printf %s "$LINK" | text link_key)")" "a['guest'] and a['stage'] == 'open' and a['site_url'] == 'https://test.example'"
E=$(far signing working_enroll_remote "{\"req\":{\"certificate\":$(printf %s "$CERT" | python3 -c 'import json,sys; t=sys.stdin.read(); print(t if t.startswith("\"") else json.dumps(t))'),\"label\":\"test_guest_$MARK\",\"guest\":true}}"); W3=$(printf %s "$E" | text working_id)
is "its request is handed over" "$(far signing bond_enrollment_set "{\"req\":{\"bond_id\":\"$B\",\"enrollment\":$(printf %s "$E" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["enrollment"]))')}}")" "a['stage'] == 'enrolled'"
is "and read" "$(call signing bond_sync "{\"bond_id\":\"$B\"}")" "a['stage'] == 'enrolled' and a['action'] == 'confirm'"
is "a yes for a guest" "$(call signing bond_confirm "{\"req\":{\"bond_id\":\"$B\",\"approve\":true,\"confirm\":true}}")" "a['stage'] == 'approved'"
is "it works as a guest" "$(far signing working_activate_guest "{\"certificate\":$(bond "$B" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["certificate"]))')}")" "'$W3' in str(a)"
call signing bond_cancel "{\"bond_id\":\"$B\"}" >/dev/null

# A key asked for through a sealed talk.
pin() { far signing remote_master_add "{\"req\":{\"label\":\"test person\",\"certificate\":$(printf %s "$CERT" | python3 -c 'import json,sys; t=sys.stdin.read(); print(t if t.startswith("\"") else json.dumps(t))'),\"router_pubkey\":\"$1\"}}" >/dev/null; }
far signing remote_master_remove "{\"fingerprint\":\"$PERSON\"}" >/dev/null; pin "$US"
TALK=$(call remoting access_grant_set "{\"data\":{\"subject\":\"$FAR\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"signing\",\"method\":\"*\"}]}}" | tr -d '"')
W4=$(far signing remote_device_create "{\"req\":{\"master_fingerprint\":\"$PERSON\",\"provider\":\"software_vault\",\"label\":\"test_talk_$MARK\",\"tags\":[\"test\"],\"validity_secs\":7200}}" | tr -d '"')
IN=$(call signing remote_incoming_list | python3 -c "import json,sys; print(json.dumps(next(r for r in json.load(sys.stdin) if r['label'] == 'test_talk_$MARK')))")
is "a request came, with a code" "$IN" "a['peer'] == '$FAR' and a['status'] == 'pending' and len(a['sas']) == 9"
is "not decided yet" "$(far signing remote_device_sync "{\"working_id\":\"$W4\"}")" "a['status'] == 'pending_approval' and 'not decided' in a['message']"
is "the master says yes" "$(call signing remote_incoming_decide "{\"req\":{\"id\":\"$(printf %s "$IN" | text id)\",\"approve\":true,\"confirm\":true}}")" "a is True"
is "the device believes its signature" "$(far signing remote_device_sync "{\"working_id\":\"$W4\"}")$(far signing working_get "{\"id\":\"$W4\"}")" "'approved by the master' in a and 'active' in a"
is "a decision is made once" "$(call signing remote_incoming_decide "{\"req\":{\"id\":\"$(printf %s "$IN" | text id)\",\"confirm\":true}}")" "'already decided' in a"
call remoting access_grant_delete "{\"sid\":\"$TALK\"}" >/dev/null
W5=$(far signing remote_device_create "{\"req\":{\"master_fingerprint\":\"$PERSON\",\"provider\":\"software_vault\",\"label\":\"test_shut_$MARK\"}}" | tr -d '"')
is "without a right nobody asks for a key" "$(far signing remote_device_send "{\"working_id\":\"$W5\"}")" "a['status'] == 'pending_approval' and 'has no access to hero_router/signing/remote_hello' in a['message']"
far signing working_delete "{\"id\":\"$W5\"}" >/dev/null

# A group of Heroes that share secrets. The key goes between them; the files need a repository that no test makes.
has_group() { call secrets secret_share_status; }
is "nobody shares yet" "$(has_group)$(far secrets secret_share_status)" "a.count('\"on\":false') == 2"
is "a yes is needed" "$(call secrets secret_share_add "{\"req\":{\"router_key\":\"$FAR\",\"name\":\"far\"}}")" "'confirm=true' in a"
is "not with itself" "$(call secrets secret_share_add "{\"req\":{\"router_key\":\"$US\",\"name\":\"us\",\"confirm\":true}}")" "'that is this Hero itself' in a"
share() { call secrets secret_share_add "{\"req\":{\"router_key\":\"$FAR\",\"name\":\"test far\",\"confirm\":true}}"; }
is "one that gave no right is no member" "$(share)$(has_group)" "'has no access' in a and '\"on\":false' in a"
S1=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"signing\",\"method\":\"*\"}]}}" | tr -d '"')
is "only an admin brings a Hero in" "$(share)$(has_group)" "'only an admin of this Hero' in a and '\"on\":false' in a"
far remoting access_grant_delete "{\"sid\":\"$S1\"}" >/dev/null
S1=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"admin\":true,\"access\":[]}}" | tr -d '"')
S2=$(call remoting access_grant_set "{\"data\":{\"subject\":\"$FAR\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"signing\",\"method\":\"*\"}]}}" | tr -d '"')
share >/dev/null
is "a group of two" "$(has_group)" "a['on'] and a['epoch'] == 1 and len(a['members']) == 2 and [m['given'] for m in a['members']] == [True, True] and [m['router_key'] for m in a['members'] if m['keeper'] and m['own']] == ['$US']"
is "it says what is missing" "$(has_group)" "'is not there, and only hero_router makes one' in a['error']"
is "the other one knows its keeper" "$(far secrets secret_share_status)" "a['on'] and [m['router_key'] for m in a['members'] if m['keeper']] == ['$US'] and [m['router_key'] for m in a['members'] if m['own']] == ['$FAR']"
is "only the keeper changes it" "$(far secrets secret_share_add "{\"req\":{\"router_key\":\"$THEM\",\"name\":\"x\",\"confirm\":true}}")" "'started this group' in a"
is "not twice" "$(share)" "'a member already' in a"
is "no clash" "$(call secrets secret_share_conflicts)$(call secrets secret_share_resolve '{"req":{"key":"TEST_NONE","keep":"mine"}}')" "a.startswith('[]') and 'no conflict over' in a"
is "it leaves" "$(far secrets secret_share_leave '{"confirm":true}')$(far secrets secret_share_status)" "a.startswith('true') and '\"on\":false' in a"
is "and gets no next key" "$(has_group)" "a['on'] and a['epoch'] == 2 and len(a['members']) == 1"
share >/dev/null
is "in again" "$(far secrets secret_share_status)" "a['on'] and a['epoch'] == 2"
is "taken out" "$(call secrets secret_share_remove "{\"req\":{\"router_key\":\"$FAR\",\"confirm\":true}}")$(far secrets secret_share_status)" "a.startswith('[') and '\"on\":false' in a"
is "the keeper ends it" "$(call secrets secret_share_leave '{"confirm":true}')$(has_group)" "a.startswith('true') and '\"on\":false' in a"
far remoting access_grant_delete "{\"sid\":\"$S1\"}" >/dev/null
call remoting access_grant_delete "{\"sid\":\"$S2\"}" >/dev/null

# A policy for other Heroes.
is "a policy is signed" "$(call signing policy_sign "{\"req\":{\"profile\":\"test_$MARK\",\"master_id\":\"$M\"}}")" "len(str(a)) > 20"
SIGNS=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"access\":[{\"service\":\"hero_router\",\"domain\":\"signing\",\"method\":\"policy_push\"}]}}" | tr -d '"')
call signing policy_targets_set "{\"req\":{\"targets\":[{\"destination\":\"$FAR\"},{\"destination\":\"$US\"}]}}" >/dev/null
is "one that does not know the master refuses it" "$(call signing policy_distribute "{\"req\":{\"profile\":\"test_$MARK\"}}")" "not a[0]['ok'] and 'unknown master' in a[0]['error'] and 'node itself' in a[1]['error']"
COPY=$(call signing master_export "{\"req\":{\"id\":\"$M\",\"passphrase\":\"test pass\",\"secret\":\"a long test secret of many words\"}}")
M2=$(far signing master_import "{\"req\":{\"envelope_b64\":$COPY,\"secret\":\"a long test secret of many words\"}}" | tr -d '"')
is "one that knows it takes it" "$(call signing policy_distribute "{\"req\":{\"profile\":\"test_$MARK\"}}")$(far signing policy_status "{\"profile\":\"test_$MARK\"}")" "'\"ok\":true' in a and '\"has_remote_layer\":true' in a"
is "but not twice" "$(call signing policy_distribute "{\"req\":{\"profile\":\"test_$MARK\"}}")" "'is not newer' in a[0]['error']"
call signing policy_targets_set "{\"req\":{\"targets\":[]}}" >/dev/null
far remoting access_grant_delete "{\"sid\":\"$SIGNS\"}" >/dev/null
far signing master_delete "{\"id\":\"$M2\"}" >/dev/null
for w in "$W1" "$W2" "$W3" "$W4"; do far signing working_revoke "{\"req\":{\"id\":\"$w\",\"reason\":\"retired\"}}" >/dev/null; is "a test key is gone" "$(far signing working_delete "{\"id\":\"$w\"}")" "a is True"; done
far signing remote_master_remove "{\"fingerprint\":\"$PERSON\"}" >/dev/null

CODE=$(far remoting pairing_code_new | text code)
is "a new password lets it in again" "$(con "$FAR" "$CODE" >/dev/null; call users user_connect_to "{\"router_key\":\"$FAR\"}")" "a['admitted'] and a['admin']"
far users user_delete "{\"sid\":\"$THERE\"}" >/dev/null
call users user_delete "{\"sid\":\"$OWNER\"}" >/dev/null
far remoting access_list | python3 -c "
import json, sys
for g in json.load(sys.stdin):
    if g['subject'] == '$US' and g.get('sid'): print(g['sid'])" | while read -r g; do far remoting access_grant_delete "{\"sid\":\"$g\"}" >/dev/null; done

call remoting access_grant_delete "{\"sid\":\"$GRANT\"}" >/dev/null
RIGHT=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"admin\":true,\"access\":[]}}" | tr -d '"')
# Its screens are copied here, at the port of that Hero too; at our own door those that are installed here come first.
APP=$(ls $HOME/hero/var/sockets/local | grep -x hero_proc)
is "its app at its port" "$(at http://127.0.0.1:$PORT/local/$APP/ui/ -L -H 'accept: text/html' -H 'sec-fetch-mode: navigate' | head -c 4000)" "'<head>' in a and 'href=\"' in a"
is "is copied" "$(call uicache ui_cache_list)" "('$APP', '$FAR', 1) in [(c['service'], c['remote'], c['files']) for c in a]"
FILE=$(at http://127.0.0.1:$PORT/local/$APP/ui/ -L -H 'accept: text/html' -H 'sec-fetch-mode: navigate' | grep -oE '[^" /]*\.(js|css|wasm)' | head -1)
LINK=$(at http://127.0.0.1:$PORT/local/$APP/ui/ -L -H 'accept: text/html' -H 'sec-fetch-mode: navigate' | grep -oE "(src|href)=\"[^\"]*$FILE" | head -1 | sed 's/^[a-z]*="//; s/^\.\///')
case $LINK in /*) ;; *) LINK=/local/$APP/ui/$LINK ;; esac
sums() { for h in "$@"; do at "http://127.0.0.1:$PORT$LINK" -H "$h" --compressed | sha256sum; done | sort -u | wc -l; }
is "a file comes the same each time" "$(sums 'x-a: 1' 'accept-encoding: br' 'accept-encoding: br' 'x-a: 1')" "a == 1"
is "it is kept, with its tag" "$(at "http://127.0.0.1:$PORT$LINK" -o /dev/null -w '%{http_code} ' -D - | grep -ci '^etag')$(call uicache ui_cache_list | python3 -c 'import json,sys; print(sum(c["files"] for c in json.load(sys.stdin) if c["service"] == "hero_proc"))')" "a >= 12"
is "a remote that is none" "$(call uicache ui_cache_clear_for '{"req":{"remote":"test_nobody"}}')" "a == 'error -32002: no remote named \`test_nobody\`'"
is "the copy is taken away" "$(call uicache ui_cache_clear_for "{\"req\":{\"remote\":\"test-far-$MARK\"}}")$(call uicache ui_cache_list)" "a.endswith('[]') and int(a[:-2]) >= 2"

# The other one of ours as a node of the deployer: only looked at, nothing is installed there.
dep() { call deployer "$@"; }
N=test-far-$MARK
is "a Hero that has joined is a node" "$(dep deploy_node_add "{\"req\":{\"name\":\"$N\",\"remote\":\"$N\"}}")" "a['node']['state'] == 'ready' and a['node']['pubkey'] == '$FAR'"
is "once" "$(dep deploy_node_add "{\"req\":{\"name\":\"$N\",\"remote\":\"$N\"}}")" "'exists' in a"
is "with labels" "$(dep deploy_node_update "{\"req\":{\"name\":\"$N\",\"labels\":{\"env\":\"test\"}}}")" "a['labels'] == {'env': 'test'}"
is "found by its label, and it answers" "$(dep deploy_node_probe '{"target":{"labels":{"env":"test"}}}')" "len(a) == 1 and a[0]['name'] == '$N' and a[0]['state'] == 'ready'"
is "its pane" "$(dep deploy_node_login "{\"req\":{\"target\":{\"nodes\":[\"$N\"]}}}")" "a[0]['url'].endswith('/$N/hero_proc/ui/')"
is "a tunnel needs SSH" "$(dep deploy_node_login "{\"req\":{\"target\":{\"nodes\":[\"$N\"]},\"mode\":\"forward\"}}")" "'has no SSH access' in a"
is "a stack that is none" "$(dep deploy "{\"req\":{\"target\":{\"nodes\":[\"$N\"]},\"stack\":\"test_nope\"}}")" "a.startswith('error') and 'test_nope' in a"
# hero_system_sal asks the real hero_router who calls, and that does not know the callers of this second router. One that checks refuses.
is "the engine of its machine" "$(dep deploy_parent_check "{\"parent\":\"$N\"}")" "a['sal_ok'] and (a['engine_ok'] or 'not reachable' in a['error'] or 'only this Hero itself and its administrators' in a['error'])"
is "it is no node any more" "$(dep deploy_node_remove "{\"req\":{\"name\":\"$N\"}}")$(dep deploy_node_list_full)" "a == 'null[]' or a == '[]' or a == []"

# Calls that wait must not hold up others, on either side: at the door, between the Heroes, and at the sockets of other Heroes.
WIDE=$(far remoting access_grant_set "{\"data\":{\"subject\":\"$US\",\"admin\":true,\"access\":[]}}" | tr -d '"')
sleep 3.2
SW=$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]},{\"service\":\"hero_router\",\"commit\":[]}]}")
is "80 calls to another Hero that wait hold up nobody" "$(python3 "$(dirname "$0")/waits.py" "$DOOR" "$SOCKETS" "test-far-$MARK" "$SW" "$(idof "$OTHER" catalog/catalog_service_wait)" "$PING")" "a['ended_well'] == a['calls'] == 80 and not a['not_well'] and max(a['slowest_ms'].values()) < 1000"

# A name that comes to mean another Hero: who holds a connection must not go on with the old one.
S2=$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_proc\",\"commit\":[]}]}")
is "a name that means another Hero now" "$(python3 "$(dirname "$0")/moved.py" "$BIN" "$SERVICE" "$AT" "$S2" "$PING" "$SELF" "$FAR" "test-far-$MARK")" "a == {'before': 0, 'held': 'closed', 'socket_gone': True, 'other': 'closed', 'back': 0}"
SELF=$(call remoting remote_router_list_full | python3 -c "import json,sys; print(next(r['sid'] for r in json.load(sys.stdin) if r['name'] == 'test-far-$MARK'))")

# The last thing asked of the other one: it goes away while calls to it wait.
SW=$(sess "{\"service\":\"test\",\"hero\":\"test-far-$MARK\",\"clients\":[{\"service\":\"hero_router\",\"commit\":[]}]}")
is "a Hero that goes away while 240 calls wait for it" "$(python3 "$(dirname "$0")/away.py" "$DOOR" "$SOCKETS" "test-far-$MARK" "$SW" "$(idof "$OTHER" catalog/catalog_service_wait)" "$SERVICE" "$OTHER")" "a['calls'] == 240 and set(a['ends']) <= {'200', '504'} and sum(a['ends'].values()) == 120 and a['not_well'] == 0 and a['slowest_ms'] < 1000"

for r in "$ROW" "$SELF"; do call remoting remote_router_delete "{\"sid\":\"$r\"}" >/dev/null; done
sleep 3.2
is "its port is shut" "$(at http://127.0.0.1:$PORT/health)" "'connect' in str(a).lower()"
is "a name that is gone" "$(get -o /dev/null -w '%{http_code}' http://localhost$O/hero_proc/ui/)" "a == 404"
is "and the right too" "$(from_rust router_info)" "'has no access' in str(a)"
is "the node is not used any more" "$(call mycelium node_disable)$(call mycelium net_test "{\"req\":{\"destination\":\"$THEM\",\"payload_bytes\":10}}")" "'mycelium transport is disabled' in a and '\"enabled\":false' in a.replace(' ', '')"
echo "all $good steps good"
