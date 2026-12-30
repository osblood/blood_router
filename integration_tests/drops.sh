#!/usr/bin/env bash
# Drops and pools: what one router does alone, and what the two test routers do together over the network between Heroes.
# Both have a folder of drops of their own. All pools and drops it makes are gone at the end.
set -euo pipefail
. "$(dirname "$0")/mac.sh"
BIN=$1 SERVICE=$2 OTHER=$3
good=0
call() { timeout 100 "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
far() { timeout 100 "$BIN" call "$OTHER" "$@" 2>&1 || true; }
is() {
  if printf "%s" "$2" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)"; then good=$((good + 1)); echo "ok    $1"; else echo "WRONG $1: ${2:0:600}"; exit 1; fi
}
# until NAME COMMAND PYTHON: asks again for up to 40 seconds.
until_() { local a; for _ in $(seq 80); do a=$(eval "$2"); if printf "%s" "$a" | python3 -c "
import json, sys
a = sys.stdin.read()
try: a = json.loads(a)
except ValueError: pass
sys.exit(0 if ($3) else 1)" 2>/dev/null; then break; fi; sleep 0.5; done; is "$1" "$a" "$3"; }
field() { python3 -c "import json,sys; print(json.load(sys.stdin)$1)"; }
d() { call droppool "$@"; }
f() { far droppool "$@"; }
DOOR=$HOME/hero/var/sockets/local/$SERVICE/rpc.sock
FARDOOR=$HOME/hero/var/sockets/local/$OTHER/rpc.sock
get() { curl -sS -m 60 --unix-socket "$DOOR" "http://localhost$1" "${@:2}" 2>&1 || true; }
MARK=$(date +%s%N | tail -c 9)
P=test_$MARK

# Alone.
is "the store" "$(d store_info)" "a['max_mbytes'] == 10240 and a['drops'] >= 0"
WORDS="a test drop $MARK"
HASH=$(d drop_add "{\"data\":\"$(printf %s "$WORDS" | base64 -w0)\"}" | field "['hash']")
is "its name is its hash" "$HASH" "len(sys.argv) == 1 and len('$HASH') == 48"
is "a drop of the wrong form" "$(d drop_add '{"data":"***"}')" "'not base64' in a"
is "it is here" "$(d drop_local "{\"hash\":\"$HASH\"}")$(d local_drop_get "{\"hash\":\"$HASH\"}")" "'complete' in a.lower() and '\"size\":${#WORDS}' in a and '\"pins\":[]' in a"
is "a part of it" "$(d drop_read "{\"req\":{\"hash\":\"$HASH\",\"offset\":2,\"length\":4}}" | tr -d '"' | base64 -d)" "a == 'test'"
is "behind its end is nothing" "$(d drop_read "{\"req\":{\"hash\":\"$HASH\",\"offset\":999,\"length\":4}}")" "a == ''"
is "one that is not here" "$(d local_drop_get "{\"hash\":\"$(printf '00%.0s' $(seq 24))\"}")" "'-32042' in a"
is "a name that is none" "$(d drop_local '{"hash":"../x"}')" "'48 lowercase hex characters' in a"
is "at the door" "$(get "/drops/$HASH?name=x.txt")" "a == '$WORDS'"
is "how it is given" "$(get "/drops/$HASH?name=x.txt" -D - -o /dev/null)" "'content-length: ${#WORDS}' in a.lower() and 'etag: \"$HASH\"' in a.lower() and 'text/plain' in a and 'immutable' in a and 'inline; filename=\"x.txt\"' in a and 'chunked' not in a.lower()"
is "its head only" "$(get "/drops/$HASH" -I)" "'200' in a and 'content-length: ${#WORDS}' in a.lower() and 'application/octet-stream' in a"
is "a part at the door" "$(get "/drops/$HASH" -r 2-5 -w ' %{http_code}')" "a == 'test 206'"
is "a part that is not there" "$(get "/drops/$HASH" -r 900- -w '%{http_code}')" "a == 416"
is "no list" "$(get /drops -o /dev/null -w '%{http_code}')$(get /drops/ -o /dev/null -w '%{http_code}')$(get /drops/xx -o /dev/null -w '%{http_code}')$(get "/drops/$(printf '00%.0s' $(seq 24))" -o /dev/null -w '%{http_code}')" "a == 404404400404"
is "nobody else has one pulled" "$(get "/drops/$(printf '00%.0s' $(seq 24))?pool=x" -H 'x-hero-person;' -w '%{http_code}')" "'admins only' in a and '403' in a"
is "a pool that is not known" "$(d pool_info "{\"name\":\"$P\"}")" "'-32040' in a and 'introduce it first' in a"
is "what only the pools write" "$(d pool_delete '{"sid":"x"}')$(d seed '{"dir":"/x"}')" "a.count('is written by the droppool engine') == 2"

# A big file, of more pieces than go at once.
BIG=$HOME/hero/var/$SERVICE/test_big_$MARK
head -c 23000001 /dev/urandom > "$BIG"
trap 'rm -f "$BIG"' EXIT
SUM=$(sha256sum < "$BIG" | cut -c1-64)
LARGE=$(d drop_add_file "{\"path\":\"$BIG\"}" | field "['hash']")
is "a file as a drop" "$(d local_drop_get "{\"hash\":\"$LARGE\"}")" "a['size'] == 23000001"
is "how much it is, though it streams" "$(get "/drops/$LARGE" -D - -o /dev/null)$(get "/drops/$LARGE" -I)" "'x-hero-drop-size: 23000001' in a.lower() and 'content-length: 23000001' in a.lower()"
is "whole at the door" "$(get "/drops/$LARGE" | sha256sum | cut -c1-64)" "str(a) == '$SUM' or a == '$SUM'"

# Together.
call mycelium node_enable > /dev/null; far mycelium node_enable > /dev/null
US=$(call mycelium node_status | field "['node_pubkey']"); FAR=$(far mycelium node_status | field "['node_pubkey']")
is "a pool" "$(d pool_create "{\"req\":{\"name\":\"$P\",\"quota_mbytes\":100,\"default_copies\":2,\"max_drop_mbytes\":50}}")" "a['name'] == '$P' and a['founder'] == '$US' and a['sid']"
is "not twice" "$(d pool_create "{\"req\":{\"name\":\"$P\"}}")" "'already known' in a"
is "its first member" "$(d member_view_list "{\"pool\":\"$P\"}")" "len(a) == 1 and a[0]['member']['roles']['admin'] and a[0]['quota_mbytes'] == 100"
is "a drop for it" "$(d drop_write "{\"req\":{\"pool\":\"$P\",\"hash\":\"$HASH\",\"copies\":2,\"wait\":true}}")" "a['nodes'] == ['$US'] and a['copies_short'] == 1 and a['located'] == ['$US']"
is "where it is" "$(d drop_locate "{\"req\":{\"pool\":\"$P\",\"hash\":\"$HASH\"}}")" "a['size'] == ${#WORDS} and [h['node'] for h in a['holders']] == ['$US']"
is "another Hero gets to know it" "$(f pool_introduce "{\"req\":{\"name\":\"$P\",\"contact\":\"$US\",\"local_name\":\"other_$P\"}}")" "a['name'] == 'other_$P' and a['remote'] == '$P' and a['contacts'] == ['$US']"
is "where it is nobody" "$(f member_mine "{\"pool\":\"other_$P\"}")$(f member_view_list "{\"pool\":\"other_$P\"}")" "'\"admin\":false' in a and '-32041' in a"
is "but reads" "$(f drop_exists "{\"req\":{\"pool\":\"other_$P\",\"hash\":\"$HASH\"}}")$(f drop_get "{\"req\":{\"pool\":\"other_$P\",\"hash\":\"$HASH\"}}")" "'\"exists\":true' in a and 'complete' in a.lower()"
is "the same bytes" "$(curl -sS --unix-socket "$FARDOOR" "http://localhost/drops/$HASH")" "a == '$WORDS'"
is "what it only read it tells nobody" "$(f local_drop_get "{\"hash\":\"$HASH\"}")" "a['pins'] == []"
is "it writes nothing" "$(f drop_write "{\"req\":{\"pool\":\"other_$P\",\"hash\":\"$HASH\"}}")" "'-32041' in a and 'only a writer or an admin' in a"
is "nor deletes" "$(f drop_delete "{\"req\":{\"pool\":\"other_$P\",\"hash\":\"$HASH\"}}")" "'-32041' in a"
is "it is asked to be a node" "$(d member_set "{\"data\":{\"pool\":\"$P\",\"key\":\"$FAR\",\"roles\":{\"pool_node\":true,\"writer\":true},\"label\":\"the other\"}}")" "a and 'error' not in str(a)"
until_ "it hears so" "f pool_invitation_list_full" "[i for i in a if i['pool'] == '$P' and i['by'] == '$US']"
is "and does" "$(f pool_invitation_accept "{\"req\":{\"pool\":\"$P\",\"quota_mbytes\":200}}")" "a['member']['roles']['pool_node'] and a['quota_mbytes'] == 200"
until_ "both know both" "d member_view_list '{\"pool\":\"$P\"}'" "len(a) == 2 and all(m['quota_mbytes'] in (100, 200) for m in a) and any(m['member'].get('label') == 'the other' for m in a)"
is "both have the same log" "$(f sync_now "{\"req\":{\"pool\":\"$P\"}}" | field "['vector'].__len__()")" "a == 2"
is "a large drop to both" "$(d drop_write "{\"req\":{\"pool\":\"$P\",\"hash\":\"$LARGE\",\"copies\":2,\"wait\":true}}")" "sorted(a['located']) == sorted(['$US', '$FAR']) and a['copies_short'] == 0"
is "the other holds it for the pool" "$(f local_drop_get "{\"hash\":\"$LARGE\"}")" "a['size'] == 23000001 and a['pins'] == ['node:$P']"
is "every byte of it" "$(curl -sS --unix-socket "$FARDOOR" "http://localhost/drops/$LARGE" | sha256sum | cut -c1-64)" "str(a) == '$SUM' or a == '$SUM'"
is "it is there already" "$(f drop_write "{\"req\":{\"pool\":\"$P\",\"hash\":\"$LARGE\",\"copies\":2}}")" "a['already']"
BACK=$(f drop_add "{\"data\":\"$(printf %s "from there $MARK" | base64 -w0)\"}" | field "['hash']")
is "a drop from there" "$(f drop_write "{\"req\":{\"pool\":\"$P\",\"hash\":\"$BACK\",\"copies\":2,\"wait\":true}}")" "len(a['located']) == 2"
until_ "is here too" "d local_drop_get '{\"hash\":\"$BACK\"}'" "a['pins'] == ['node:$P']"
is "the settings of the pool" "$(d pool_set "{\"data\":{\"name\":\"$P\",\"founder\":\"$US\",\"disk\":\"hdd\",\"max_drop_mbytes\":60,\"default_copies\":1}}")" "a and 'error' not in str(a)"
until_ "are the same there" "f pool_list_full" "[p for p in a if p['name'] == '$P' and p['max_drop_mbytes'] == 60 and p['default_copies'] == 1]"
is "a log" "$(d log_read "{\"req\":{\"pool\":\"$P\",\"origin\":\"$US\",\"from_seq\":1}}")" "a['ops'][0]['kind'] == 'pool_created' and a['first_seq'] == 1 and a['last_seq'] == len(a['ops'])"
is "another room" "$(f node_quota_set "{\"req\":{\"pool\":\"$P\",\"mbytes\":300}}")" "a['quota_mbytes'] == 300 and a['stored_mbytes'] >= 22"
is "a drop is deleted" "$(d drop_delete "{\"req\":{\"pool\":\"$P\",\"hash\":\"$BACK\"}}")$(d drop_exists "{\"req\":{\"pool\":\"$P\",\"hash\":\"$BACK\"}}")" "'\"exists\":false' in a"
until_ "there too" "f drop_exists '{\"req\":{\"pool\":\"$P\",\"hash\":\"$BACK\"}}'" "a['exists'] is False"
# What takes long, made short by the file for tests: a new start with it, and what was there is there again.
QUICK='{"pull_every_secs":2,"keepalive_secs":2,"repair_every_secs":2,"delete_every_secs":1,"delete_delay_secs":1}'
# Beside the store of each: that is another folder at each start.
TIMERS=$(for c in call far; do echo "$(dirname "$($c router router_info | field "['db_path']")")/droppool/test_timers.json"; done)
quick() { for t in $TIMERS; do mkdir -p "$(dirname "$t")"; printf '%s' "$QUICK" > "$t"; done; }
slow() { rm -f $TIMERS; }
trap 'rm -f "$BIG"; slow' EXIT
quick
is "the other has not deleted it yet" "$(f drop_local "{\"hash\":\"$BACK\"}")" "'complete' in a.lower()"
for s in "$OTHER" "$SERVICE"; do hero_proc -q service restart "$s" > /dev/null; done
until_ "after a new start both are there" "f member_view_list '{\"pool\":\"$P\"}'" "len(a) == 2 and [m for m in a if m['quota_mbytes'] == 300]"
until_ "a deleted drop is gone after its time" "f drop_local '{\"hash\":\"$BACK\"}'" "'absent' in str(a).lower()"
until_ "here too" "d drop_local '{\"hash\":\"$BACK\"}'" "'absent' in str(a).lower()"
until_ "the copy that was missing is made" "d drop_locate '{\"req\":{\"pool\":\"$P\",\"hash\":\"$HASH\"}}'" "len(a['holders']) == 2"
is "both nodes know the same" "$(d sync_status "{\"pool\":\"$P\"}")" "a['held'] == 0 and a['peers'][0]['last_ok'] and not a['peers'][0].get('last_err')"
slow
is "no pool without an admin" "$(d member_set "{\"data\":{\"pool\":\"$P\",\"key\":\"$US\",\"roles\":{\"pool_node\":true}}}")" "'at least one admin' in a"
is "it is no member any more" "$(d member_delete "{\"sid\":\"$P/$FAR\"}")" "a is True"
until_ "and knows it" "f known_pool_list_full" "[k for k in a if k['name'] == '$P']"
until_ "its drops are not held any more" "f local_drop_get '{\"hash\":\"$LARGE\"}'" "a['pins'] == []"
is "the pool ends" "$(d pool_destroy "{\"pool\":\"$P\"}")$(d pool_list_full)$(d member_list_full)" "'$P' not in a"
is "its drops with it" "$(d drop_local "{\"hash\":\"$LARGE\"}")" "'absent' in a.lower()"
is "who asks hears that" "$(f pool_info "{\"name\":\"$P\"}")" "'-32049' in a and 'was destroyed by' in a"
is "and forgets it" "$(f known_pool_list_full)" "not [k for k in a if k['name'] == '$P']"
f known_pool_list_full | python3 -c "
import json, sys
for k in json.load(sys.stdin):
    if k['name'] == 'other_$P': print(k['sid'])" | while read -r s; do f known_pool_delete "{\"sid\":\"$s\"}" > /dev/null; done

# The same words as hero_router in Rust. It is asked what it does not have; a pool that it reads from is read here too.
RUST=$("$BIN" call hero_router mycelium node_status | field "['node_pubkey']")
is "hero_router in Rust understands us" "$(d pool_introduce "{\"req\":{\"name\":\"$P\",\"contact\":\"$RUST\"}}")" "'-32048' in a and 'not a pool node' in a"
KNOWN=$("$BIN" call hero_router droppool known_pool_list_full | python3 -c "
import json, sys
a = [k for k in json.load(sys.stdin) if k['contacts']]
print(a[0].get('remote') or a[0]['name'], ' '.join(a[0]['contacts'][:6]) if a else '')" 2>/dev/null || true)
if [ -n "$KNOWN" ]; then
  read -r POOL NODES <<< "$KNOWN"
  for n in $NODES; do SAID=$(d pool_introduce "{\"req\":{\"name\":\"$POOL\",\"contact\":\"$n\",\"local_name\":\"rust_$P\"}}"); case "$SAID" in *'"sid"'*) break;; esac; done
  is "a pool of others" "$SAID" "a['name'] == 'rust_$P' and a['remote'] == '$POOL' and len(a['contacts']) > 0"
  is "what is said of it" "$(d pool_info "{\"name\":\"rust_$P\"}")" "a['name'] == '$POOL' and len(a['pool_nodes']) > 0 and a['max_drop_mbytes'] >= 1"
  # The smallest one that this account has, so that we know what it must be.
  for h in $(cd "$HOME/hero/var/drops" && ls -Sr | grep -E '^[0-9a-f]{48}$' | head -20); do case "$(d drop_exists "{\"req\":{\"pool\":\"rust_$P\",\"hash\":\"$h\"}}")" in *'"exists":true'*) SMALL=$h; break;; esac; done
  if [ -n "${SMALL:-}" ]; then
    is "a drop out of it" "$(get "/drops/$SMALL?pool=rust_$P" | sha256sum)" "a.split()[0] == '$(sha256sum < "$HOME/hero/var/drops/$SMALL" | cut -c1-64)'"
  fi
  d known_pool_list_full | python3 -c "
import json, sys
for k in json.load(sys.stdin):
    if k['name'] == 'rust_$P': print(k['sid'])" | while read -r s; do d known_pool_delete "{\"sid\":\"$s\"}" > /dev/null; done
fi
echo "all $good steps good"
