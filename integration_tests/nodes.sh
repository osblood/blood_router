#!/usr/bin/env bash
# The network between Heroes for network.sh and drops.sh: a second router, and the nodes inside both. The node of the first
# is linked to the one inside hero_router, and that of the second to the first, over loopback and to nobody else.
# With LINK=quic that second link is over QUIC.
set -euo pipefail
BIN=${2:-} NEAR=${3:-test_hero_router_blood}
FAR=${NEAR}_far
if [ "$1" = stop ]; then hero_proc -q service stop $FAR || true; exit 0; fi
port() { "$BIN" call "$1" mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["listen_port"])'; }
join() { # SERVICE PORT [tcp|quic]
  "$BIN" call "$1" mycelium config_set "{\"config\":{\"mode\":\"embedded\",\"peers\":[\"${3:-tcp}://127.0.0.1:$2\"],\"extra_peers\":[],\"tcp_port\":0,\"reply_timeout_secs\":600,\"push_timeout_secs\":60,\"max_body_bytes\":2097152,\"discovery\":false}}" > /dev/null
}
D=$HOME/hero/var/$FAR/$(date +%Y%m%d_%H%M%S)
mkdir -p "$D"
hero_proc -q service add $FAR --description "second router for the test of blood_router"
hero_proc -q service add-job $FAR server --exec "exec env HROUTER_PORT=19998 $BIN --server $FAR $D/integration.sqlite" --restart on-failure --restart-delay 100
hero_proc -q service restart $FAR 2>/dev/null || hero_proc -q service start $FAR
S=$HOME/hero/var/sockets/local/$FAR/rpc_bin.sock
for _ in $(seq 100); do [ -S "$S" ] && break; sleep 0.1; done
[ -S "$S" ] || { echo "no socket $S"; exit 1; }
join $NEAR "$(port hero_router)"
join $FAR "$(port $NEAR)" "${LINK:-tcp}"
for s in $NEAR $FAR; do
  for _ in $(seq 100); do [ "$("$BIN" call $s mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["peer_count"])')" -ge 1 ] && break; sleep 0.1; done
done
at=$("$BIN" call $FAR mycelium peer_list | python3 -c 'import json,sys; print(" ".join(p["endpoint"] for p in json.load(sys.stdin) if p["state"] == "alive"))')
[[ $(printf %s "$at" | tr A-Z a-z) == "${LINK:-tcp} "* ]] || { echo "the second router is linked by: $at"; exit 1; }
