#!/usr/bin/env bash
# The takeover of this account's router, on a copy and under a test name, while the live one runs: does this router say the
# same from what it took over? rehearse.sh. It has no node in the network there, no logins, drops or signing keys.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd) BIN=${BIN:-$HERE/target/hrouter} S=test_takeover N=$(date +%Y%m%d_%H%M%S)
D=$HOME/hero/var/test_takeover/$N
unset HERO_FLOW
export PATH=$HOME/hero/bin:$PATH
mkdir -p -m 700 "$D"
"$HERE/scripts/answers.py" "$BIN" save "$D/$N.answers"
"$HERE/scripts/snapshot.py" "$HOME/hero/var/osis/hero_router.sqlite" "$D/$N.old.sqlite"
# The databases of the drop pools, without the drops: the folder of a test router is beside its store.
mkdir -p -m 700 "$D/drops"
for p in "$HOME"/hero/var/drops/*.sqlite; do [ ! -e "$p" ] || "$HERE/scripts/snapshot.py" "$p" "$D/drops/$(basename "$p")"; done
"$BIN" take_over "$D/$N.old.sqlite" "$D/$N.sqlite"
hero_proc -q service add $S --description "a rehearsal of blood_router taking over: scripts/rehearse.sh"
hero_proc -q service add-job $S server --exec "exec $BIN --server $S $D/$N.sqlite" --restart never
trap 'hero_proc -q service stop $S' EXIT
hero_proc -q service start $S
for _ in $(seq 100); do "$BIN" call $S router router_info > /dev/null 2>&1 && ok=1 && break; sleep 0.1; done
[ "${ok:-0}" = 1 ] || { hero_proc service logs $S -n 10; echo "it does not start with what is stored here"; exit 1; }
"$HERE/scripts/answers.py" "$BIN" compare "$D/$N.answers" $S || true
"$BIN" call $S droppool pool_list "{}" | head -c 300; echo
