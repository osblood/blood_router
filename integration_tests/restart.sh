#!/usr/bin/env bash
# The router ends itself with a failure, hero_proc starts it again, and what it kept is still there. Then it ends itself without
# one: hero_proc starts that again too, since a server is not supposed to end. Only hero_proc itself stops it for good.
set -euo pipefail
. "$(dirname "$0")/mac.sh"
BIN=$1 SERVICE=$2
call() { timeout 10 "$BIN" call "$SERVICE" "$@" 2>&1 || true; }
pid() { call router router_info | python3 -c 'import json,sys; print(json.load(sys.stdin)["pid"])' 2>/dev/null || echo 0; }
wrong() { echo "WRONG $1"; exit 1; }
before=$(pid); rows=$(call users user_list | wc -c)
[ "$(call router router_restart)" = true ] || wrong "it did not say it would restart"
for _ in $(seq 100); do now=$(pid); [ "$now" != 0 ] && [ "$now" != "$before" ] && break; sleep 0.1; done
[ "$now" != 0 ] && [ "$now" != "$before" ] || wrong "it did not come back"
[ "$(call users user_list | wc -c)" = "$rows" ] || wrong "its users are not the same"
echo "ok    it came back as $now"
[ "$(call router router_shutdown)" = true ] || wrong "it did not say it would stop"
for _ in $(seq 100); do kill -0 "$now" 2>/dev/null || break; sleep 0.1; done
! kill -0 "$now" 2>/dev/null || wrong "it still runs"
echo "ok    it stopped when it was asked to"
for _ in $(seq 100); do [ "$(pid)" != 0 ] && break; sleep 0.1; done
[ "$(pid)" != 0 ] || wrong "hero_proc did not start it again"
echo "ok    and hero_proc has it running again"
