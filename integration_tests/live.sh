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
# What is real and that a swap must leave as it is: names, sizes and times of the drops and the signing keys, and who may log in.
real() { { find "$HOME/hero/var/drops" "$HOME/hero/var/hero/var/signing_keys" -printf '%P %s %T@\n' 2>/dev/null | sort; sha256sum "$HOME/.ssh/authorized_keys"; podman ps -aq 2>/dev/null | sort; } | sha256sum; }
running() { hero_proc service list 2>/dev/null | awk '/●/ && $3 == "running" {print $2}' | grep -v '^test_\|^hero_router$' | sort; }
back() {
  trap - EXIT INT TERM
  hero_proc -q service stop $SERVICE
  REAL_AFTER=$(real)
  hero_proc -q service start hero_router
  for _ in $(seq 150); do [ "$(rpc local/hero_proc/api/system '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}' 2>/dev/null)" = '{"id":1,"jsonrpc":"2.0","result":true}' ] && break; sleep 0.2; done
  check "hero_router is back" "$(rpc local/hero_proc/api/system '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}')" '{"id":1,"jsonrpc":"2.0","result":true}'
  for s in $BEFORE; do running | grep -qx "$s" || { echo "start $s again"; hero_proc -q service start "$s"; }; done
  check "drops, signing keys, logins and containers are as they were" "$REAL_AFTER" "$REAL"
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
REAL= REAL_AFTER=
trap back EXIT INT TERM
hero_proc -q service stop hero_router
for _ in $(seq 50); do pgrep -u "$(id -u)" -x hero_router >/dev/null || break; sleep 0.2; done
REAL=$(real)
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
check "its secrets are its own" "$("$BIN" call hero_router secrets secret_get_by_key '{"key":"test_not_there"}' 2>&1 | grep -c 'error -32002')" 1
check "an app gets its place in a vault" "$("$BIN" call hero_router vault vault_osis '{"req":{"vid":0,"category":"test"}}' | jq -r .path)" "_osis/test/system"
memory "blood_router" "$NEW"
hero_proc service list | awk '/●/ {print $2, $3}' | grep -v running
hero_proc service logs $SERVICE -n 5
