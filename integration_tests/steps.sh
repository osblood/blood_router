#!/usr/bin/env bash
# Every step asks the running service, in JSON, through the codec of the router itself.
set -euo pipefail
. "$(dirname "$0")/mac.sh"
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

# What is published for every Hero is merged in at the start: its models, and plain settings such as where the farm is.
for _ in $(seq 40); do [ "$(call aimodels ai_alias_list)" = "[]" ] || break; sleep 0.5; done
sleep 0.5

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

SID=$(call users user_set "{\"data\":{\"user_key\":\"$(tr a-z A-Z <<< "$PERSON")\",\"name\":\"test_person\",\"access\":[{\"service\":\"hero_*\",\"domain\":\"*\",\"method\":\"*_get\"}],\"devices\":[{\"router_key\":\"aa\",\"working_key\":\"bb\"}]}}" | tr -d '"')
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

# Other Heroes. The keys are made up, and nothing of it leaves this machine.
rem() { call remoting "$@"; }
PEER=7e57$(printf "%060x" "$(date +%s%N)"); DEVICE=${PEER/7e57/7e58}; NAME=test-peer-$(date +%s)
is "this router has no key, and says so" "$(rem info_get)" "a.get('pubkey', '') == '' and 'profile' in a"
is "its name is kept, without spaces around it" "$(rem info_set '{"profile":{"name":" test router ","description":" "}}')$(rem info_get)" "a.count('\"name\":\"test router\"'.replace(':', ': ')) + a.count('\"name\":\"test router\"') == 2"
is "only by that method" "$(rem router_profile_set '{"data":{"name":"x"}}')" "a == 'error -32602: router_profile is written by the router only; set it with info_set'"
is "a stranger is let in nowhere" "$(rem access_check "{\"req\":{\"pubkey\":\"$PEER\",\"service\":\"hero_db\",\"domain\":\"kvs\",\"method\":\"kv_get\"}}")" "not a['allowed'] and 'hero_db/kvs/kv_get' in a['reason']"
ROW=$(rem remote_router_set "{\"data\":{\"pubkey\":\"$PEER\",\"name\":\"$NAME\",\"ui_source_local\":true}}" | tr -d '"')
is "another Hero has a row, and a role" "$(rem remote_view_get "{\"pubkey\":\"$PEER\"}")" "a['remote']['sid'] == '$ROW' and not a['admin'] and a.get('grant') is None"
is "one row for a key" "$(rem remote_router_set "{\"data\":{\"pubkey\":\"$PEER\",\"name\":\"test-other\",\"ui_source_local\":true}}")" "a.startswith('error -32602: this key already has a row')"
is "a key is no name" "$(rem remote_router_set "{\"data\":{\"pubkey\":\"$DEVICE\",\"name\":\"${DEVICE:0:20}\",\"ui_source_local\":true}}")" "a.startswith('error -32602: a key is no name')"
is "asking it needs the network" "$(rem access_refresh "{\"pubkey\":\"$PEER\"}")" "not a['reachable'] and 'mycelium' in a['error'] and a['checked_at'] == a['unreachable_since']"
GRANT=$(rem access_grant_set "{\"data\":{\"subject\":\"$PEER\",\"granted_by\":\"me\",\"access\":[{\"service\":\"hero_proc\",\"domain\":\"jobs\",\"method\":\"*_get\"}]}}" | tr -d '"')
is "a grant says who gave it" "$(rem access_grant_get "{\"sid\":\"$GRANT\"}")" "a['granted_by'] == 'box' and a['subject'] == '$PEER'"
is "one grant for a key" "$(rem access_grant_set "{\"data\":{\"subject\":\"$PEER\"}}")" "'has a grant already' in a"
is "the grant of every key is no admin's" "$(rem access_grant_set '{"data":{"subject":"*","admin":true}}')" "a.startswith('error -32602: the grant of every key')"
PEER_ID=$(id_ <<< "$(open_ ",\"router_key\":\"$PEER\"")")
peer_may() { call sessions session_may "{\"req\":{\"rpc_session\":$PEER_ID,\"service\":\"$1\",\"domain\":\"$2\",\"method\":\"$3\"}}"; }
is "a session of that Hero may what its grant says" "$(peer_may hero_proc jobs job_get)$(peer_may hero_proc jobs job_delete)$(peer_may hero_router users user_list)$(peer_may hero_router router whoami)" "a == 'truefalsefalsetrue'"
is "an admin's grant opens the rest, at once" "$(rem access_grant_set "{\"data\":{\"sid\":\"$GRANT\",\"subject\":\"$PEER\",\"admin\":true}}")$(peer_may hero_router users user_list)$(peer_may hero_router secrets secret_list)" "a.endswith('truefalse')"
is "and is in the lists" "$(rem access_list)$(rem info_get)" "a.count('$PEER') == 2"
is "a grant that is over lets nobody in" "$(rem access_grant_set "{\"data\":{\"sid\":\"$GRANT\",\"subject\":\"$PEER\",\"admin\":true,\"expires_at\":1}}")$(peer_may hero_router users user_list)" "a.endswith('false')"
is "and makes room for a new one" "$(rem access_grant_set "{\"data\":{\"subject\":\"$PEER\"}}")" "len(a) == 4 or isinstance(a, str) and not a.startswith('error')"
is "with its row it all goes" "$(rem remote_router_delete "{\"sid\":\"$ROW\"}")$(rem remote_view_get "{\"pubkey\":\"$PEER\"}")" "a.startswith('true') and 'has no row here, no grant' in a"
is "who we are to ourselves" "$(rem access_mine)" "a['role'] == 'box' and all(d['methods'] == ['*'] for s in a['services'] for d in s['domains']) and 'hero_proc' in [s['service'] for s in a['services']]"
is "an invite needs our key" "$(rem admin_invite_new '{"req":{"name":"test-invite","ttl_secs":60}}')" "a == 'error -32602: this router has no node key'"
is "and good words" "$(rem admin_invite_new '{"req":{"name":"Test","ttl_secs":60}}')" "a.startswith('error -32602: an invite name is')"
is "pairing is refused" "$(rem pairing_code_new)$(rem pairing_code_show)$(rem pairing_history)" "a == 'error -32602: this router has no node key{}[]'"
# Who is behind a call.
FLOW=$(tr -dc a-z0-9 < /dev/urandom | head -c 6 || true)
take() { call users user_caller_take "{\"req\":{\"flow\":\"$FLOW\",\"service\":\"test_x\"}}"; }
is "a service says who called" "$(call users user_caller_set "{\"req\":{\"flow\":\"$FLOW\",\"service\":\"test_x\",\"router_key\":\"$PEER\",\"user_key\":\"$PERSON\"}}")" "a is False"
is "another asks it" "$(take)" "a['known'] and not a['admin'] and a['router_key'] == '$PEER' and a['user_key'] == '$PERSON'"
is "once" "$(take)" "a == {'known': False, 'admin': False}"
is "a guest gets a pass" "$(call users user_guest_pass "{\"user_key\":\"$PERSON\"}")" "a['node'] == 'p_7e570000' and a['cookie'] == 'hero_guest' and a['token'].split('.')[0] == '$PERSON'.upper() and len(a['token'].split('.')[2]) == 64"
is "a key that is no device" "$(call users user_of "{\"router_key\":\"$PEER\"}")" "a == {'router_key': '$PEER', 'connected': False}"
is "and cannot be removed as one" "$(call users user_device_remove "{\"req\":{\"user_key\":\"$PERSON\",\"router_key\":\"$PEER\"}}")" "a is False"

