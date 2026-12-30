#!/usr/bin/env bash
# Inside a box. Every line it prints is JSON.
#   measure.sh start "COMMAND"                      starts the router under hero_proc, and how long until it forwards
#   measure.sh run ROUTER CASE CONNECTIONS SECONDS  one run of load
#   measure.sh hold ROUTER                          after the load
# The router has processors 2,3,10,11 (two whole cores), the load 6,7,14,15, hero_proc behind the router 4,12.
set -euo pipefail
S=$HOME/hero/var/sockets/local/hero_router/rpc.sock
PING='{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}'
call() { curl -sS -m 20 --unix-socket "$S" "http://x/local/$1/rpc" -H 'Content-Type: application/json' --data-binary @- ; }
pid_of() { pgrep -o -f "^$1" ; }
router() { pgrep -o -x 'hero_router|hrouter'; }
ticks() { sed 's/.*) //' "/proc/$1/stat" | awk '{print $12 + $13}'; }
mem() { awk -v k="$2" '$1 == k ":" {print int($2 / 1024)}' "/proc/$1/status"; }
now() { date +%s%N; }
until_ok() { local end=$(($(date +%s) + $1)); until [ "$(call hero_proc/api/system <<<"$PING" 2>/dev/null)" = '{"id":1,"jsonrpc":"2.0","result":true}' ]; do [ "$(date +%s)" -lt $end ] || { echo "the router does not forward" >&2; return 1; }; sleep 0.02; done; }
case $1 in
start)
  for _ in $(seq 100); do hero_proc system ping >/dev/null 2>&1 && break; sleep 0.1; done
  hero_proc -q service add router
  hero_proc -q service add-job router router --exec "exec taskset -c 2,3,10,11 /opt/hero/bin/$2" --restart always
  T=$(now); hero_proc -q service start router; until_ok 60; ms=$((($(now) - T) / 1000000))
  sleep 5; P=$(router); a=$(ticks "$P"); sleep 5
  echo "{\"start_ms\":$ms,\"idle_cpu_percent\":$(($(ticks "$P") - a)),\"idle_rss_mb\":$(mem "$P" VmRSS),\"idle_anon_mb\":$(mem "$P" RssAnon),\"threads\":$(awk '/^Threads/ {print $2}' "/proc/$P/status")}" | jq -c '.idle_cpu_percent /= 5' ;;
run)
  who=$2 what=$3 conns=$4 secs=$5
  path=/local/hero_proc/api/system/rpc body=$PING
  case $what in
  small) ;;
  own) path=/local/hero_router/api/router/rpc body='{"jsonrpc":"2.0","id":1,"method":"whoami","params":{}}' ;;
  unknown) body='{"jsonrpc":"2.0","id":1,"method":"nope","params":{}}' ;;
  big_*)
    # A job that never runs, with a script of 64 kB: its row is a big answer. As the id of a job that text is refused by hero_proc,
    # after the router has packed and forwarded all of it: big params.
    [ -f "$HOME/big" ] || head -c 48000 /dev/urandom | base64 -w0 > "$HOME/big"
    [ -f "$HOME/sid" ] || jq -nc --rawfile s "$HOME/big" '{jsonrpc:"2.0",id:1,method:"job_create",params:{req:{spec:{name:"test_big",interpreter:"bash",script:("true #" + $s)}}}}' | call hero_proc/api/jobs | jq -er .result > "$HOME/sid"
    path=/local/hero_proc/api/jobs/rpc body="{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"job_get\",\"params\":{\"sid\":\"$(cat "$HOME/sid")\"}}"
    if [ "$what" = big_params ]; then body=$(jq -nc --rawfile s "$HOME/big" '{jsonrpc:"2.0",id:1,method:"job_delete",params:{sid:$s}}'); fi ;;
  esac
  P=$(router) H=$(pid_of 'hero_proc --server')
  a=$(ticks "$P") h=$(ticks "$H")
  out=$(taskset -c 6,7,14,15 load "$S" "$path" "$body" "$conns" "$secs" ${6:-} $([[ "$what" == unknown || "$what" == big_params ]] && echo error)) || { echo "$out" >&2; exit 1; }
  b=$(ticks "$P") i=$(ticks "$H")
  jq -c --arg r "$who" --arg c "$what" --argjson u $((b - a)) --argjson v $((i - h)) --argjson s "$secs" --argjson m "$(mem "$P" VmRSS)" --argjson n "$(mem "$P" RssAnon)" \
    '. + {router:$r, case:$c, cpu_us:(if .good > 0 then $u * 10000 / (.good * ($s + 0.5) / $s) else 0 end), cores:($u / 100 / ($s + 0.5)), behind_cores:($v / 100 / ($s + 0.5)), rss_mb:$m, anon_mb:$n}' <<<"$out" ;;
hold)
  P=$(router); sleep 3
  rss=$(mem "$P" VmRSS) anon=$(mem "$P" RssAnon) files=$(ls "/proc/$P/fd" | wc -l)
  # Its service is stopped for good while 64 callers go on: every one gets an answer, though it is an error.
  H=$(pid_of 'hero_proc --server')
  kill -STOP "$H"; T=$(now); code=$(curl -s -o /dev/null -m 3 -w '%{http_code}' --unix-socket "$S" http://x/health || true); ms=$((($(now) - T) / 1000000)); kill -CONT "$H"
  until_ok 20
  [ "$(router)" = "$P" ] || { echo "the router was started again" >&2; exit 1; }
  echo "{\"router\":\"$2\",\"after_rss_mb\":$rss,\"after_anon_mb\":$anon,\"files\":$files,\"health_while_service_hangs\":\"$code\",\"health_ms\":$ms}" ;;
esac
