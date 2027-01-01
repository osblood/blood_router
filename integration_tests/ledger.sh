#!/usr/bin/env bash
# The door to the apps of a ledger: four real nodes of ../blood_ledger with the app coin, this router, and a second one that
# reaches the same nodes over Mycelium. An ordinary client pays through the address of a group while copies are killed, hang, get a
# new binary, and a node goes. Every call must be done once. Then the limits. First: make -C ../blood_ledger apps.
set -euo pipefail
cd "$(dirname "$0")"
BIN=$1 SERVICE=$2 OTHER=$3
L=$(cd ../../blood_ledger 2>/dev/null && pwd) || { echo "blood_ledger is not beside this repository"; exit 1; }
for x in hledger hcoin try_apps; do [ -x "$L/target/$x" ] || { echo "$L/target/$x is not there: make -C $L apps"; exit 1; }; done
var=$HOME/hero/var sockets=$HOME/hero/var/sockets/local
name=test_ledger_door group=test_ledgerdoor far_group=test_ledgerdoor_far
work=$(cd .. && pwd)/target/ledger_door log=$(cd .. && pwd)/target/ledger_door.log
declare -A pid=()
good=0
call() { timeout 120 "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
far() { timeout 120 "$BIN" call "$OTHER" "$@" 2>&1 || true; }
is() { if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:900}"; exit 1; fi; }
ours() { hproc service list --format json | python3 -c "import json,sys; [print(r['name']) for r in json.load(sys.stdin) if r['name'].startswith('${name}_')]"; }
drop() { for x in call far; do for s in $($x ledgers ledger_group_list | python3 -c 'import json,sys; print(*json.load(sys.stdin))' 2>/dev/null); do $x ledgers ledger_group_delete "{\"sid\":\"$s\"}" >/dev/null; done; done; }
clean() {
  drop || true
  for p in "${pid[@]}"; do kill -9 "$p" 2>/dev/null || true; done
  for s in $(ours); do hproc service remove "$s" >/dev/null 2>&1 || true; done
  pkill -9 -f "$work/bin" 2>/dev/null || true
  rm -rf "$var/${name}"_0? "$sockets/${name}"_0* "$var/sockets/$group" "$var/sockets/$far_group" "$work" "$var/$SERVICE/signing_keys/ledger" "$var/$OTHER/signing_keys/ledger"
}
trap clean EXIT; trap 'exit 1' TERM INT; clean; mkdir -p "$work"; : > "$log"
wait_for() { for _ in $(seq 300); do eval "$1" && return; sleep 0.1; done; echo "WRONG waited for: $1"; tail -8 "$log"; for x in call far; do for g in $group $far_group; do $x ledgers group_copies "{\"name\":\"$g\"}" | cut -c1-600; echo; done; done; exit 1; }
cp "$L/target/hcoin" "$work/one"; cp "$L/target/hcoin" "$work/two"; printf x >> "$work/two"
one=$(sha256sum "$work/one" | cut -c1-64) two=$(sha256sum "$work/two" | cut -c1-64); mv "$work/one" "$work/$one"
for i in 0 1 2 3; do "$L/target/hledger" node name=$name n=4 writers=4 me=$i rpc=yes window=0 engine=apps port=47760 >>"$log" 2>&1 & pid[n$i]=$!; done
for i in 0 1 2 3; do wait_for "[ -S '$sockets/${name}_0$i/rpc_bin.sock' ]"; done
for i in 0 1 2 3; do "$L/target/hledger" apps ledger=$name node=${name}_0$i beside=${name}_0$i folder="$work/bin$i" from="$work/{sha256}" >>"$log" 2>&1 & pid[k$i]=$!; done
"$L/target/try_apps" release $name coin 1 "$one" 0 >>"$log" 2>&1
for i in 0 1 2 3; do wait_for "[ -S '$sockets/${name}_0${i}_coin/rpc_bin.sock' ]"; done

# The group, and its key.
NODE="{\"hero\":\"\",\"service\":\"${name}_00\",\"apps\":\"{node}_{app}\"}"
RULE='{"method":"coin/transfer","amount":"input.amount","ask_above":1000,"most_a_day":20000,"calls_a_day":5000}'
G() { printf '{"data":{"name":"%s","ledger":"%s","nodes":[%s],"apps":["coin"],"rules":[%s]}}' "$1" "$name" "$2" "$3"; }
is "a group" "$(call ledgers ledger_group_set "$(G $group "$NODE" "$RULE")")" "isinstance(a, str) and 'rror' not in a and len(a) < 20"
is "not twice" "$(call ledgers ledger_group_set "$(G $group "$NODE" "$RULE")")" "'there is a group' in str(a)"
is "nor a Hero with that name" "$(call remoting remote_router_set "{\"data\":{\"pubkey\":\"$(printf 'ab%.0s' $(seq 32))\",\"name\":\"$group\"}}")" "'group of a ledger' in str(a)"
US=$(call ledgers key_address | tr -d '"')
is "an address of its own, which stays" "$(call ledgers key_address)" "a == '$US' and len(a) == 64"
"$L/target/try_apps" money $name "$US" >>"$log" 2>&1
wait_for "[ \$(call ledgers group_copies '{\"name\":\"$group\"}' | python3 -c 'import json,sys; print(sum(x[\"up\"] for x in json.load(sys.stdin)))') = 4 ]"
is "it found the other three nodes itself" "$(call ledgers group_copies "{\"name\":\"$group\"}")" "len(a) == 4 and all(x['up'] and x['height'] > 0 for x in a) and any(x['writer'] for x in a)"

DOOR=$sockets/$SERVICE/rpc.sock
pay() { curl -sS -m 100 --unix-socket "$DOOR" "http://localhost/$group/coin/api/coin/rpc" -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"transfer\",\"params\":{\"input\":{\"to\":\"$US\",\"amount\":$1,\"memo\":\"test_$2\"}}}" "${@:3}" 2>&1 || true; }
ask() { curl -sS -m 60 --unix-socket "$DOOR" "http://localhost/$1" -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"$2\",\"params\":$3}" "${@:4}" 2>&1 || true; }
is "a read as JSON" "$(ask $group/coin/api/coin/rpc balance_of "{\"owner\":\"$US\"}")" "a['result'] == 1000000"
is "a payment as JSON" "$(pay 10 json)" "a['result']['amount'] == 10 and a['result']['sender'] == '$US' and a['result']['height'] > 0"
is "what the app itself refuses" "$(ask $group/coin/api/coin/rpc transfer "{\"input\":{\"to\":\"\",\"amount\":1,\"memo\":\"\"}}")" "a['error']['code'] < 0 and a['error']['code'] not in (-32090, -32058)"
is "a visitor gets nothing" "$(ask $group/coin/api/coin/rpc balance_of "{\"owner\":\"$US\"}" -H 'x-hero-peer: x')" "'only this Hero and its admins' in a['error']['message']"
is "its definitions" "$(curl -sS --unix-socket "$DOOR" "http://localhost/$group/coin/api/coin/openrpc.json")" "any(m['name'].endswith('transfer') for m in a['methods'])"
is "no app, no address" "$(ask $group/names/api/names/rpc x '{}')" "'error' in a"

echo "== the screens of the app, as a window asks for them"
R=$group/hero_router/api
is "the screens of this ledger" "$(ask $R/services/rpc happ_list '{"req":{"hero":"","kind":"happs2"}}')" "[(x['service'], x['happ']['name'], len(x['hash'])) for x in a['result']] == [('coin', 'money', 64)]"
ask $R/services/rpc metadata_pack '{"req":{"hero":"","service":"coin"}}' > "$work/pack_group"
call services metadata_pack "{\"req\":{\"hero\":\"\",\"service\":\"${name}_00_coin\"}}" > "$work/pack_here"
is "the same files as the app at a node has" "$(python3 - "$work/pack_group" "$work/pack_here" <<'P'
import json, sys
a, b = json.load(open(sys.argv[1]))["result"], json.load(open(sys.argv[2]))
print(json.dumps([a["hash"] == b["hash"], a["packed"] == b["packed"], len(str(a["packed"])) > 1000]))
P
)" "a == [True, True, True]"
is "no screens of an app that is not on it" "$(ask $R/services/rpc metadata_pack '{"req":{"hero":"","service":"hero_proc"}}')" "'has no app hero_proc' in a['error']['message']"
is "the address that signs" "$(ask $R/ledgers/rpc key_address '{}')" "a['result'] == '$US'"
is "a screen from the ledger gives no yes" "$(ask $R/ledgers/rpc call_answer '{"req":{"sid":"0001","yes":true}}')" "'ask \`local\`' in a['error']['message']"
is "and changes no limits" "$(ask $R/ledgers/rpc ledger_group_list_full '{}')" "'ask \`local\`' in a['error']['message']"
is "nor gets at the rest of this Hero" "$(ask $R/secrets/rpc secret_list '{}')" "'error' in a"
is "a visitor gets no address" "$(ask $R/ledgers/rpc key_address '{}' -H 'x-hero-peer: x')" "'only this Hero and its admins' in a['error']['message']"