# Vaults. No step makes or takes away anything in hero_foundry: only categories that are never made are asked for.
V=test_vault
vault() { call vault "$@"; }
DEF='{"foundry":{"name":"default"},"exclude":["osis:.*"]}'
is "vault 0 is there" "$(vault vault_list)" "a[0]['vid'] == 0 and a[0]['name'] == 'system'"
is "a vault is made, with our key in it" "$(vault vault_create "{\"req\":{\"name\":\"$V\",\"label\":\"Test\",\"repos\":[$DEF]}}")" "a['vid'] == 1 and a['version'] == 1 and a['repos'][0]['include'] == ['*'] and len(a['repos'][0]['foundry']['introducer']) == 64"
is "its name is taken" "$(vault vault_create "{\"req\":{\"name\":\"$V\",\"repos\":[$DEF]}}")" "a.startswith('error -32003')"
is "a name has rules" "$(vault vault_create "{\"req\":{\"name\":\"Te-st\",\"repos\":[$DEF]}}")" "a.startswith('error -32602')"
is "a pattern must work" "$(vault vault_preview '{"repos":[{"foundry":{"name":"default"},"include":["("]}]}')" "a.startswith('error -32602') and 'pattern' in a"
is "a vault by its name" "$(vault vault_get "{\"key\":\"$V\"}")" "a['vid'] == 1"
is "a vault that is not there" "$(vault vault_get '{"key":"999"}')" "a.startswith('error -32005')"
is "nothing is in it yet" "$(vault vault_contents '{"vid":1}')" "a['repos'][0]['available'] and a['osis'] == [] and a['collections'] == []"
ALL='{"foundry":{"name":"default"}}'
is "a pattern keeps an app out" "$(vault vault_osis '{"req":{"vid":1,"category":"planner"}}')" "'the exclude pattern' in a"
vault vault_update "{\"req\":{\"vid\":1,\"repos\":[$ALL]}}" >/dev/null
is "an app gets its place at the first ask" "$(vault vault_osis '{"req":{"vid":1,"category":"planner"}}')" "a['path'] == '_osis/planner/$V' and a['instance'] == '$V' and a['repo']['foundry']['name'] == 'default'"
is "the same one again" "$(vault vault_osis '{"req":{"vid":1,"category":"planner"}}')$(vault vault_contents '{"vid":1}')" "a.count('_osis/planner/$V') == 2"
is "vault 0 keeps all together but the communicator" "$(vault vault_osis '{"req":{"vid":0,"category":"planner"}}')$(vault vault_osis '{"req":{"vid":0,"category":"communicator"}}')" "'\"name\":\"default\"' in a and '\"name\":\"hero_communicator\"' in a and '_osis/communicator/system' in a"
is "data that came with a repository" "$(vault vault_update "{\"req\":{\"vid\":1,\"repos\":[$ALL,{\"foundry\":{\"name\":\"test_shared\"},\"include\":[\"osis:business/.*\"]}]}}" >/dev/null; vault vault_instance_create '{"req":{"vid":1,"category":"business","instance":"theirs"}}')" "a['path'] == '_osis/business/theirs' and a['repo']['foundry']['name'] == 'test_shared'"
is "and it may be another" "$(vault vault_instance_create '{"req":{"vid":1,"category":"business","instance":"second"}}' >/dev/null; vault vault_osis '{"req":{"vid":1,"category":"business"}}')" "a['instance'] == 'second'"
is "without its repository it is not offered" "$(vault vault_update "{\"req\":{\"vid\":1,\"repos\":[$ALL]}}" >/dev/null; vault vault_contents '{"vid":1}')" "[i['category'] for i in a['osis']] == ['planner']"
is "a vault without a repository gets one, and a new one never an old" "$(vault vault_create '{"req":{"name":"test_empty"}}'; vault vault_remove '{"vid":2}'; vault vault_create '{"req":{"name":"test_empty"}}'; vault vault_remove '{"vid":3}')" "len(set(__import__('re').findall('test_empty_data[_0-9]*', a))) == 2 and a.count('true') == 2"
is "a number is given once" "$(vault vault_create "{\"req\":{\"name\":\"test_once\",\"repos\":[$ALL]}}")$(vault vault_remove '{"vid":4}')" "'\"vid\":4' in a and a.endswith('true')"
is "Foundry is not asked" "$(vault vault_foundry_repos)$(vault vault_collections '{"req":{"vid":1,"kind":""}}')$(vault vault_foundry_create '{"req":{"name":"test_not_here"}}')" "a.count('ask Foundry itself') == 3"
is "a communicator in a vault too" "$(vault vault_osis '{"req":{"vid":1,"category":"communicator"}}')" "a['path'] == '_osis/communicator/$V'"
W=$(vault vault_get '{"key":"1"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["version"])')
is "a change is a new version" "$(vault vault_update '{"req":{"vid":1,"label":"Other"}}')" "a['version'] == $W + 1 and a['label'] == 'Other' and len(a['repos']) == 1"
is "it is archived" "$(vault vault_archive '{"vid":1}')" "a['state'] == 'archived' and a['version'] == $W + 2"
is "what it has is still told, nothing new is made" "$(vault vault_osis '{"req":{"vid":1,"category":"planner"}}')$(vault vault_osis '{"req":{"vid":1,"category":"other"}}')" "'_osis/planner/$V' in a and 'error -32004' in a"
is "and then not written in" "$(vault vault_repo_add '{"req":{"vid":1,"name":"test_not_here"}}')" "a.startswith('error -32006')"
is "vault 0 stays" "$(vault vault_remove '{"vid":0}')$(vault vault_archive '{"vid":0}')" "a.count('error -32000') == 2"
is "a reset needs the words" "$(vault vault_reset '{"confirm":"yes"}')" "a.startswith('error -32602')"
is "our own key is reachable" "$(vault vault_router_check "{\"key\":\"$(vault vault_get '{"key":"1"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["repos"][0]["foundry"]["introducer"])')\"}")" "a['own'] and a['reachable']"

# Secrets: only in the test database, under names with TEST_ in front.
secret() { call secrets "$@"; }
is "a new Hero has its settings" "$(secret secret_get_by_key '{"key":"MAIL_PORT"}')" "a['value'] == '465'"
S=$(secret secret_set '{"data":{"key":"TEST_ONE","value":"plain-text-7e57","description":"d","tags":["test"]}}' | tr -d '"')
is "a secret is kept" "$(secret secret_get "{\"sid\":\"$S\"}")" "a['key'] == 'TEST_ONE' and a['value'] == 'plain-text-7e57' and a['sid'] == '$S'"
DB=$(call router router_info | python3 -c 'import json,sys; print(json.load(sys.stdin)["db_path"])')
is "and not in clear text" "$(cat "$DB"* | grep -c plain-text-7e57 || true)" "a == 0"
is "its key file is ours only" "$(stat -c '%a %s' "$DB.key") $(head -c 4 "$DB.key" | grep -c HEK1 || true)" "a.strip() == '600 32 0' or ('$(uname -s)' == 'Darwin' and a.split()[0] == '600' and a.split()[2] == '1')"
is "names without values" "$(secret secret_key_list '{"filter":{"key":"TEST_*"}}')" "len(a) == 1 and a[0]['has_value'] and 'value' not in a[0] and a[0]['version'] == 1"
is "by tag" "$(secret secret_query '{"filter":{"tags":["test"]}}')" "[x['key'] for x in a] == ['TEST_ONE']"
is "a path is no secret" "$(secret secret_set '{"data":{"key":"PATH_TEST","value":"x"}}')" "a.startswith('error -32602: path keys')"
is "a new value is a new version" "$(secret secret_rotate '{"request":{"key":"TEST_ONE","value":"second"}}')$(secret secret_key_list '{"filter":{"key":"TEST_ONE"}}')" "'\"version\":2' in a and '\"references\":[]' in a"
is "details" "$(secret secret_details_set '{"req":{"key":"TEST_ONE","tags":["test","b"]}}')$(secret secret_details_set '{"req":{"key":"TEST_ONE"}}')" "a == 'truefalse'"
is "shared, once" "$(secret secret_scope_set '{"req":{"key":"TEST_ONE","scope":"shared"}}')$(secret secret_scope_set '{"req":{"key":"TEST_ONE","scope":"shared"}}')$(secret secret_scope_set '{"req":{"key":"MAIL_PORT","scope":"shared"}}')" "a.startswith('truefalseerror -32602: MAIL_PORT stays')"
is "a given one does not replace ours" "$(secret secret_give '{"req":{"key":"TEST_ONE","value":"x"}}')$(secret secret_give '{"req":{"key":"TEST_TWO","value":"y"}}')$(secret secret_take_back '{"key":"TEST_ONE"}')$(secret secret_take_back '{"key":"TEST_TWO"}')" "a == 'falsetruefalsetrue'"
W='test words of ours'
COPY=$(secret secret_export "{\"request\":{\"passphrase\":\"$W\",\"tags\":[\"test\"],\"destination\":\"here\"}}")
is "an encrypted copy shows no name" "$COPY" "a['info']['key_count'] == 1 and 'TEST_ONE' not in a['bundle'] and 'second' not in a['bundle']"
# With another library than ours: the format is that of hero_router.
is "and another program opens it" "$(python3 -c "
import base64, hashlib, json, sys
from cryptography.hazmat.primitives.ciphers.aead import ChaCha20Poly1305 as C
e = json.loads(json.loads(sys.argv[1])['bundle']); h = json.loads(e['header']); b = base64.b64decode
k = hashlib.pbkdf2_hmac('sha512', sys.argv[2].encode(), b(h['salt']), h['iterations'], 32)
print(C(k).decrypt(b(h['nonce']), b(e['ciphertext']), e['header'].encode()).decode())" "$COPY" "$W")" "a[0]['key'] == 'TEST_ONE' and a[0]['value'] == 'second'"
import_() { secret secret_import "$(python3 -c "import json,sys; print(json.dumps({'request': {'bundle': json.loads(sys.argv[1])['bundle'], 'passphrase': sys.argv[2], **json.loads(sys.argv[3])}}))" "$COPY" "$1" "$2")"; }
is "other words do not open it" "$(import_ 'other words here' '{}')" "a.startswith('error -32602') and 'wrong passphrase' in a"
is "nor another place" "$(import_ "$W" '{"expect_destination":"there"}')" "a.startswith('error -32602') and 'addressed' in a"
is "it is taken away" "$(secret secret_revoke '{"request":{"key":"TEST_ONE","actor":"steps"}}')$(secret secret_get '{"sid":"TEST_ONE"}')" "'\"existed\":true' in a and a.endswith(\"error -32002: secret 'TEST_ONE' not found\")"
is "a try writes nothing" "$(import_ "$W" '{"dry_run":true}')$(secret secret_exists '{"sid":"TEST_ONE"}')" "'\"created\":[\"TEST_ONE\"]' in a and a.endswith('false')"
is "the copy brings it back, not shared, with a new number" "$(import_ "$W" '{}')$(secret secret_key_list '{"filter":{"key":"TEST_ONE"}}')" "'\"scope\":\"local\"' in a and '\"sid\":\"$S\"' not in a"
is "what happened is written down" "$(secret secret_audit '{"filter":{"key":"TEST_ONE"}}')" "[x['action'] for x in a][:3] == ['import', 'import', 'revoke'] and a[2]['actor'] == 'local (says: steps)' and 'second' not in str(a)"
# Rows as files, in the build output. This one has only what the test made.
OUT=$(cd .. && pwd)/target/test_folders/$(date +%s)
N=$(secret export "{\"dir\":\"$OUT/secrets\"}")
FILE=$(grep -l '"TEST_ONE"' "$OUT"/secrets/Secret/*.otoml)
is "secrets go to files that are ours only" "$(stat -c '%a' "$FILE") $(head -c 2 "$FILE") $(ls "$OUT/secrets/Secret" | wc -l)" "a.strip() == '600 O: $N' and $N > 5"
sed -i 's/^value = .*/value = "third"/' "$FILE"
is "and come back" "$(secret seed "{\"dir\":\"$OUT/secrets\"}")$(secret secret_get_by_key '{"key":"TEST_ONE"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["value"])')" "a.strip() == '${N}third'"
is "a folder takes no secret away" "$(secret apply "{\"dir\":\"$OUT/secrets\"}")" "a.startswith('error -32603: apply: this domain')"
N=$(call users export "{\"dir\":\"$OUT/users\"}")
is "users go to files" "$(cat "$OUT/users/MANIFEST.toml")" "'hero_router/users' in a and 'snapshot' in a and $N > 0"
is "nothing to change" "$(call users plan "{\"dir\":\"$OUT/users\"}") $(call users apply "{\"dir\":\"$OUT/users\"}")" "a.strip() == '0 0'"
FILE=$(grep -l "$PERSON" "$OUT"/users/User/*.otoml | head -1)
sed -i 's|^guests = false|guests = true|' "$FILE"
is "one to change" "$(call users plan "{\"dir\":\"$OUT/users\"}") $(call users apply "{\"dir\":\"$OUT/users\"}") $(call users plan "{\"dir\":\"$OUT/users\"}")" "a.strip() == '1 1 0'"
is "and it is changed" "$(call users user_view_get "{\"user_key\":\"$PERSON\"}")" "a['user']['guests'] is True"
is "a folder must be there" "$(call remoting plan '{"dir":"/test_nope"}')" "a == 'error -32602: dir: no such directory \`/test_nope\`'"
is "only a plain setting is read from elsewhere" "$(secret setting_get '{"key":"TEST_ONE"}')$(secret setting_get '{"key":"TEST_X_UPDATE"}')" "a.startswith('error -32001') and a.endswith('\"\"')"
is "and it is gone" "$(secret secret_delete '{"sid":"TEST_ONE"}')$(secret secret_query '{"filter":{"key":"TEST_*"}}')" "a == 'true[]'"
sleep 1
is "the owner would hear of it, without the value" "$(timeout 15 hproc service logs "$SERVICE" | grep "not told" | tail -4)" "'The secret TEST_ONE was removed' in a and 'third' not in a"
is "nobody shares yet" "$(secret secret_share_status)$(secret secret_share_leave '{"confirm":true}')" "'\"on\":false' in a and a.endswith('true')"
is "a person gets no secret through the door" "$(curl -sS -m 10 --unix-socket "$HOME/hero/var/sockets/local/$SERVICE/rpc.sock" "http://x/local/$SERVICE/api/secrets/rpc" -H 'X-Hero-Person: root' -d '{"id":1,"method":"secret_list_full"}')" "a['error']['code'] == -32054"
# Which method fits a request, from what the services say themselves.
is "a method by plain words" "$(call intent intent_match '{"args":{"query":"restart every service that failed","module":"hero_proc","limit":2}}')" "a[0]['method'] == 'service_restart_failed' and a[0]['route'] == '/local/hero_proc/api/jobs/rpc'"
is "only services" "$(call intent intent_match '{"args":{"query":"services jobs","scope":"module"}}')" "a and all(x['scope'] == 'module' and 'domain' not in x for x in a)"
is "an unknown service has no methods" "$(call intent intent_match '{"args":{"query":"x","module":"test_nope"}}')" "a == \"error -32602: unknown module 'test_nope'\""
is "what the services say of themselves" "$(call intent intent_coverage)" "[x for x in a if x['module'] == 'hero_proc'][0]['with_method'] > 100"
is "all is read again" "$(call intent intent_reindex)" "a > 1000"
is "the network is off, and says so" "$(call mycelium node_status)$(call messages topic_list)" "'\"enabled\":false' in a and a.endswith('error -32000: mycelium transport is disabled')"
is "nobody called from elsewhere" "$(call usage caller_list)$(call uicache ui_cache_list)" "a == '[][]'"
is "the login keys belong to the router with the real name" "$(call sshkeys sshkey_list)" "a.startswith('error -32001')"
# Who may sleep, from the manifests. This router has another name than hero_router, so it stops and starts nothing.
is "who sleeps and who does not" "$(call lazy lazy_list)" "[(s['policy'], s['state']) for s in a['services'] if s['service'] == 'hero_router'] == [('never', 'running')] and len(a['never_sleep']) == 7"
is "what a wake starts, in its order" "$(call lazy wake_plan '{"service":"hero_communicator"}')" "[m['role'] for m in a['members']][-1] == 'target' and a['members'][-1]['service'] == 'hero_communicator' and (len(a['members']) == 1 or a['members'][0]['service'] == 'hero_foundry')"
is "no manifest, no plan" "$(call lazy wake_plan '{"service":"test_nope"}')" "a == \"error -32602: no manifest routes a service named 'test_nope'\""
is "another router puts nothing to sleep" "$(call lazy lazy_sleep '{"service":"test_nope"}')$(call lazy lazy_wake '{"service":"test_nope"}')" "a.count('error -32001') == 2"
is "nothing slept" "$(call lazy lazy_events '{"args":{}}')" "a == []"
is "a client in Python" "$(call codegen python_client '{"req":{"service":"hero_proc","domain":"jobs"}}' | python3 -c 'import json,sys; compile(json.load(sys.stdin), "client", "exec"); print("\"it compiles\"")')" "a == 'it compiles'"
is "no client of an unknown domain" "$(call codegen js_client '{"req":{"service":"hero_proc","domain":"test_nope"}}')" "a.startswith(\"error -32602: No OpenRPC spec for 'hero_proc' domain 'test_nope' (known domains: \")"
for f in hflow jsflow pyflow; do
    doc=$(call codegen "${f}_code" '{"req":{"service":"hero_proc","domain":"system"}}')
    is "hero_reflex finds no fault in the $f with every call" "$("$BIN" call hero_reflex check check_document "{\"req\":{\"format\":\"$f\",\"content\":$doc,\"save\":false}}" 2>&1)" "a['valid'] and not a['diagnostics']"
done
# A service of this test alone, which only sleeps: the jobs of the service directory start and stop it.
NAP=test_directory_nap
hproc -q service add $NAP --description "test of blood_router: make -C integration_tests clean"
hproc -q service add-job $NAP nap --exec "exec sleep 600"
dir() { call servicedir "$@"; }
act() { local id; id=$(dir action_run "{\"request\":{\"names\":[\"$NAP\"],\"action\":\"$1\"}}"); dir job_wait "{\"req\":{\"job_id\":$id,\"timeout_ms\":20000}}"; }
for a in start restart stop; do is "a job for $a" "$(act $a)" "(a['phase'], a['action'], a['exit_code'], a['error'], a['line_count']) == ('done', '$a', 0, '', 2)"; done
is "it does not run" "\"$(hproc service status $NAP | grep -c running || true)\"" "a == '0'"
is "a job that fails says why" "$(ID=$(dir action_run '{"request":{"names":["test_nope"],"action":"restart"}}'); dir job_wait "{\"req\":{\"job_id\":$ID,\"timeout_ms\":20000}}")" "a['phase'] == 'error' and a['error'] != ''"
is "the jobs, the last one first" "$(dir job_list)" "[j['action'] for j in a[:4]] == ['restart', 'stop', 'restart', 'start']"
is "what a job said" "$(dir job_lines "{\"cursor\":{\"job_id\":$(dir job_list | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin)[1]["job_id"]))'),\"since\":1}}")" "a == ['stop ok']"
is "nothing of the core in one go" "$(dir action_run '{"request":{"names":["test_nope","hero_db"],"action":"stop"}}')" "'core service' in a"
is "what a service used" "$(sleep 5; dir stat_list '{"name":"hero_router"}')" "len(a) > 0 and a[-1]['memory_bytes'] > 0"
is "everything of one service" "$(dir detail_get '{"name":"hero_router"}')" "a['entry']['state'] == 'running' and a['memory_bytes'] > 0 and len(a['logs']) > 0 and a['sockets'][0]['exists']"
# The deployer. With a pool, a claim or an arrival it would make real containers: none is asked for here.
dep() { call deployer "$@"; }
call secrets secret_set '{"data":{"key":"PERSON_HERO_WARM","value":"off"}}' >/dev/null
is "nobody is waited for" "$(dep deploy_node_warm)" "a == {'arrivals': 0, 'booting': 0, 'ready': 0}"
is "the usual pool keeps nothing" "$(dep deploy_pool_status)" "len(a) == 1 and a[0]['size'] == 0 and a[0]['wanted'] == 0 and a[0]['source'] == 'PERSON_HERO_POOL'"
is "a pool of nothing" "$(dep deploy_pool_configure '{"req":{"size":0}}')" "a == 'error -32602: a pool keeps 1 to 16 nodes, not 0 (pool_delete for none)'"
is "the containers of this machine" "$(dep deploy_parent_check '{"parent":"local"}')" "a['sal_ok'] and (a['engine_ok'] or 'not reachable' in a['error'])"
is "a node needs one way to it" "$(dep deploy_node_add '{"req":{"name":"test_nope"}}')" "a == 'error -32602: give exactly one of ssh, remote, or parent'"
is "a node that is not there" "$(dep deploy_node_probe '{"target":{"nodes":["test_nope"]}}')$(dep deploy_node_stop '{"name":"test_nope"}')" "a.count('no node named \`test_nope\`') == 2"
is "rows that are not written by hand" "$(dep deploy_node_delete '{"sid":"x"}')$(dep deploy_record_delete '{"sid":"x"}')$(dep seed '{"dir":"/x"}')" "a.count('is written by the deployer') == 3"
STACK=$(dep deploy_stack_set '{"data":{"name":"test_stack","selectors":["lhumina_code/hero_db","test_nope"]}}' | tr -d '"')
is "a stack of ours" "$(dep stack_resolve '{"stack":"test_stack"}')" "a['origin'] == 'stored' and a['members'] == ['lhumina_code/hero_router', 'lhumina_code/hero_db'] and a['unresolved'] == ['test_nope']"
is "is taken away" "$(dep deploy_stack_delete "{\"sid\":\"$STACK\"}")$(dep stack_resolve '{"stack":"test_stack"}')" "a.startswith('true') and 'test_stack' in a"
# The HTTP door, beside the other socket.
DOOR=$HOME/hero/var/sockets/local/$SERVICE/rpc.sock
door() { curl -sS -m 10 --unix-socket "$DOOR" "http://x$1" "${@:2}" 2>&1 || true; }
P='{"jsonrpc":"2.0","id":"a","method":"ping","params":{}}'
is "the door forwards" "$(door /local/hero_proc/api/system/rpc -d "$P")" "a == {'id': 'a', 'jsonrpc': '2.0', 'result': True}"
is "an unknown method at the door" "$(door /local/hero_proc/api/system/rpc -d '{"id":1,"method":"nope"}')" "a['error'] == {'code': -32601, 'message': 'unknown method system.nope'}"
is "a service that is not there" "$(door /local/test_nope/api/system/rpc -d "$P" -w ' %{http_code}')" "a.endswith(' 404')"
is "another Hero is not there" "$(door /elsewhere/hero_proc/api/system/rpc -d "$P" -w ' %{http_code}')" "a.endswith(' 404')"
is "a key is refused" "$(door /local/hero_proc/api/system/rpc -H 'Authorization: Bearer hk_test' -d "$P" -w ' %{http_code}')" "a.endswith(' 401')"
is "another key is for the service" "$(door /local/hero_proc/api/system/rpc -H 'Authorization: Bearer test' -d "$P" -w ' %{http_code}')" "a.endswith(' 200')"
is "through the door we are this Hero" "$(door "/local/$SERVICE/api/router/rpc" -d '{"id":1,"method":"whoami"}')" "a['result'] == {'role': 'box'}"
for h in x-hero-peer X-Hero-Person X-HERO-USER x-hero-source x-hero-claims x-hero-relay-seal; do
  is "who comes with $h is not" "$(door "/local/$SERVICE/api/users/rpc" -H "$h: root" -d '{"id":1,"method":"user_list"}')" "a['error']['code'] == -32054"
  is "nor opens a session with $h" "$(door "/local/$SERVICE/api/sessions/rpc" -H "$h: root" -d '{"id":1,"method":"session_open_local","params":{"req":{"service":"test_steps"}}}')" "a['error']['code'] == -32054"
done
is "64 calls at once" "$(for _ in $(seq 64); do door /local/hero_proc/api/system/rpc -d "$P" & done | grep -o '"result":true' | wc -l)" "a == 64"

is "the door takes a vault by name" "$(door "/local/hero_proc/api/system/rpc?vid=$V" -d "$P")" "a['result'] is True"
is "and refuses one that is not there" "$(door /local/hero_proc/api/system/rpc -H 'X-VID: 999' -d "$P")$(door '/local/hero_proc/api/system/rpc?vid=nope' -d "$P")" "a.count('-32005') == 2"
is "and two that differ" "$(door "/local/hero_proc/api/system/rpc?vid=$V" -H 'X-VID: 0' -d "$P")" "a['error']['code'] == -32600"
is "a vault is taken away" "$(vault vault_remove '{"vid":1}')$(vault vault_get '{"key":"1"}')" "a.startswith('true') and '-32005' in a"

# The catalog: what was declared stands beside what runs, and a question in SQL can do no harm.
cat_() { call catalog "$@"; }
L='{"loc":{"location":"local"}}'
SPEC='{\"info\":{\"title\":\"T\",\"version\":\"3\"},\"methods\":[{\"name\":\"test_only_here\",\"description\":\"For a test\",\"params\":[]}]}'
is "a service is declared" "$(cat_ catalog_service_declare "{\"req\":{\"service\":\"test_declared\",\"domains\":[{\"domain\":\"d\",\"openrpc\":\"$SPEC\"}]}}")" "a['repos_read_at'] and a['declared'] >= 1"
is "it is there, and does not run" "$(cat_ catalog_service_get '{"svc":{"location":"local","service":"test_declared"}}')" "a['version'] == '3' and not a['live'] and a['methods'] == 1"
is "it is not among those that run" "$(cat_ catalog_service_list "$L")" "'hero_proc' in [s['service'] for s in a] and 'test_declared' not in [s['service'] for s in a]"
is "its method is found" "$(cat_ catalog_find '{"req":{"words":"test_only_here"}}')" "a['total'] == 1 and not a['hits'][0]['live']"
is "what runs wins from what is declared" "$(cat_ catalog_service_declare "{\"req\":{\"service\":\"hero_proc\",\"domains\":[{\"domain\":\"d\",\"openrpc\":\"$SPEC\"}]}}" >/dev/null; cat_ catalog_service_get '{"svc":{"location":"local","service":"hero_proc"}}')" "a['live'] and a['methods'] > 100"
is "no JSON is not declared" "$(cat_ catalog_service_declare '{"req":{"service":"test_declared","domains":[{"domain":"d","openrpc":"{"}]}}')" "'the spec is not JSON' in a"
is "what was declared is forgotten" "$(cat_ location_repos_drop "$L")$(cat_ catalog_service_get '{"svc":{"location":"local","service":"test_declared"}}')" "a.startswith('true') and '-32002' in a"
is "the checkouts are read" "$(cat_ location_rescan_repos "$L")" "a['declared'] > 20 and a['repos_read_at'] != ''"
is "one that does not run has its methods" "$(cat_ catalog_service_list_all "$L")" "any(not x['live'] and x['methods'] > 0 and x['description'] for x in a)"
is "and they are forgotten" "$(cat_ location_repos_drop "$L")" "a is True"
# One that ran and was stopped meanwhile, by another suite or somebody else, stays in the list and is no matter of this step.
is "none is left of them" "$(cat_ catalog_service_list_all "$L" | python3 -c 'import json,sys; print(json.dumps([x["service"] for x in json.load(sys.stdin) if not x["live"] and not x["service"].startswith("test_")]))')" "a == []"
is "and hero_proc is still there" "$(cat_ catalog_service_get '{"svc":{"location":"local","service":"hero_proc"}}')" "a['live'] and a['methods'] > 100"
is "a service that runs is not waited for" "$(cat_ catalog_service_wait '{"req":{"location":"local","service":"hero_proc","timeout_ms":5000}}')" "a['service'] == 'hero_proc'"
is "a whole new look" "$(cat_ location_get "$L" | python3 -c 'import json,sys; print(json.load(sys.stdin)["generation"])') $(cat_ location_rescan "$L" | python3 -c 'import json,sys; print(json.load(sys.stdin)["generation"])')" "int(a.split()[1]) == int(a.split()[0]) + 1"
is "and nothing is old" "$(cat_ location_check '{"req":{"locations":[]}}')" "not a[0]['stale'] and a[0]['hash'] == a[0]['live_hash'] and len(a[0]['hash']) == 32"
sql() { cat_ catalog_query "{\"req\":{\"sql\":\"$1\",\"max\":${2:-0}}}"; }
is "a question in SQL" "$(sql "SELECT count(*) FROM run WHERE live = 1")" "a['columns'] and int(json.loads(a['rows'][0])[0]) >= 3"
is "only as many rows as asked" "$(sql "SELECT name FROM method" 3)" "len(a['rows']) == 3 and a['more']"
is "it sees only the catalog" "$(sql "SELECT name FROM sqlite_schema" 1000)" "not [r for r in a['rows'] if 'secret' in r or 'osis' in r or 'user' in r]"
is "it changes nothing" "$(sql "DELETE FROM run")$(sql "DROP TABLE run")$(sql "SELECT count(*) FROM run")" "a.count('-32602') == 2 and 'columns' in a"
is "one without end is stopped" "$(sql "SELECT count(*) FROM method a, method b WHERE instr(a.body || b.body, 'nothing has this') > 0")" "'interrupted' in a"
is "and leaves no process behind" "$(pgrep -fc -- '--catalog-ask' || true)" "a == 0"

is "a new look at everything" "$(call services discovery_scan)" "a is None or a == ''"
is "what a service carries" "$(call services metadata_get "{\"req\":{\"hero\":\"\",\"service\":\"$SERVICE\"}}")" "len(a['hash']) == 64 and 'catalog' in a['domains'] and a['methods'] > 500"
is "its apps by kind" "$(call services happ_list '{"req":{"hero":"local","kind":"happs2"}}')" "all(h['kind'] == 'happs2' and h['service'] for h in a)"
is "its reference" "$(call services service_markdown "{\"service_id\":\"$SERVICE\"}" | wc -c)" "a > 300000"
is "it has a door of its own" "$(call services service_markdown "{\"service_id\":\"$SERVICE\"}" | grep -c 'no HTTP socket' || true)" "a == 0"
is "the registry is asked for" "$(call services manifest_sync)$(call services manifest_sync_status)" "'running' in a or 'done' in a"

# MCP: a service as tools. All of it is compared with hero_router in compatibility_test/mcp.sh; here what the router keeps of it.
mcp() { door "$1" -d "$2" -H "mcp-session-id: ${3:-}"; }
GUEST=$(curl -sS -m 10 -o /dev/null -D - --unix-socket "$DOOR" http://x/local/hero_proc/mcp -d '{"id":1,"method":"initialize"}' | tr -d '\r' | sed -n 's/^mcp-session-id: //Ip')
is "an agent is let in" "${#GUEST}" "a == 36"
is "and uses a tool" "$(mcp /local/hero_proc/mcp '{"id":7,"method":"tools/call","params":{"name":"system__ping"}}' "$GUEST")" "a['id'] == 7 and a['result']['content'][0]['text'] == 'true'"
is "not without its session" "$(mcp /local/hero_proc/mcp '{"id":7,"method":"tools/list"}' nope)" "a['error']['code'] == -32001"
is "secrets are no tools" "$(mcp "/local/$SERVICE/mcp" '{"id":7,"method":"tools/list"}' "$GUEST")" "len(a['result']['tools']) > 500 and not [t for t in a['result']['tools'] if t['name'].startswith('secrets__')]"
is "what a relay sends is no call of this Hero" "$(door "/local/$SERVICE/mcp" -H "mcp-session-id: $GUEST" -H 'x-hero-peer: x' -d '{"id":7,"method":"tools/call","params":{"name":"users__user_list"}}')" "a['result']['isError'] and '-32054' in a['result']['content'][0]['text']"
is "the call is in the log" "$(call router mcp_log_brief_list '{"limit":20}')" "[x for x in a if x.get('tool_name') == 'system__ping' and x['service_name'] == 'hero_proc' and not x['is_error']]"
LAST=$(call router mcp_log_brief_list '{"limit":1}' | python3 -c 'import json,sys; print(json.load(sys.stdin)[0]["id"])')
is "with all of it" "$(call router mcp_log_get "{\"id\":$LAST}")" "'users__user_list' in a['request_body'] and a['is_error'] and 'user_list' in a['backend_request']"
is "an address that led nowhere too" "$(call router routing_log_list)" "[x for x in a if x['path'] == '/local/test_nope/api/system/rpc' and x['reason'] == 'no rpc.sock for api']"
is "the logs are emptied" "$(call router mcp_log_clear)$(call router routing_log_clear)$(call router mcp_log_list)$(call router routing_log_list)" "a.replace('null', '').replace(chr(10), '') == '[][]'"
is "every service has its place for agents" "$(call router mcp_endpoint_list)" "{x['service']: x['url'] for x in a}['hero_proc'] == '/local/hero_proc/mcp'"
# Pages. All of them are compared with hero_router in compatibility_test/door.sh.
at() { curl -sS -m 10 -o /dev/null -w '%{http_code} %{redirect_url}' --unix-socket "$DOOR" "http://localhost$1" "${@:2}" 2>&1 || true; }
is "a service leads to its page" "$(at /local/hero_proc)" "a == '303 http://localhost/local/hero_proc/ui/'"
is "its page is there" "$(at /local/hero_proc/ui/)" "str(a).startswith('200')"
is "nothing outside of its folder" "$(at /local/hero_proc/ui/%2e%2e/%2e%2e/hero_db/ui/index.html)$(at /local/hero_proc/ui/..%2f..%2f..%2fhero_router/box.key --path-as-is)" "'200' not in str(a)"
is "no path leaves the shared files" "$(at /static/shared/..%2f..%2f..%2fhero_router/box.key --path-as-is)$(at /static/shared/../../x --path-as-is)" "'200' not in a"
is "the pages that are placed" "$(call router pages_mine)" "{'service': 'hero_proc', 'path': 'hero_proc/ui'} in a"
is "the document of a service" "$(call services service_html "{\"service_id\":\"$SERVICE\"}" | wc -c)" "a > 1000000"

# The port, on this machine only. A browser is a program of this account too, so what a page of another site sends is refused.
ports=$(call router router_status | python3 -c 'import json,sys; print(" ".join(json.load(sys.stdin)["tcp_listeners"]))')
is "the port is open, on this machine only" "$ports" "len(a.split()) == 2 and a.split()[0].startswith('127.0.0.1:') and a.split()[1].startswith('[::1]:')"
PORT=http://${ports%% *}
tcp() { curl -sS -m 10 -w ' %{http_code}' "$PORT$1" "${@:2}" 2>&1 || true; }
is "who asks there is this Hero" "$(tcp "/local/$SERVICE/api/router/rpc" -d '{"id":1,"method":"whoami"}')" "'\"role\":\"box\"' in a"
is "it forwards" "$(tcp /local/hero_proc/api/system/rpc -d "$P")" "'\"result\":true' in a"
is "not for another host name" "$(tcp / -H 'Host: test.example')" "str(a).endswith(' 403')"
is "nor for another site" "$(tcp /local/hero_proc/api/system/rpc -H 'Sec-Fetch-Site: cross-site' -d "$P")$(tcp /local/hero_proc/api/system/rpc -H 'Origin: http://test.example' -d "$P")" "a.count(' 403') == 2"
is "nobody says there to be a relay" "$(tcp "/local/$SERVICE/api/users/rpc" -H 'Host: 127.0.0.1' -H 'X-Hero-Person: root' -d '{"id":1,"method":"user_list"}')" "'-32054' in a"
secret() { tcp "/local/$SERVICE/api/secrets/rpc" -d '{"id":1,"method":"secret_status"}' "$@"; }
is "the secrets are locked there" "$(secret)$(tcp /api/secrets/rpc -d '{"id":1,"method":"secret_status"}')$(tcp "/%6cocal/$SERVICE/api/%73ecrets/rpc" -d '{"id":1,"method":"secret_status"}')" "a.count(' 403') == 3 and 'count' not in a"
is "MCP gives none either" "$(tcp "/local/$SERVICE/mcp" -d '{"id":1,"method":"tools/call","params":{"name":"secrets__secret_status"}}')$(tcp "/local/mcp/$SERVICE/secrets" -d '{"id":1,"method":"tools/list"}')" "'count' not in str(a) and 'secrets__' not in str(a)"
is "a wrong code opens nothing" "$(tcp /api/secrets/unlock -d '{"code":"TESTTEST"}')" "str(a).endswith(' 403')"
CODE=$(call secrets secret_unlock_code | python3 -c 'import json,sys; print(json.load(sys.stdin)["code"])')
COOKIE=$(curl -sS -m 10 -o /dev/null -D - "$PORT/api/secrets/unlock" -d "{\"code\":\"$CODE\"}" | tr -d '\r' | sed -n 's/^set-cookie: \([^;]*\);.*/\1/Ip')
is "a code opens them to one browser" "$(secret -H "Cookie: $COOKIE")" "str(a).endswith(' 200') and '\"count\"' in a"
is "once" "$(tcp /api/secrets/unlock -d "{\"code\":\"$CODE\"}")$(secret)" "a.count(' 403') == 2"

# A live stream: the lines of a job of hero_proc, over both doors.
hproc -q job submit test_door_events --exec 'sleep 2; for i in 1 2 3; do echo "test line $i"; done' --timeout-ms 20000 >/dev/null
JOB=$(hproc job list --format json | python3 -c 'import json,sys
def all(x):
    if isinstance(x, dict): yield x; x = list(x.values())
    if isinstance(x, list):
        for y in x: yield from all(y)
print([x for x in all(json.load(sys.stdin)) if x.get("name") == "test_door_events"][0]["sid"])')
A="/local/hero_proc/api/logs/events?job_sid=$JOB"
LINES=$(for _ in 1 2 3 4; do curl -sSN -m 9 --unix-socket "$DOOR" "http://localhost$A" & done; curl -sSN -m 9 "$PORT$A" & wait)
is "five follow a job to its end" "$(printf %s "$LINES" | grep -c '^data: .*test line') $(printf %s "$LINES" | grep -c '^event: log.done')" "a == '15 5'"
is "a stream that is not there" "$(at /local/hero_proc/api/logs/nope)" "str(a).startswith('404')"

# The build farm, which hero_router can reach. Nothing is installed or built: hero_router is never installed by such a job, and
# for a repository that is not there the farm is not asked to build.
is "it knows the farm that is published" "$(call servicedir freshness_list '{"args":{"names":["hero_router"]}}')" "a[0]['verdict'] != 'unknown' and a[0]['installed']"
FARM=$(lab secrets get HERO_BUILD_FARM)
call secrets secret_set "{\"data\":{\"key\":\"HERO_BUILD_FARM\",\"value\":\"$FARM\"}}" >/dev/null
NAMES='{"args":{"names":["hero_router","hero_db","hero_proc","blood_planner","hero_navigator_server","lhumina_code/hero_planner","test_nope","test_nope/test_nope"]}}'
THEIRS=$(curl -sS -m 60 --unix-socket "$HOME/hero/var/sockets/local/hero_router/rpc.sock" http://localhost/local/hero_router/api/servicedir/rpc -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"freshness_list\",\"params\":$NAMES}")
is "what is new is what hero_router says" "{\"ours\":$(call servicedir freshness_list "$NAMES"),\"theirs\":$THEIRS}" "len(a['ours']) == 8 and a['ours'] == a['theirs']['result']"
is "a profile that is none" "$(call servicedir freshness_list '{"args":{"names":["hero_db"],"profile":"fast"}}')" "'-32602' in a and 'release or debug' in a"
E=$(call servicedir ensure_run '{"req":{"names":["hero_router","test_nope/test_nope"],"build_missing":false}}' | tr -d '"')
is "the same again is the same job" "$(call servicedir ensure_run '{"req":{"names":["hero_router","test_nope/test_nope"],"build_missing":false}}' | tr -d '"')" "a == '$E' or len(a) == 36"
is "one is good and one is not" "$(call servicedir ensure_wait "{\"req\":{\"job_id\":\"$E\",\"timeout_ms\":25000}}")" "a['phase'] == 'error' and a['total'] == 2 and a['done'] == 1 and a['failed'] == 1 and a['items'][0]['step'] in ('done', 'skipped') and 'build_missing is off' in a['items'][1]['detail']"
is "with its lines" "$(call servicedir job_lines "{\"cursor\":{\"job_id\":\"$E\",\"since\":0}}")" "a[0].startswith('-- ensure hero_router, test_nope/test_nope on ') and a[-1] == '-- ensure finished: 1 of 2 ready, 1 failed'"
is "no such job" "$(call servicedir ensure_get '{"job_id":"test_nope"}')" "'No such ensure job' in a"

# The models. What is published is merged in at the start and has made the first rows; ours start with test_ and go again.
ai() { call aimodels "$@"; }
row() { ai "$1" "{\"data\":$2}" | tr -d '"'; }
is "the published setup is there" "{\"c\":$(ai ai_connection_list_full),\"m\":$(ai ai_model_list_full),\"r\":$(ai ai_role_list)}" "len(a['c']) > 1 and len(a['m']) > 3 and len(a['r']) > 3 and all(m['connection'] in [c['name'] for c in a['c']] for m in a['m'])"
is "nothing differs from it" "$(ai ai_defaults_plan)" "a['changes'] == []"
C=$(row ai_connection_set '{"name":"test_none","endpoint":"http://127.0.0.1:9/v1","protocol":"openai","key_name":"TEST_NO_KEY"}')
is "a connection, by its name too" "$(ai ai_connection_get '{"sid":"test_none"}')" "a['sid'] == '$C' and a['endpoint'] == 'http://127.0.0.1:9/v1'"
is "a name that is none" "$(row ai_connection_set '{"name":"Test None","endpoint":"http://x","protocol":"openai"}')" "a.startswith('error -32602') and 'must match' in a"
is "a model needs its connection" "$(row ai_model_set '{"name":"test_m","kind":"completion","model":"x","connection":"test_nope"}')" "a.startswith('error -32002')"
M=$(row ai_model_set '{"name":"test_m","kind":"completion","model":"x/y","connection":"test_none"}')
A=$(row ai_alias_set '{"name":"test_role","models":["test_m"],"latency_max":500}')
is "a role that nobody measured" "$(ai ai_resolve '{"req":{"name":"test_role"}}')" "a['alias'] and a['chain'] == ['test_m'] and a['candidates'][0]['verdict'] == 'untested'"
is "what is unknown has no route" "$(ai ai_resolve '{"req":{"name":"test_nope"}}')" "a == 'error -32002: no alias or model named \`test_nope\`'"
for ms in 900 900 900; do ai ai_call_report "{\"req\":{\"route\":\"test_m\",\"ok\":true,\"input_tokens\":10,\"output_tokens\":100,\"ttft_ms\":$ms,\"total_ms\":2000}}" >/dev/null; done
is "its last calls judge it" "$(ai ai_resolve '{"req":{"name":"test_role"}}')" "a['candidates'][0]['verdict'] == 'fail' and a['candidates'][0]['reason'] == 'latency 900 ms > 500 ms (live)' and a['candidates'][0]['source'] == 'live'"
is "and are in its window" "$(ai ai_model_live '{"model":"test_m"}')" "len(a) == 1 and a[0]['calls'] == 3 and a[0]['latency_ms'] == 900"
is "the health of a role" "$(ai ai_roles_health)" "[r['state'] for r in a if r['role'] == 'test_role'] == ['answering']"
is "a list that does not come says why" "$(ai ai_catalog_get '{"connection":"test_none"}')" "a['models'] == [] and 'http://127.0.0.1:9/v1/models' in a['error']"
is "a connection in use stays" "$(ai ai_connection_delete "{\"sid\":\"$C\"}")" "a.startswith('error -32602') and 'test_m' in a"
is "a model in use too" "$(ai ai_model_delete "{\"sid\":\"$M\"}")" "a.startswith('error -32602') and 'test_role' in a"
is "in order they go" "$(ai ai_alias_delete "{\"sid\":\"$A\"}") $(ai ai_model_delete "{\"sid\":\"$M\"}") $(ai ai_connection_delete "{\"sid\":\"$C\"}")" "a == 'true true true'"
is "no call was made" "$(ai ai_call_count '{"req":{}}') $(ai ai_call_totals '{"req":{}}')" "a.startswith('0 ') and '\"calls\": 0' in a.replace(':0', ': 0').replace(':  ', ': ')"

# Real calls: a small cheap model behind hero_router, at its door for programs that know OpenAI. A few hundred tokens in all.
C=$(row ai_connection_set '{"name":"test_real","endpoint":"service:hero_router/rpc","protocol":"openai","key_name":""}')
D=$(row ai_connection_set '{"name":"test_none","endpoint":"http://127.0.0.1:9/v1","protocol":"openai","key_name":""}')
M1=$(row ai_model_set '{"name":"test_gone","kind":"completion","model":"test_no_such","connection":"test_real"}')
M2=$(row ai_model_set '{"name":"test_dead","kind":"completion","model":"x","connection":"test_none"}')
M3=$(row ai_model_set '{"name":"test_live","kind":"completion","model":"deepseek-flash-or","connection":"test_real"}')
A=$(row ai_alias_set '{"name":"test_role","models":["test_dead","test_gone","test_live"]}')
say() { printf '[{"role":"user","content":"%s","tool_call_id":""}]' "$1"; }
is "a chat goes on to the model that answers" "$(ai ai_chat "{\"req\":{\"name\":\"test_role\",\"max_tokens\":600,\"messages\":$(say 'Reply with the single word OK.')}}")" "'OK' in a['text'] and [bool(x['error']) for x in a['call']['attempts']] == [True, True, False] and a['call']['model'] == 'test_live' and a['call']['output_tokens'] > 0 and a['finish_reason'] == 'stop'"
is "one that did not connect is last now" "$(ai ai_resolve '{"req":{"name":"test_role"}}')" "a['chain'] == ['test_gone', 'test_live', 'test_dead']"
is "a tool is called" "$(ai ai_chat "{\"req\":{\"name\":\"test_live\",\"max_tokens\":600,\"messages\":$(say 'Weather in Gent? Use the tool.'),\"tool_choice\":\"required\",\"tools\":[{\"name\":\"weather\",\"description\":\"of a city\",\"parameters\":\"{\\\"type\\\":\\\"object\\\",\\\"properties\\\":{\\\"city\\\":{\\\"type\\\":\\\"string\\\"}}}\"}]}}")" "a['tool_calls'][0]['name'] == 'weather' and 'Gent' in json.loads(a['tool_calls'][0]['arguments'])['city'] and a['finish_reason'] == 'tool_calls'"
is "no model at all" "$(ai ai_chat "{\"req\":{\"name\":\"test_gone\",\"messages\":$(say x)}}")" "a.startswith('error -32603: no model of \`test_gone\` answered: test_gone: provider test_real: not found: HTTP 404')"
ID="test_call_$$"
EVENTS=$(curl -sSN -m 60 --unix-socket "$DOOR" "http://localhost/api/aimodels/events?call_id=$ID" & sleep 0.3; ai ai_chat_start "{\"req\":{\"name\":\"test_live\",\"call_id\":\"$ID\",\"max_tokens\":600,\"messages\":$(say 'Count from 1 to 5.')}}" >/dev/null; wait)
is "a chat is followed while it comes" "$(printf %s "$EVENTS" | python3 -c '
import json, sys
e = [json.loads(l[6:]) for l in sys.stdin if l.startswith("data: ")]
print(json.dumps([e[0]["event"], e[-1]["event"], "".join(x["text"] for x in e if x["event"] == "chat.delta") == e[-1]["text"], "5" in e[-1]["text"]]))')" "a == ['chat.attempt', 'chat.done', True, True]"
is "and is in the log" "$(ai ai_call_get "{\"call_id\":\"$ID\"}")" "a['status'] == 'ok' and a['caller'] == 'local'"
v1() { curl -sS -m 60 -w ' %{http_code}' --unix-socket "$HOME/hero/var/sockets/local/$1/rpc.sock" "http://localhost/v1/$2" "${@:3}"; }
is "programs that know OpenAI" "$(v1 "$SERVICE" chat/completions -H 'Authorization: Bearer x' -d '{"model":"test_live","max_tokens":600,"messages":[{"role":"user","content":"Reply with the single word OK."}]}' | sed 's/ 200$//')" "'OK' in a['choices'][0]['message']['content'] and a['object'] == 'chat.completion' and a['model'] == 'test_live' and a['usage']['total_tokens'] > 0"
is "and Anthropic" "$(v1 "$SERVICE" messages -d '{"model":"test_live","max_tokens":600,"system":"Be short.","messages":[{"role":"user","content":[{"type":"text","text":"Reply with the single word OK."}]}]}' | sed 's/ 200$//')" "a['content'][-1]['type'] == 'text' and 'OK' in a['content'][-1]['text'] and a['stop_reason'] == 'end_turn' and a['id'].startswith('msg_')"
is "as a stream" "$(v1 "$SERVICE" chat/completions -N -d '{"model":"test_live","stream":true,"max_tokens":600,"messages":[{"role":"user","content":"Reply with the single word OK."}]}' | python3 -c '
import json, sys
t = [l[6:].split(" 200")[0].strip() for l in sys.stdin if l.startswith("data: ")]
c = [json.loads(x) for x in t if x != "[DONE]"]
print(json.dumps([t[-1], "".join(x["choices"][0]["delta"].get("content", "") for x in c), c[-1]["choices"][0]["finish_reason"], c[-1]["usage"]["total_tokens"] > 0]))')" "a[0] == '[DONE]' and 'OK' in a[1] and a[2] == 'stop' and a[3]"
is "and one of Anthropic" "$(v1 "$SERVICE" messages -N -d '{"model":"test_live","stream":true,"max_tokens":600,"messages":[{"role":"user","content":"Reply with the single word OK."}]}' | grep '^event: ' | uniq | tr '\n' ' ')" "a.startswith('event: message_start event: content_block_start event: content_block_delta') and a.strip().endswith('event: content_block_stop event: message_delta event: message_stop')"
both() { for s in hero_router "$SERVICE"; do v1 "$s" "$@"; echo; done; }
SAME=""
for p in chat/completions messages; do
    for b in '{}' '{"model":"test_nope","messages":[{"role":"user","content":"x"}]}' '{"model":"fast"}' '{"model":"fast","messages":[{"role":"user","content":[{"type":"audio"}]}]}' '{"model":"fast","messages":[{"role":"user","content":"x"}],"tool_choice":"f"}'; do
        SAME="$SAME$(both $p -d "$b" | uniq | wc -l)"
    done
done
is "refusals are those of hero_router" "$SAME$(both models/test_nope | uniq | wc -l)$(both models/fast | uniq | wc -l)$(both models -H 'X-Hero-Person: x' | uniq | wc -l)" "a == '1' * 13 or a == 1111111111111"
is "no web search without a key for it" "$(ai ai_web_search '{"req":{"query":"blood"}}')$(ai ai_web_fetch '{"req":{"url":"http://127.0.0.1/"}}')" "'no model of \`web\` answered' in a and 'has no key' in a and 'public host' in a"
is "no vectors, sound or picture either" "$(ai ai_embed '{"req":{"name":"test_live","texts":["a"]}}')$(ai ai_speak '{"req":{"name":"test_live","text":"a"}}')$(ai ai_image '{"req":{"name":"test_live","prompt":"a"}}')" "'is a completion model, not a embedding model' in a and 'not a tts model' in a and 'not a image model' in a"
is "a test measures and is kept" "$(ai ai_model_test '{"req":{"model":"test_live","samples":1,"prompt_tokens":200,"output_tokens":100}}')$(ai ai_benchmark_list '{"model":"test_live"}')" "json.loads(a.split('][')[0] + ']')[0]['ok'] and json.loads(a.split('][')[0] + ']')[0]['latency_ms'] > 0 and a.count('tested_at') == 2"
is "they all go again" "$(ai ai_alias_delete "{\"sid\":\"$A\"}") $(for m in $M1 $M2 $M3; do ai ai_model_delete "{\"sid\":\"$m\"}"; done) $(for c in $C $D; do ai ai_connection_delete "{\"sid\":\"$c\"}"; done)" "a.split() == ['true'] * 6"

# A service without HTTP, called over its rpc_bin.sock. The first start of blood_embedder downloads models, so it is not started here.
if [ -S "$HOME/hero/var/sockets/local/blood_embedder/rpc_bin.sock" ]; then
    C=$(row ai_connection_set '{"name":"test_binary","endpoint":"service:blood_embedder/rpc_bin","protocol":"openai"}')
    M1=$(row ai_model_set '{"name":"test_vectors","kind":"embedding","model":"bekko-a8m","connection":"test_binary"}')
    M2=$(row ai_model_set '{"name":"test_order","kind":"rerank","model":"gte-multilingual-reranker-base","connection":"test_binary"}')
    M3=$(row ai_model_set '{"name":"test_no_vectors","kind":"embedding","model":"no-such-model","connection":"test_binary"}')
    is "vectors of a service without HTTP" "$(ai ai_embed '{"req":{"name":"test_vectors","texts":["a small boat","an invoice"]}}')" "[len(v['values']) for v in a['vectors']] == [384, 384]"
    is "and the order of passages" "$(ai ai_rerank '{"req":{"name":"test_order","query":"How do I pay?","documents":["We open at nine.","By card or cash."]}}')" "a['results'][0]['index'] == 1"
    is "an answer of more than one part" "$(ai ai_embed "$(python3 -c 'import json; print(json.dumps({"req": {"name": "test_vectors", "texts": ["blood"] * 256}}))')")" "len(a['vectors']) == 256"
    is "a question of more than one part" "$(python3 -c 'import json; print(json.dumps({"jsonrpc": "2.0", "id": 1, "method": "ai_embed", "params": {"req": {"name": "test_vectors", "texts": ["blood " * 70000] * 3}}}))' | curl -s -m 60 --unix-socket "$DOOR" -H 'content-type: application/json' --data-binary @- "http://localhost/api/aimodels/rpc")" "len(a['result']['vectors']) == 3"
    is "its refusal is told" "$(ai ai_embed '{"req":{"name":"test_no_vectors","texts":["a"]}}')" "'is not served here' in a"
    is "these go again" "$(for m in $M1 $M2 $M3; do ai ai_model_delete "{\"sid\":\"$m\"}"; done) $(ai ai_connection_delete "{\"sid\":\"$C\"}")" "a.split() == ['true'] * 4"
fi

# The network drive: a user of this test, no file of anybody.
DRIVER=7e58$(printf "%036x" "$(date +%s%N)")
web() { curl -s -m 20 -o /dev/null -w '%{http_code}' "$@" || true; }
body() { curl -s -m 20 "$@" || true; }
is "no drive" "$(call router drive_get)" "a == {'open': False, 'services': []}"
is "a drive is of a user" "$(call router drive_open "{\"user_key\":\"$DRIVER\"}")" "'no user of this Hero' in a"
DRV=$(call users user_set "{\"data\":{\"user_key\":\"$DRIVER\",\"name\":\"test_drive\",\"admin\":true}}" | tr -d '"')
STATE=$(call router drive_open "{\"user_key\":\"$DRIVER\"}")
is "a drive" "$STATE" "a['open'] and 18900 <= a['port'] < 19000 and a['user_key'] == '$DRIVER' and a['url'].endswith('/local/')"
URL=$(printf %s "$STATE" | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"])'); TOP=${URL%local/}
is "the same one again" "$(call router drive_open "{\"user_key\":\"$DRIVER\"}")" "a['url'] == '$URL'"
is "its folders" "$(body -X PROPFIND -H 'Depth: 1' "$TOP")" "a.count('<d:response>') == 2 and '/local/</d:href>' in a"
is "a folder of the router is only looked at" "$(web -X PUT -d x "$URL"new)$(web -X DELETE "$URL")$(web "$URL")" "a == 404403405"
is "no depth, a page, another key, another host" "$(web -X PROPFIND "$URL")$(web -H 'Origin: http://x' "$URL")$(web "${URL/hk_/hk_0}")$(web -H 'Host: evil.test' "$URL")" "a == 403403404403"
STAY=$(head -c 3000000 /dev/zero | web -T - "$URL".DS_Store)$(body "$URL".DS_Store | wc -c)$(web -X MOVE -H "Destination: ${URL}._b" "$URL".DS_Store)$(web -I "$URL".DS_Store)$(web -X DELETE "$URL"._b)
is "what a program writes for itself stays here" "$STAY" "a == 2013000000201404204"
is "its key is among the secrets" "$(call secrets secret_find '{"req":{"key":"HERO_DRIVE_KEY"}}')$(call secrets secret_get_by_key '{"key":"HERO_DRIVE_KEY"}' | grep -c hk_)" "a.endswith('1')"
is "closed" "$(call router drive_close)$(call router drive_close)$(web "$URL")" "a == 'truefalse000'"
call users user_delete "{\"sid\":\"$DRV\"}" >/dev/null
is "the farm does not build this router" "$(call router router_upgrade '{"req":{}}')$(call router router_upgrade '{"req":{"services":["hero_db","hero_router"]}}')" "a.count('written in Blood') == 2"
is "a builder has a name" "$(call router router_upgrade '{"req":{"services":["hero_db"],"builder_node":"a b"}}')" "'is not the name of a Hero' in a"

# A second one with the same name must do nothing: not open a store, and not take the doors of the first away.
TWICE=$HOME/hero/var/$SERVICE/test_twice.sqlite
is "a second router with the same name does not start" "$("$BIN" --server "$SERVICE" "$TWICE" 2>&1 | grep -c 'runs already')" "a == 1"
is "and leaves no file and both doors" "$([ ! -e "$TWICE" ] && [ -S "$DOOR" ] && [ -S "${DOOR%rpc.sock}rpc_bin.sock" ] && echo 1)" "a == 1"
is "nor does another program get the door" "$(door /health)" "a['status'] == 'ok'"
is "a HOME of its own has nothing of ours" "$(HOME=/nonexistent "$BIN" services 2>/dev/null | grep -c hero_ || true)" "a == 0"
for f in rpc.sock rpc_bin.sock; do rm -f "$HOME/hero/var/sockets/local/$SERVICE/$f"; done; sleep 1.5
is "a door that is taken away comes back" "$(door /health)" "a['status'] == 'ok'"
is "and so does the socket of the packed calls" "$(call router router_info)" "a['pid'] > 1"
is "and an unknown option makes nothing" "$("$BIN" --server --public 127.0.0.1:1 >/dev/null 2>&1; echo $?)" "a == 2"

echo "$good steps are good"
