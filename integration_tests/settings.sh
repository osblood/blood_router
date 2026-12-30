#!/usr/bin/env bash
# The node gets its settings again and again while the router answers many others: nobody may lose an answer by that, and
# its links are there again each time. settings.sh BIN SERVICE
set -euo pipefail
. "$(dirname "$0")/mac.sh"
BIN=$1 S=$2 HERE=$(cd "$(dirname "$0")" && pwd)
"$HERE/nodes.sh" start "$BIN"; trap '"$HERE/nodes.sh" stop' EXIT
cc -O2 -pthread "$HERE/e2e/performance/load.c" -o "$HERE/../target/load"
C=$("$BIN" call "$S" mycelium config_get)
"$HERE/../target/load" "$HOME/hero/var/sockets/local/$S/rpc.sock" /local/hero_proc/api/system/rpc '{"jsonrpc":"2.0","id":1,"method":"ping","params":{}}' 16 14 > "$HERE/../target/settings_load.json" &
L=$!
python3 "$HERE/settings.py" "$HOME/hero/var/sockets/local/$S/rpc.sock" 13 &
K=$!
n=0
while kill -0 $L 2> /dev/null; do
  timeout 10 "$BIN" call "$S" mycelium config_set "{\"config\":$C}" > /dev/null; n=$((n + 1))
  # The other one comes back by itself: at once, or after five seconds.
  up=0; for _ in $(seq 30); do [ "$("$BIN" call "$S" mycelium node_status | python3 -c 'import json,sys; print(json.load(sys.stdin)["peer_count"])')" -ge 1 ] && { up=1; break; }; sleep 0.1; done
  [ $up = 1 ] || { echo "WRONG no link after change $n"; exit 1; }
done
wait $L; wait $K
python3 -c "
import json, sys
d = json.load(open('$HERE/../target/settings_load.json')); print('$n changes of the settings;', d['good'], 'answers,', d['wrong'], 'wrong,', d['broken'], 'without one')
sys.exit(d['wrong'] + d['broken'] > 0 or $n < 5)"
