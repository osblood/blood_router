#!/usr/bin/env bash
# Puts this router in the place of hero_router on this account, with everything that is stored; or, when it is there
# already, a new version of it. What was there is kept, and comes back by itself when something is not right.
# take_over.sh           scripts/give_back.sh goes back later.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd) NEW=${BIN:-$HERE/target/hrouter}
V=$HOME/hero/var/blood_router KEPT=$HOME/hero/var/hero_router_rust LIVE=$HOME/hero/bin/hero_router STORE=$V/hero_router.sqlite
SOCK=$HOME/hero/var/sockets/local/hero_router/rpc.sock N=$(date +%Y%m%d_%H%M%S)
export PATH=$HOME/hero/bin:$HOME/.local/bin:$PATH
mkdir -p -m 700 "$V" "$KEPT"
is_blood() { "$1" --help 2>&1 | grep -q "written in Blood"; }
well() { for _ in $(seq 150); do curl -s -m 1 --unix-socket "$SOCK" http://x/health > /dev/null 2>&1 && "$NEW" call hero_router router router_info > /dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
running() { hero_proc service list 2> /dev/null | awk '/●/ && $3 == "running" {print $2}' | grep -v '^test_' | sort; }
gone() { for _ in $(seq 150); do pgrep -u "$(id -u)" -f "^$LIVE --server" > /dev/null || return 0; sleep 0.1; done; echo "it does not stop"; return 1; }
keys() { [ ! -e "$HOME/.ssh/authorized_keys" ] || awk 'NF && $1 !~ /^#/' "$HOME/.ssh/authorized_keys" | sort; }
put() { cp -p "$1" "$LIVE.new"; chmod 755 "$LIVE.new"; mv -f "$LIVE.new" "$LIVE"; }

# lab installs each new build of hero_router in Rust by itself: that would end this. give_back.sh allows it again.
lab service lhumina_code/hero_router autoupdate off
RAN=$(running)
"$HERE/scripts/answers.py" "$NEW" save "$V/$N.answers"
cp -p "$LIVE" "$V/before_$N"          # the program that runs now, whichever it is
FIRST=no; is_blood "$LIVE" || FIRST=yes
if [ $FIRST = yes ]; then
  # A dry run beforehand, so that nothing is found out while the router is away.
  "$HERE/scripts/snapshot.py" "$HOME/hero/var/osis/hero_router.sqlite" "$V/$N.dry_from.sqlite"
  "$NEW" take_over "$V/$N.dry_from.sqlite" "$V/$N.dry.sqlite" > /dev/null
  cp -p "$LIVE" "$KEPT/hero_router"
fi
KEYS=$(keys)
[ ! -e "$HOME/.ssh/authorized_keys" ] || cp -p "$HOME/.ssh/authorized_keys" "$V/$N.authorized_keys"
T0=$(date +%s%N)
back() {
  trap - ERR INT TERM
  echo "NOT RIGHT: what was there comes back"
  hero_proc -q service logs hero_router -n 15 || true
  hero_proc -q service stop hero_router || true; gone || true
  put "$V/before_$N"
  [ $FIRST = yes ] && [ -e "$STORE" ] && for e in "" .key -wal -shm; do [ -e "$STORE$e" ] && mv "$STORE$e" "$V/$N.failed.sqlite$e"; done
  [ "$(keys)" = "$KEYS" ] || { cp -p "$V/$N.authorized_keys" "$HOME/.ssh/authorized_keys.new"; mv -f "$HOME/.ssh/authorized_keys.new" "$HOME/.ssh/authorized_keys"; echo "authorized_keys is as it was"; }
  hero_proc -q service start hero_router; well && echo "it is back"
  [ $FIRST = no ] || lab service lhumina_code/hero_router autoupdate on || true
  exit 1
}
trap back ERR INT TERM
hero_proc -q service stop hero_router; gone
if [ $FIRST = yes ]; then
  "$HERE/scripts/snapshot.py" "$HOME/hero/var/osis/hero_router.sqlite" "$KEPT/$N.sqlite"
  cp -a "$HOME/hero/var/hero/var/signing_keys" "$KEPT/signing_keys_$N"
  "$NEW" take_over "$KEPT/$N.sqlite" "$STORE"
fi
put "$NEW"
"$LIVE" --start
well
echo "away for $((($(date +%s%N) - T0) / 1000000)) ms"
for i in 1 2 3 4 5; do "$HERE/scripts/answers.py" "$NEW" compare "$V/$N.answers" && break; [ $i -lt 5 ]; sleep 2; done
[ "$(keys)" = "$KEYS" ] || { echo "authorized_keys has other lines than before"; false; }
for s in $RAN; do running | grep -qx "$s" || { echo "$s does not run any more: started again"; hero_proc -q service start "$s"; }; done
trap - ERR INT TERM
echo "hero_router is blood_router now; scripts/give_back.sh goes back"