echo "== who calls"
mint() { ask $group/coin/api/coin/rpc mint "{\"input\":{\"to\":\"$US\",\"amount\":5}}"; }
said=$(mint)
is "a method without a rule is asked" "$said" "a['error']['code'] == -32090"
sid=$(python3 -c 'import json,sys; d=json.load(sys.stdin)["error"]["data"]; print((json.loads(d) if isinstance(d, str) else d)["ask"])' <<< "$said")
call ledgers call_answer "{\"req\":{\"sid\":\"$sid\",\"yes\":true}}" > /dev/null
is "an admin of this Hero is no admin of the app" "$(mint)" "'only for an admin of this app' in a['error']['message']"
is "nor has a read the rights of this Hero" "$(ask $group/coin/api/coin/rpc export '{"dir":"/"}')" "'only a caller of this Hero itself' in a['error']['message']"

echo "== an ordinary client, on the socket of the group"
timeout 60 "$L/target/try_apps" plain $name $group/coin 40
of() { pgrep -f "$1/hcoin ledger=$name node=${name}_0$2 " | head -1 || true; }
if [ -z "${QUICK:-}" ]; then
echo "== the same while all nodes get a new binary, copies are killed, one hangs, and a node goes"
timeout 90 "$L/target/try_apps" plain $name $group/coin ${CALLS:-280} & client=$!
mv "$work/two" "$work/$two"; "$L/target/try_apps" release $name coin 1 "$two" 0 >>"$log" 2>&1
for i in 0 1 2 3; do wait_for "[ -n \"\$(of $two $i)\" ]"; done
wait_for "[ -z \"\$(of $one 0)\$(of $one 1)\$(of $one 2)\$(of $one 3)\" ]"
for i in 0 1 2 3 0 1 2 3; do kill -9 "$(of $two $i)" 2>/dev/null || true; sleep 1; done
wait_for "[ -n \"\$(of $two 1)\" ]"; hang=$(of $two 1); kill -STOP "$hang"; sleep 4; kill -CONT "$hang"; kill -9 "${pid[n2]}"
kill -0 $client 2>/dev/null || echo "note: the client was done before the trouble was"
wait $client || { echo "WRONG: a call was lost, or there was no time for all"; exit 1; }
good=$((good + 2))
else two=$one; fi

