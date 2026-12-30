#!/usr/bin/env bash
# blood_router in the place of hero_router, on this Hero, for as long as the checks take (under a minute). hero_router
# comes back whatever happens. Run it when nobody else needs the router: keys, other Heroes and port 9988 are away meanwhile.
set -uo pipefail
BIN=$(realpath "$(dirname "$0")/../target/hrouter")
SERVICE=test_router_live DATA=$HOME/hero/var/test_hero_router_blood
S=$HOME/hero/var/sockets/local
mkdir -p "$DATA"
bad=0
check() { if [ "$2" = "$3" ]; then echo "ok    $1"; else echo "WRONG $1: $2 (expected $3)"; bad=$((bad + 1)); fi; }
memory() { awk -v n="$1" '/VmRSS|RssAnon/ {printf "%s %s %d MB  ", n, $1, $2 / 1024} END {print ""}' "/proc/$2/status"; }
rpc() { curl -sS -m 10 --unix-socket "$S/hero_router/rpc.sock" "http://x/$1/rpc" "${@:3}" -d "$2"; }
running() { hero_proc service list 2>/dev/null | awk '/●/ && $3 == "running" {print $2}' | grep -v '^test_\|^hero_router$' | sort; }
back() {
  trap - EXIT INT TERM
  hero_proc -q service stop $SERVICE
  hero_proc -q service start hero_router
  for _ in $(seq 150); do [ "$(rpc local/hero_proc/api/system '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}' 2>/dev/null)" = '{"id":1,"jsonrpc":"2.0","result":true}' ] && break; sleep 0.2; done
  check "hero_router is back" "$(rpc local/hero_proc/api/system '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}')" '{"id":1,"jsonrpc":"2.0","result":true}'
  for s in $BEFORE; do running | grep -qx "$s" || { echo "start $s again"; hero_proc -q service start "$s"; }; done
  check "what ran before runs" "$(running)" "$BEFORE"
  echo "away for $(($(date +%s) - T0)) s, $bad wrong"
  exit $((bad > 0))
}
BEFORE=$(running)
# Asked beforehand, at the test router of `make start`, so that the time without hero_router is short.
READS=$("$(dirname "$0")/reads.sh" test_hero_router_blood)
[ -n "$READS" ] || { echo "first: make -C integration_tests start"; exit 1; }
OLD=$(pgrep -u "$(id -u)" -x hero_router)
memory "hero_router" "$OLD"
hero_proc -q service add $SERVICE --description "blood_router in the place of hero_router, for a check"
hero_proc -q service add-job $SERVICE server --exec "exec $BIN --server hero_router $DATA/$(date +%Y%m%d_%H%M%S)_integration.sqlite" --restart never
T0=$(date +%s)
trap back EXIT INT TERM
hero_proc -q service stop hero_router
for _ in $(seq 50); do pgrep -u "$(id -u)" -x hero_router >/dev/null || break; sleep 0.2; done
hero_proc -q service start $SERVICE
for _ in $(seq 100); do [ -S "$S/hero_router/rpc.sock" ] && curl -s -m 1 --unix-socket "$S/hero_router/rpc.sock" http://x/health >/dev/null && break; sleep 0.1; done
NEW=$(pgrep -u "$(id -u)" -f 'hrouter --server hero_router' | tail -1)
check "it is ours that answers" "$(rpc local/hero_router/api/router '{"jsonrpc":"2.0","id":1,"method":"router_info","params":{}}' | jq -r .result.version)" "0.1.0"
check "a call goes through the door" "$(rpc local/hero_proc/api/system '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}')" '{"id":1,"jsonrpc":"2.0","result":true}'
# Each service that runs asks ours who calls: a call of this Hero is let in, one of a visitor is not.
n=0 let_in=0
while read -r name domain method; do
  n=$((n + 1))
  a=$(rpc "local/$name/api/$domain" "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$method\",\"params\":{}}")
  if jq -e 'has("result")' <<<"$a" >/dev/null 2>&1; then let_in=$((let_in + 1)); else echo "      $name $domain.$method: ${a:0:220}"; fi
done <<<"$READS"
check "services that let this Hero in" "$let_in" "$n"
check "a service sees a visitor" "$(rpc local/hero_db/api/kvs '{"jsonrpc":"2.0","id":1,"method":"kv_set","params":{}}' -H 'X-Hero-Person: ' | jq -r 'has("error")')" true
check "keys are refused, not guessed" "$("$BIN" call hero_router secrets secret_list 2>&1 | grep -c 'not written\|not made')" 1
memory "blood_router" "$NEW"
hero_proc service list | awk '/●/ {print $2, $3}' | grep -v running
hero_proc service logs $SERVICE -n 5
