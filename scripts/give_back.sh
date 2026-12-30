#!/usr/bin/env bash
# The hero_router in Rust comes back on this account, with its store as it was when it was taken over: what changed since
# stays in the store of this router. give_back.sh
set -euo pipefail
# See take_over.sh.
unset HERO_FLOW
KEPT=$HOME/hero/var/hero_router_rust LIVE=$HOME/hero/bin/hero_router
export PATH=$HOME/hero/bin:$HOME/.local/bin:$PATH
[ -x "$KEPT/hero_router" ] || { echo "no $KEPT/hero_router: nothing was taken over here"; exit 1; }
hero_proc -q service stop hero_router
for _ in $(seq 150); do pgrep -u "$(id -u)" -f "^$LIVE --server" > /dev/null || break; sleep 0.1; done
cp -p "$KEPT/hero_router" "$LIVE.new"; mv -f "$LIVE.new" "$LIVE"
hero_proc -q service start hero_router
for _ in $(seq 150); do curl -s -m 1 --unix-socket "$HOME/hero/var/sockets/local/hero_router/rpc.sock" http://x/health > /dev/null && break; sleep 0.1; done
hero_proc service list | grep " hero_router "
# The files of the store of this router stay where they are: a next takeover wants them moved away first.
D=$HOME/hero/var/blood_router N=$(date +%Y%m%d_%H%M%S)
for e in "" .key -wal -shm; do [ ! -e "$D/hero_router.sqlite$e" ] || mv "$D/hero_router.sqlite$e" "$D/$N.given_back.sqlite$e"; done
if lab service --help 2>&1 | grep -qi autoupdate; then lab service lhumina_code/hero_router autoupdate on; fi
