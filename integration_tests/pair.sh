#!/usr/bin/env bash
# Two of these routers under two accounts of one machine, root and this one, that find each other by themselves: both have
# the first peers of ThreeFold and discovery, and nobody tells them of each other. Then how fast messages go between them.
# Needs sudo. The live routers of both accounts go on; these have names of their own. pair.sh BIN [SECONDS for each case]
set -euo pipefail
BIN=$1 SECS=${2:-5} S=test_hero_router_blood_pair
HERE=$(cd "$(dirname "$0")" && pwd)
as() { if [ "$1" = root ]; then shift; sudo -n env HOME=/root USER=root PATH=/root/hero/bin:/usr/bin:/bin "$@"; else shift; "$@"; fi; }
stop() { for w in root me; do as $w hero_proc -q service stop $S || true; done; }
trap stop EXIT
cfg='{"config":{"mode":"embedded","peers":[],"extra_peers":[],"tcp_port":0,"reply_timeout_secs":600,"push_timeout_secs":60,"max_body_bytes":2097152,"discovery":true}}'
for w in root me; do
  H=$HOME; [ $w = root ] && H=/root
  as $w mkdir -p "$H/hero/var/$S"
  as $w hero_proc -q service add $S --description "test of blood_router: messages between two accounts"
  as $w hero_proc -q service add-job $S server --exec "exec env HROUTER_PORT=19970 $BIN --server $S $H/hero/var/$S/pair.sqlite" --restart on-failure --restart-delay 1000
  as $w hero_proc -q service restart $S 2>/dev/null || as $w hero_proc -q service start $S
  for _ in $(seq 100); do as $w test -S "$H/hero/var/sockets/local/$S/rpc_bin.sock" && break; sleep 0.1; done
  as $w "$BIN" call $S mycelium config_set "$cfg" > /dev/null
done
T=$(date +%s%N)
val() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }
ROOT=$(as root "$BIN" call $S mycelium node_status | val 'd["node_pubkey"]'); ME=$("$BIN" call $S mycelium node_status | val 'd["node_pubkey"]')
# The way is asked for with the first message.
for _ in $(seq 60); do
  "$BIN" call $S mycelium net_test "{\"req\":{\"destination\":\"$ROOT\",\"payload_bytes\":1}}" > /dev/null
  WAY=$("$BIN" call $S mycelium route_list | python3 -c "
import json, sys
print(next((f\"{r['next_hop']} link {r['link_cost']}\" for r in json.load(sys.stdin)['routes'] if r['pubkey'] == '$ROOT' and r['selected'] and r['metric'] == 0), ''))")
  [ -n "$WAY" ] && break; sleep 1
done
[ -n "$WAY" ] || { echo "no direct link"; "$BIN" call $S mycelium peer_list; exit 1; }
echo "linked directly after $(( ($(date +%s%N) - T) / 1000000 )) ms: $WAY"
"$BIN" call $S mycelium peer_list | val '"\n".join(f"  {p[\"peer_type\"]:10} {p[\"state\"]:10} {p[\"endpoint\"]}" for p in d)' 2>/dev/null || "$BIN" call $S mycelium peer_list
as root "$BIN" call $S remoting access_grant_set "{\"data\":{\"subject\":\"$ME\",\"access\":[{\"service\":\"hero_proc\",\"domain\":\"system\",\"method\":\"ping\"}]}}" > /dev/null 2>&1 || true # it may have it from the last time
"$BIN" call $S remoting remote_router_set "{\"data\":{\"pubkey\":\"$ROOT\",\"name\":\"test-pair-root\",\"ui_source_local\":false}}" > /dev/null 2>&1 || true
echo "one message at a time, there and back:"
for n in 64 65536 1000000; do
  for _ in $(seq 15); do "$BIN" call $S mycelium net_test "{\"req\":{\"destination\":\"$ROOT\",\"payload_bytes\":$n}}"; done | python3 -c "
import json, sys, statistics as st
a = [json.loads(l) for l in sys.stdin]; assert all(x['reachable'] for x in a), a
ms = sorted(x['payload_bytes'] * 8 / x['throughput_mbps'] / 1000 for x in a)
print(f'  $n bytes: median {st.median(ms):.2f} ms, {ms[0]:.2f} to {ms[-1]:.2f}, {st.median(x[\"throughput_mbps\"] for x in a):.0f} Mbit/s each way')"
done
sleep 1
LOAD=$HERE/../target/load
cc -O2 -pthread "$HERE/e2e/performance/load.c" -o "$LOAD"
echo "calls through both routers, hero_proc of root answers:"
for c in 1 8 64; do echo "  $c: $("$LOAD" "$HOME/hero/var/sockets/local/$S/rpc.sock" /test-pair-root/hero_proc/api/system/rpc '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}' $c "$SECS")"; done
echo "what the router counted:"
"$BIN" call $S mycelium traffic_get | val '{k: v for k, v in d.items() if k not in ("minutes", "peers")}'
