#!/usr/bin/env bash
# Every step asks the running service, in JSON, through the codec of the router itself.
set -euo pipefail
BIN=$1 SERVICE=$2
# A new person each run: the last step leaves the one it used without rights.
PERSON=7e57$(printf "%036x" "$(date +%s%N)")
good=0
call() { "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
# is NAME ANSWER PYTHON: `a` is the answer, as JSON when it is JSON.
is() {
  if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:400}"; exit 1; fi
}

is "every service that answers has our method ids" "$("$BIN" services | grep -c 'OTHER IDS' || true)" "a == 0"
is "its state" "$(call router router_status)" "a['services_healthy'] >= 3 and a['services_total'] == a['services_healthy'] + a['services_inactive']"
is "itself" "$(call router router_info)" "a['version'] == '0.1.0' and a['pid'] > 1 and a['db_bytes'] > 0"
is "who we are" "$(call router whoami)" "a == {'role': 'box'}"
is "a service by name" "$(call services service_get '{"service_id":"hero_proc"}')" "a['status'] == 'healthy' and 'jobs' in a['domains'] and a['methods_count'] > 100 and json.loads(a['openrpc_json'])['methods']"
is "an unknown service" "$(call services service_get '{"service_id":"../x"}')" "a == 'error -32602: Service not found'"
is "find by word" "$(call services service_brief_find '{"filter":{"query":"HERO_PROC"}}')" "'hero_proc' in [x['service_id'] for x in a]"
is "probe a method" "$(call services service_probe '{"req":{"service":"hero_proc","domain":"system","method":"ping"}}')" "a['answers'] and a['serves_method']"
is "probe a method that is not there" "$(call services service_probe '{"req":{"service":"hero_proc","domain":"system","method":"nope"}}')" "a['answers'] and not a['serves_method']"
is "surfaces" "$(call router surface_get '{"name":"hero_proc"}')" "a['api'] and 'jobs' in a['domains']"

SID=$(call users user_set "{\"data\":{\"user_key\":\"${PERSON^^}\",\"name\":\"test_person\",\"access\":[{\"service\":\"hero_*\",\"domain\":\"*\",\"method\":\"*_get\"}],\"devices\":[{\"router_key\":\"aa\",\"working_key\":\"bb\"}]}}" | tr -d '"')
is "a user is stored, its key in lower case and no devices" "$(call users user_view_get "{\"user_key\":\"$PERSON\"}")" "a['user']['user_key'] == '$PERSON' and a['user']['devices'] == []"
is "one row for one key" "$(call users user_set "{\"data\":{\"user_key\":\"$PERSON\"}}")" "str(a).startswith('error')"
is "a rule has no slash" "$(call users user_set '{"data":{"user_key":"7e57000000000000000000000000000000000002","access":[{"service":"a/b"}]}}')" "str(a).startswith('error -32602')"

open_() { call sessions session_open_local "{\"req\":{\"service\":\"test_steps\"$1}}"; }
id_() { python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)["rpc_session"]))'; }
BOX=$(open_ '')
is "a session of this Hero has all rights" "$BOX" "a['box'] and a['admin'] and len(a['rpc_session']) == 16"
WHO=$(open_ ",\"user_key\":\"$PERSON\"")
is "a person is no admin" "$WHO" "a['user_key'] == '$PERSON' and not a['box'] and not a['admin']"
ID=$(id_ <<< "$WHO")
may() { call sessions session_may "{\"req\":{\"rpc_session\":$ID,\"service\":\"$1\",\"domain\":\"$2\",\"method\":\"$3\"}}"; }
is "its rule lets it read" "$(may hero_db kvs kv_get)" "a is True"
is "and not write" "$(may hero_db kvs kv_set)" "a is False"
is "nor elsewhere" "$(may other kvs kv_get)" "a is False"
is "a visitor has no key" "$(open_ ",\"anonymous\":true,\"user_key\":\"$PERSON\"")" "a == 'error -32602: a visitor nobody knows has no key'"
SET=$(call users user_set "{\"data\":{\"sid\":\"$SID\",\"user_key\":\"$PERSON\",\"admin\":true,\"expires_at\":1}}")
is "a user that is over has no rights, at once" "$(may hero_db kvs kv_get)" "a is False and '$SET'.strip('\"') == '$SID'"
is "a session is closed once" "$(call sessions session_close "{\"rpc_session\":$ID}")$(call sessions session_close "{\"rpc_session\":$ID}")" "a == 'truefalse'"
is "and then unknown" "$(call sessions session_get "{\"rpc_session\":$ID}")" "a == 'error -32053: no such session'"

is "a secret is not kept while it cannot be encrypted" "$(call secrets secret_list)" "'is not written yet' in a"
is "a method that is not written says so" "$(call catalog domain_list)$(call router pages_mine)" "'not written yet' in a"
# The HTTP door, beside the other socket.
DOOR=$HOME/hero/var/sockets/local/$SERVICE/rpc.sock
door() { curl -sS -m 10 --unix-socket "$DOOR" "http://x$1" "${@:2}" 2>&1 || true; }
P='{"jsonrpc":"2.0","id":"a","method":"ping","params":{}}'
is "the door forwards" "$(door /local/hero_proc/api/system/rpc -d "$P")" "a == {'id': 'a', 'jsonrpc': '2.0', 'result': True}"
is "an unknown method at the door" "$(door /local/hero_proc/api/system/rpc -d '{"id":1,"method":"nope"}')" "a['error'] == {'code': -32601, 'message': 'unknown method system.nope'}"
is "a service that is not there" "$(door /local/test_nope/api/system/rpc -d "$P" -w ' %{http_code}')" "a.endswith(' 404')"
is "another Hero is not there" "$(door /elsewhere/hero_proc/api/system/rpc -d "$P" -w ' %{http_code}')" "a.endswith(' 404')"
is "a key is refused" "$(door /local/hero_proc/api/system/rpc -H 'Authorization: Bearer test' -d "$P" -w ' %{http_code}')" "a.endswith(' 401')"
is "through the door we are this Hero" "$(door "/local/$SERVICE/api/router/rpc" -d '{"id":1,"method":"whoami"}')" "a['result'] == {'role': 'box'}"
for h in x-hero-peer X-Hero-Person X-HERO-USER x-hero-source x-hero-claims x-hero-relay-seal; do
  is "who comes with $h is not" "$(door "/local/$SERVICE/api/users/rpc" -H "$h: root" -d '{"id":1,"method":"user_list"}')" "a['error']['code'] == -32054"
  is "nor opens a session with $h" "$(door "/local/$SERVICE/api/sessions/rpc" -H "$h: root" -d '{"id":1,"method":"session_open_local","params":{"req":{"service":"test_steps"}}}')" "a['error']['code'] == -32054"
done
is "64 calls at once" "$(for _ in $(seq 64); do door /local/hero_proc/api/system/rpc -d "$P" & done | grep -o '"result":true' | wc -l)" "a == 64"

echo "$good steps are good"
