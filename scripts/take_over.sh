#!/usr/bin/env bash
# Puts this router in the place of hero_router on this account, with everything that is stored; or, when it is there
# already, a new version of it. What was there is kept, and comes back by itself when something is not right.
# take_over.sh           scripts/give_back.sh goes back later.
set -euo pipefail
# In a job of hero_proc each command carries the flow of that job, and hero_proc takes such a one only while a router can say
# whose it is. Here it must also listen while there is none.
unset HERO_FLOW
HERE=$(cd "$(dirname "$0")/.." && pwd) NEW=${BIN:-$HERE/target/hrouter}
V=$HOME/hero/var/blood_router KEPT=$HOME/hero/var/hero_router_rust LIVE=$HOME/hero/bin/hrouter STORE=$V/hero_router.sqlite
SOCK=$HOME/hero/var/sockets/local/hero_router/rpc.sock N=$(date +%Y%m%d_%H%M%S)
export PATH=$HOME/hero/bin:$HOME/.local/bin:$PATH
mkdir -p -m 700 "$V" "$KEPT"
# Before January 2027 the program and its entry in hero_proc had the name hero_router. That is brought to hrouter here.
WAS=$HOME/hero/bin/hero_router NOW=$LIVE ENTRY=hrouter
if [ -x "$WAS" ]; then NOW=$WAS ENTRY=hero_router; fi
is_blood() { "$1" --help 2>&1 | grep -q "written in Blood"; }
well() { for _ in $(seq 150); do curl -s -m 1 --unix-socket "$SOCK" http://x/health > /dev/null 2>&1 && "$NEW" call hero_router router router_info > /dev/null 2>&1 && return 0; sleep 0.1; done; return 1; }
running() { hproc service list 2> /dev/null | awk '/●/ && $3 == "running" {print $2}' | grep -vE '^(ui_)?test_' | sed 's/^hero_router$/hrouter/' | sort; }
gone() { for _ in $(seq 150); do pgrep -u "$(id -u)" -f "^($LIVE|$WAS) --server" > /dev/null || return 0; sleep 0.1; done; echo "it does not stop"; return 1; }
keys() { [ ! -e "$HOME/.ssh/authorized_keys" ] || awk 'NF && $1 !~ /^#/' "$HOME/.ssh/authorized_keys" | sort; }
# Of this account, whoever built it: who may write this file has all rights of the router.
put() { rm -f "$2.new"; install -m 755 "$1" "$2.new"; mv -f "$2.new" "$2"; }

# The lab in Rust installs each new build of hero_router in Rust by itself: that would end this. give_back.sh allows it again.
# The one in Blood does no such thing and does not know the word.
updates() { if lab service --help 2>&1 | grep -qi autoupdate; then lab service lhumina_code/hero_router autoupdate "$1"; fi; }
updates off
RAN=$(running)
"$HERE/scripts/answers.py" "$NEW" save "$V/$N.answers"
cp -p "$NOW" "$V/before_$N"          # the program that runs now, whichever it is
FIRST=no; is_blood "$NOW" || FIRST=yes
if [ $FIRST = yes ]; then
  # Beforehand, so that nothing is found out while the router is away: it starts and answers with a copy of all there is now.
  # What is not the same there is of the test name (rehearse.sh); that it does not answer ends this.
  BIN=$NEW "$HERE/scripts/rehearse.sh"
  cp -p "$NOW" "$KEPT/hero_router"
fi
KEYS=$(keys)
[ ! -e "$HOME/.ssh/authorized_keys" ] || cp -p "$HOME/.ssh/authorized_keys" "$V/$N.authorized_keys"
T0=$(date +%s%N)
# macOS has no setsid; nohup is enough there.
APART=$(command -v setsid || true)
back() {
  trap - ERR INT TERM; set +e
  echo "NOT RIGHT: what was there comes back"
  hproc -q service logs hrouter -n 15 || true
  hproc -q service stop hrouter || true; hproc -q service stop hero_router || true; gone || true
  put "$V/before_$N" "$NOW"
  [ "$NOW" = "$LIVE" ] || { hproc -q service remove hrouter || true; rm -f "$LIVE"; }
  [ $FIRST = yes ] && [ -e "$STORE" ] && for e in "" .key -wal -shm; do [ -e "$STORE$e" ] && mv "$STORE$e" "$V/$N.failed.sqlite$e"; done
  [ "$(keys)" = "$KEYS" ] || { cp -p "$V/$N.authorized_keys" "$HOME/.ssh/authorized_keys.new"; mv -f "$HOME/.ssh/authorized_keys.new" "$HOME/.ssh/authorized_keys"; echo "authorized_keys is as it was"; }
  if [ "$NOW" = "$LIVE" ]; then hproc -q service start hrouter; else "$NOW" --start; fi || true
  # Better one that nobody watches than none.
  well || { echo "hero_proc does not start it: started without it, put it back with $NOW --restart"; $APART nohup "$NOW" --server > "$V/$N.back.log" 2>&1 < /dev/null & well; }
  well && echo "it is back" || echo "IT IS NOT BACK: start $NOW --server"
  [ $FIRST = no ] || updates on || true
  exit 1
}
trap back ERR INT TERM
# A router of before January 2027 looks for the program hero_proc. Where that is hproc already it started in screen, and stops itself.
if hproc service list 2> /dev/null | awk '{print $2}' | grep -qx "$ENTRY"; then hproc -q service stop "$ENTRY"; else "$NOW" --stop; fi
gone
if [ $FIRST = yes ]; then
  "$HERE/scripts/snapshot.py" "$HOME/hero/var/osis/hero_router.sqlite" "$KEPT/$N.sqlite"
  cp -a "$HOME/hero/var/hero/var/signing_keys" "$KEPT/signing_keys_$N"
  "$NEW" take_over "$KEPT/$N.sqlite" "$STORE"
fi
put "$NEW" "$LIVE"
"$LIVE" --start
well
running | grep -qx hrouter || { echo "it runs, but hero_proc does not keep it"; false; }
echo "away for $((($(date +%s%N) - T0) / 1000000)) ms"
for i in 1 2 3 4 5; do "$HERE/scripts/answers.py" "$NEW" compare "$V/$N.answers" && break; [ $i -lt 5 ]; sleep 2; done
[ "$(keys)" = "$KEYS" ] || { echo "authorized_keys has other lines than before"; false; }
for s in $RAN; do running | grep -qx "$s" || { echo "$s does not run any more: started again"; hproc -q service start "$s"; }; done
trap - ERR INT TERM
if [ $ENTRY = hero_router ]; then hproc -q service remove hero_router 2> /dev/null || true; rm -f "$WAS"; echo "hero_router is gone: the program and its entry are hrouter"; fi
echo "the router is hrouter now; scripts/give_back.sh goes back"
