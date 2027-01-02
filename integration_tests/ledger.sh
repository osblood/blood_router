#!/usr/bin/env bash
# A ledger behind this router: four real nodes of ../blood_ledger with the app coin, and two clients of it on this Hero. The clients
# sign; the router only lets the owner through, shows their screens, and brings a yes. Nobody else may get anything signed.
# That a client does each call once while nodes fall out is tested where it is made: integration_test/group.sh in blood_ledger.
# First: hlab make apps in ../blood_ledger.
set -euo pipefail
cd "$(dirname "$0")"
BIN=$1 SERVICE=$2 OTHER=$3
L=$(cd ../../blood_ledger 2>/dev/null && pwd) || { echo "blood_ledger is not beside this repository"; exit 1; }
for x in hledger hcoin try_apps; do [ -x "$L/target/$x" ] || { echo "$L/target/$x is not there: hlab make apps in $L"; exit 1; }; done
var=$HOME/hero/var sockets=$HOME/hero/var/sockets H=$L/target/hledger
export TRY_LEDGER=test_ledger_door TRY_NAME=test_ledgerdoor TRY_PORT=47880
ann=$TRY_NAME bob=test_ledgerdoor_bob old=test_ledgerdoor_old
work=$(cd .. && pwd)/target/ledger_client_test
good=0
call() { timeout 60 "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
far() { timeout 60 "$BIN" call "$OTHER" "$@" 2>&1 || true; }
is() { if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:900}"; exit 1; fi; }
clean() {
  for c in $bob $old; do "$H" client remove $c --delete-key >/dev/null 2>&1 || true; done
  "$H" dev down >/dev/null 2>&1 || true
  rm -f "${work:?}/group" "${work:?}/here" "${var:?}/${SERVICE:?}/signing_keys/ledger/client.key"
}
trap clean EXIT; trap 'exit 1' TERM INT; clean; mkdir -p "$work"
wait_for() { for _ in $(seq 300); do eval "$1" && return; sleep 0.1; done; echo "WRONG waited for: $1"; exit 1; }
"$H" dev up >/dev/null; "$H" dev app coin "$L/target/hcoin" >/dev/null
start=$var/$TRY_LEDGER/start.json
add() { "$H" client add "$1" --start "$start" --no-mycelium --node ${TRY_LEDGER}_00 --node ${TRY_LEDGER}_01 --node ${TRY_LEDGER}_02 --node ${TRY_LEDGER}_03 "${@:2}"; }
add $bob --free 0 --pay-a-day 1000 >/dev/null
for c in $ann $bob; do wait_for "[ -S '$sockets/$c/coin/rpc.sock' ] && [ -S '$sockets/$c/hero_router/rpc_bin.sock' ]"; done

echo "== the clients, as the router shows them"
G=$(call ledgers ledger_group_list_full)
is "both are there by themselves" "$G" "{x['name'] for x in a} >= {'$ann', '$bob'} and all(x['apps'] == ['coin'] for x in a if x['name'] in ('$ann', '$bob'))"
of() { python3 -c "import json,sys; print([x['$2'] for x in json.load(sys.stdin) if x['name'] == '$1'][0])" <<< "$G"; }
ANN=$(of $ann address) BOB=$(of $bob address)
is "each with an address and limits of its own" "$G" "len('$ANN') == len('$BOB') == 64 and '$ANN' != '$BOB' and [(x['free'], x['pay_a_day']) for x in a if x['name'] == '$bob'] == [(0, 1000)]"
is "the same address as the client says" "$("$H" client list | grep "^$bob ")" "'$BOB' in a"
is "no single address when there are several" "$(call ledgers key_address)" "'an address of its own' in str(a)"
is "a Hero cannot have that name" "$(call remoting remote_router_set "{\"data\":{\"pubkey\":\"$(printf 'ab%.0s' $(seq 32))\",\"name\":\"$bob\"}}")" "'client of a ledger' in str(a)"
sleep 3
is "the copies at the four nodes" "$(call ledgers group_copies "{\"name\":\"$bob\"}")" "len(a) == 4 and all(x['up'] and x['height'] > 0 and x['app'] == 'coin' for x in a)"
for x in "$ANN" "$BOB"; do "$H" dev money "$x" 100000 >/dev/null; done

DOOR=$sockets/local/$SERVICE/rpc.sock
ask() { curl -sS -m 60 --unix-socket "$DOOR" "http://localhost/$1" -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"$2\",\"params\":$3}" "${@:4}" 2>&1 || true; }
C=$bob/coin/api/coin/rpc
pay() { ask $C transfer "{\"input\":{\"to\":\"$ANN\",\"amount\":$1,\"memo\":\"test_$2\"}}" "${@:3}"; }
bal() { ask $C balance_of "{\"owner\":\"$BOB\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["result"])'; }

echo "== calls through the router"
is "a read" "$(ask $C balance_of "{\"owner\":\"$BOB\"}")" "a['result'] == 100000"
is "a payment, signed by the client" "$(pay 10 json)" "a['result']['amount'] == 10 and a['result']['sender'] == '$BOB' and a['result']['height'] > 0"
is "what the app itself refuses" "$(ask $C transfer '{"input":{"to":"","amount":1,"memo":""}}')" "a['error']['code'] < 0 and a['error']['code'] not in (-32090, -32058)"
is "its definitions" "$(curl -sS --unix-socket "$DOOR" "http://localhost/$bob/coin/api/coin/openrpc.json")" "any(m['name'].endswith('transfer') for m in a['methods'])"
is "no app, no address" "$(ask $bob/names/api/names/rpc x '{}')" "'error' in a"
timeout 60 "$L/target/try_apps" plain $TRY_LEDGER $ann/coin 20
good=$((good + 1))

echo "== nobody but the owner gets anything signed"
PERSON=$(printf 'cd%.0s' $(seq 20)) WAS=$(bal)
for h in "x-hero-peer: x" "x-hero-person: $PERSON" "x-hero-user: x" "x-hero-source: proxy"; do
  is "not with ${h%%:*}" "$(pay 1 visitor -H "$h")" "a['error']['code'] == -32054 and 'only this Hero and its admins' in a['error']['message']"
  is "nor a read" "$(ask $C balance_of "{\"owner\":\"$BOB\"}" -H "$h")" "a['error']['code'] == -32054"
  is "nor its address" "$(ask $bob/hero_router/api/ledgers/rpc key_address '{}' -H "$h")" "a['error']['code'] == -32054"
done
is "nothing was paid" "$(bal)" "a == $WAS"
# An app's screen can send any call to /<client>/...: it must not reach the place where a yes is given.
for m in about calls_asked; do is "nobody asks the client itself: $m" "$(ask $bob/hledger_client/api/client/rpc $m '{}')" "a['error']['code'] == -32054"; done
is "nor gives a yes there" "$(ask $bob/hledger_client/api/client/rpc call_answer '{"req":{"id":1,"yes":true}}')" "a['error']['code'] == -32054"

echo "== the screens of the app, as a window asks for them"
R=$bob/hero_router/api
is "the screens of this ledger" "$(ask $R/services/rpc happ_list '{"req":{"hero":"","kind":"happs2"}}')" "[(x['service'], x['happ']['name'], len(x['hash'])) for x in a['result']] == [('coin', 'money', 64)]"
ask $R/services/rpc metadata_pack '{"req":{"hero":"","service":"coin"}}' > "$work/group"
call services metadata_pack "{\"req\":{\"hero\":\"\",\"service\":\"${TRY_LEDGER}_00_coin\"}}" > "$work/here"
is "the same files as the app at a node has" "$(python3 -c "
import json
a, b = json.load(open('$work/group'))['result'], json.load(open('$work/here'))
print(json.dumps([a['hash'] == b['hash'], a['packed'] == b['packed'], len(str(a['packed'])) > 1000]))")" "a == [True, True, True]"
is "no screens of an app that is not on it" "$(ask $R/services/rpc metadata_pack '{"req":{"hero":"","service":"hero_proc"}}')" "'has no app hero_proc' in a['error']['message']"
is "the address that signs" "$(ask $R/ledgers/rpc key_address '{}')" "a['result'] == '$BOB'"
is "its own calls, not those of another client" "$(ask $R/ledgers/rpc calls_last "{\"name\":\"$ann\"}")" "a['result'] and all(x['group'] == '$bob' for x in a['result'])"
is "a screen from the ledger gives no yes" "$(ask $R/ledgers/rpc call_answer "{\"req\":{\"group\":\"$bob\",\"id\":1,\"yes\":true}}")" "'ask \`local\`' in a['error']['message']"
is "nor gets at the rest of this Hero" "$(ask $R/secrets/rpc secret_list '{}')" "'error' in a"

echo "== limits are of the client, and the router brings the yes"
is "above the limit it is asked" "$(pay 5000 big)" "a['error']['code'] == -32090 and 'more than 1000' in a['error']['message']"
pay 5000 big >/dev/null
W=$(call ledgers calls_asked)
is "asked once, however often it comes" "$W" "[(x['amount'], x['method'], x['state']) for x in a if x['group'] == '$bob'] == [(5000, 'coin/transfer', 'asked')]"
id() { call ledgers calls_asked | python3 -c "import json,sys; print([x['id'] for x in json.load(sys.stdin) if x['group'] == '$bob' and x['amount'] == $1][-1])"; }
yes() { call ledgers call_answer "{\"req\":{\"group\":\"$bob\",\"id\":$1,\"yes\":$2}}"; }
is "a yes" "$(yes "$(id 5000)" true)" "'make the same call again' in str(a)"
is "it waits no more" "$(call ledgers calls_asked)" "not [x for x in a if x['group'] == '$bob']"
is "is not for another call" "$(pay 5001 big)" "a['error']['code'] == -32090"
is "but for this one" "$(pay 5000 big)" "a['result']['amount'] == 5000"
is "and once" "$(pay 5000 big)" "a['error']['code'] == -32090"
yes "$(id 5000)" false >/dev/null
is "a no" "$(pay 5000 big)" "a['error']['code'] == -32091"
is "other calls than payments, with none free" "$(ask $C burn '{"amount":1}')" "a['error']['code'] == -32090"
is "no yes to what does not wait" "$(yes 999999 true)" "'no call 999999 waits' in str(a)"
is "nor at a client that is not there" "$(call ledgers call_answer '{"req":{"group":"test_nobody","id":1,"yes":true}}')" "'no client' in str(a)"
is "what was signed, newest first" "$(call ledgers calls_last "{\"name\":\"$bob\"}")" "[x['amount'] for x in a if x['state'] == 'done'] == [5000, 10] and a[0]['height'] > 0 and a[0]['at'] and [x['state'] for x in a].count('failed') == 1"

echo "== another Hero"
NEAR=$(call mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
THERE=$(far mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["node_pubkey"])')
call remoting access_grant_set "{\"data\":{\"subject\":\"$THERE\",\"admin\":true,\"access\":[]}}" >/dev/null
far remoting remote_router_set "{\"data\":{\"pubkey\":\"$NEAR\",\"name\":\"test-near\"}}" >/dev/null
over() { curl -sS -m 60 --unix-socket "$sockets/local/$OTHER/rpc.sock" "http://localhost/test-near/${3:-$SERVICE}/api/$1/rpc" -H 'content-type: application/json' -d "{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"$2\",\"params\":{}}" 2>&1 || true; }
is "an admin there gets through to this router" "$(over mycelium node_status)" "a['result']['node_pubkey'] == '$NEAR'"
is "but to no app of a client" "$(over coin total_supply "$bob")" "'error' in a and 'result' not in a"
is "but not to what waits at a client" "$(over ledgers calls_asked)" "'its own admins' in str(a.get('error', ''))"

echo "== the key that an earlier router signed with"
# Made by the last router that signed, for this test only.
WANT=713220c3a0cb3fa63a5220f9b046bc21e80b2fbf84806095cd1da3b338246ea9
COPY=ledgerkey1.$WANT.f4868a1682fa4533f24af348337bb0f5ba21fbd1029c1e079bed4cc565ed8cac6146c9b30faf4bcceeee879f3c17e4b16382239d89818fe13e061aad1596d20639bf76dbc8df1e110bf932f6453002c3180c276c39b9c5458c2e8cf87691d651b422c44a8e6d3ffd4d3cb6c1f66618d158fc0fb0146004f2
O() { call ledgers key_out "{\"req\":{\"text\":\"$1\",\"password\":\"$2\"}}"; }
is "a router without one makes none" "$(O "" "")" "'has no key for a ledger' in str(a)"
is "not with other words" "$(O "$COPY" "other words of a ledger")" "'password' in str(a)"
K=$(O "$COPY" "test words of a ledger" | tr -d '"')
is "in a file that only its owner reads" "\"$(stat -c %a "$K")\"" "str(a) == '600'"
is "a client that takes it has the same address" "$(add $old --key "$K" | head -1)" "'$WANT' in str(a)"

echo "== a client that stops"
"$H" client remove $bob >/dev/null
is "is not there any more" "$(call ledgers ledger_group_list_full)" "'$bob' not in [x['name'] for x in a]"
is "and has no address" "$(ask $C balance_of "{\"owner\":\"$BOB\"}")" "'error' in a"
echo "$good good"