echo "== the limits"
# Its own rule counts what went: one line for each.
is "a large one is asked" "$(pay 5000 big)" "a['error']['code'] == -32090 and '5000 is more than 1000' in a['error']['message']"
A=$(call ledgers calls_asked | python3 -c 'import json,sys; print(json.load(sys.stdin)[-1]["sid"])')
is "asked once, however often it comes" "$(pay 5000 big >/dev/null; call ledgers calls_asked)" "[x['amount'] for x in a] == [999999999, 5000] and a[1]['method'] == 'coin/transfer' and 'test_big' in a[1]['params']"
is "a yes" "$(call ledgers call_answer "{\"req\":{\"sid\":\"$A\",\"yes\":true}}")" "a['state'] == 'allowed'"
is "is not for another call" "$(pay 5001 big)" "a['error']['code'] == -32090"
is "but for this one" "$(pay 5000 big)" "a['result']['amount'] == 5000"
is "and once" "$(pay 5000 big)" "a['error']['code'] == -32090"
B=$(call ledgers calls_asked | python3 -c 'import json,sys; print([x["sid"] for x in json.load(sys.stdin) if x["amount"] == 5000][0])')
call ledgers call_answer "{\"req\":{\"sid\":\"$B\",\"yes\":false}}" >/dev/null
is "a no" "$(pay 5000 big)" "a['error']['code'] == -32091"
is "nobody answers twice" "$(call ledgers call_answer "{\"req\":{\"sid\":\"$B\",\"yes\":true}}")" "'does not wait' in str(a)"
is "a method without a rule is asked" "$(ask $group/coin/api/coin/rpc burn '{"amount":1}')" "a['error']['code'] == -32090 and 'no rule' in a['error']['message']"
is "nobody writes what was signed" "$(call ledgers ledger_call_set '{"data":{"group":"x","app":"x","method":"x","params":"","mark":"","amount":0,"day":"","state":"allowed","asked":false,"why":"","by":"","at":0,"height":0,"number":0}}')" "'written by the router' in str(a)"
S=$(call ledgers ledger_group_list | python3 -c 'import json,sys; print(json.load(sys.stdin)[0])')
SUM=$(call ledgers ledger_call_list_full | python3 -c 'import json,sys; print(sum(x["amount"] for x in json.load(sys.stdin) if not x["asked"] and x["state"] == "done"))')
call ledgers ledger_group_set "$(G $group "$NODE" "{\"method\":\"coin/transfer\",\"amount\":\"input.amount\",\"most_a_day\":$((SUM + 100))}" | sed "s/\"data\":{/\"data\":{\"sid\":\"$S\",/")" >/dev/null
is "up to the limit of a day" "$(pay 100 day)" "a['result']['amount'] == 100"
is "and no further" "$(pay 1 day2)" "a['error']['code'] == -32090 and 'went today' in a['error']['message']"
is "the list, newest first" "$(call ledgers calls_last "{\"name\":\"$group\"}")" "a[0]['state'] == 'asked' and a[1]['amount'] == 100 and a[1]['state'] == 'done' and a[1]['height'] > 0 and a[1]['number'] > 40"

