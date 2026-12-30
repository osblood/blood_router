#!/usr/bin/env bash
# Two nodes of the network between Heroes for network.sh, and a second router for the second node. The first is linked to the
# node inside hero_router, over loopback. Their sockets are in the locations test_near and test_far.
set -euo pipefail
BIN=${2:-}
DATA=$HOME/hero/var/test_hero_router_blood
FAR=test_hero_router_blood_far
if [ "$1" = stop ]; then for s in $FAR test_router_mycelium_far test_router_mycelium; do hero_proc -q service stop $s || true; done; exit 0; fi
RUST=$("$BIN" call hero_router mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["listen_port"])')
node() { # SERVICE LOCATION FOLDER PORT PEER
  mkdir -p "$DATA/$3"
  printf 'tcp_listen_port = %s\nquic_listen_port = %s\npeer_discovery_port = %s\npeer_discovery_mode = "disabled"\nno_tun = true\nuds_only = true\nrpc_socket_path = "%s"\n' "$4" "$4" "$(($4 - 1))" "$HOME/hero/var/sockets/$2/mycelium/rpc.sock" > "$DATA/$3/config.toml"
  printf 'peers = ["tcp://127.0.0.1:%s"]\n' "$5" > "$DATA/$3/peers.toml"
  mkdir -p "$HOME/hero/var/sockets/$2/mycelium"
  hero_proc -q service add "$1" --description "node of the network for the test of blood_router"
  hero_proc -q service add-job "$1" daemon --exec "exec $HOME/hero/bin/mycelium_server --no-tun --state-dir $DATA/$3" --restart on-failure --restart-delay 1000
  hero_proc -q service restart "$1" 2>/dev/null || hero_proc -q service start "$1"
}
node test_router_mycelium test_near mycelium 19651 "$RUST"
node test_router_mycelium_far test_far mycelium_far 19661 19651
mkdir -p "$HOME/hero/var/$FAR"
hero_proc -q service add $FAR --description "second router for the test of blood_router"
hero_proc -q service add-job $FAR server --exec "exec env HROUTER_PORT=19998 HROUTER_NODE=test_far HROUTER_NODE_KEY=$DATA/mycelium_far/priv_key.bin $BIN --server $FAR $HOME/hero/var/$FAR/integration_$(date +%Y%m%d_%H%M%S).sqlite" --restart on-failure --restart-delay 100
hero_proc -q service restart $FAR 2>/dev/null || hero_proc -q service start $FAR
for s in test_near/mycelium/rpc.sock test_far/mycelium/rpc.sock local/$FAR/rpc_bin.sock; do
  for _ in $(seq 100); do [ -S "$HOME/hero/var/sockets/$s" ] && break; sleep 0.1; done
  [ -S "$HOME/hero/var/sockets/$s" ] || { echo "no socket $s"; exit 1; }
done
sleep 2