echo "== another Hero, over Mycelium"
HERE=$(call mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
THERE=$(far mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
N() { printf '{"hero":"%s","service":"%s_0%s","apps":"{node}_{app}"}' "$HERE" "$name" "$1"; }
is "a group there" "$(far ledgers ledger_group_set "$(G $far_group "$(N 0),$(N 1)" "$RULE")")" "isinstance(a, str) and len(a) < 20"
is "without rights here it reaches none" "$(far ledgers group_copies "{\"name\":\"$far_group\"}")" "len(a) == 2 and not any(x['up'] for x in a) and all(x['why'] for x in a)"
call remoting access_grant_set "{\"data\":{\"subject\":\"$THERE\",\"access\":[{\"service\":\"${name}_00_coin\"},{\"service\":\"${name}_01_coin\"}]}}" >/dev/null
THEM=$(far ledgers key_address | tr -d '"')
is "its key is another one" "\"$THEM\"" "len(a) == 64 and a != '$US'"
"$L/target/try_apps" money $name "$THEM" >>"$log" 2>&1
wait_for "[ \$(far ledgers group_copies '{\"name\":\"$far_group\"}' | python3 -c 'import json,sys; print(sum(x[\"up\"] for x in json.load(sys.stdin)))') = 2 ]"
timeout 90 "$L/target/try_apps" plain $name $far_group/coin 15
timeout 90 "$L/target/try_apps" plain $name $far_group/coin 60 & client=$!
sleep 1; kill -9 "$(of $two 0)"; sleep 2; kill -9 "$(of $two 1)"
wait $client || { echo "WRONG: a call over Mycelium was lost"; exit 1; }
good=$((good + 2))

echo "== the key"
is "a short password is refused" "$(call ledgers key_copy '{"password":"abc"}')" "'password' in str(a)"
COPY=$(call ledgers key_copy '{"password":"test words of a ledger"}' | tr -d '"')
is "a copy, sealed" "\"$COPY\"" "a.startswith('ledgerkey1.$US.')"
R() { printf '{"req":{"text":"%s","password":"%s","replace":%s}}' "$1" "$2" "$3"; }
is "not over another key" "$(far ledgers key_restore "$(R "$COPY" "test words of a ledger" false)")" "'has a key already' in str(a)"
is "not with other words" "$(far ledgers key_restore "$(R "$COPY" "other words of a ledger" true)")" "'wrong password' in str(a)"
is "its own key is still there" "$(far ledgers key_address)" "a == '$THEM'"
is "put there" "$(far ledgers key_restore "$(R "$COPY" "test words of a ledger" true)")" "a == '$US'"
is "it signs with that now" "$(far ledgers key_address)" "a == '$US'"
S=$(call ledgers ledger_group_list | python3 -c 'import json,sys; print(json.load(sys.stdin)[0])')
call ledgers ledger_group_delete "{\"sid\":\"$S\"}" >/dev/null
is "a group that is gone has no address" "$(ask $group/coin/api/coin/rpc balance_of "{\"owner\":\"$US\"}")" "a['error']['code'] != 0 and not __import__('os').path.exists('$var/sockets/$group/coin/rpc_bin.sock')"
echo "$good good"
