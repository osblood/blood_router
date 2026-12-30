#!/usr/bin/env bash
# Inside a box: apps that keep their rows in blood_foundry, in the vault that this router says.
# Both apps run under their own names: started with another name they keep nothing in Foundry.
set -euo pipefail
SOCKETS=$HOME/hero/var/sockets/local
# ask SERVICE DOMAIN METHOD PARAMS [VID]: the whole answer, through the door of the router
ask() { curl -sS -m 20 --unix-socket "$SOCKETS/hero_router/rpc.sock" "http://x/local/$1/api/$2/rpc" -H 'Content-Type: application/json' -H "X-VID: ${5:-0}" -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"$3\",\"params\":$4}"; }
vault() { ask hero_router vault "$1" "$2"; }
# is WHAT ANSWER JQ-TEST
is() { if jq -e "$3" >/dev/null 2>&1 <<<"$2"; then echo "ok    $1"; else echo "WRONG $1: ${2:0:700}" >&2; exit 1; fi; }
# until_ SECONDS WHAT JQ-TEST COMMAND...: asks again and again; says how long it took
until_() { local s=$1 w=$2 t=$3 a from; shift 3; from=$(date +%s%N); while :; do a=$("$@" 2>&1 || true); if jq -e "$t" >/dev/null 2>&1 <<<"$a"; then echo "ok    $w, after $((($(date +%s%N) - from) / 1000000)) ms"; return 0; fi; [ $((($(date +%s%N) - from) / 1000000000)) -lt "$s" ] || { echo "WRONG $w, in $s s: ${a:0:700}" >&2; exit 1; }; sleep 0.1; done; }
vid_of() { vault vault_get "{\"key\":\"$1\"}" | jq -er .result.vid; }
files() { ask blood_foundry repo repo_find_files "{\"req\":{\"repo_name\":\"$1\",\"pattern\":\"$2\"}}"; }
repos() { ask blood_foundry server server_list_repositories '{}' | jq -c '[.result[].name] | sort'; }
company() { ask blood_business crm company_set "{\"data\":{\"name\":\"$1\",\"types\":[\"partner\"]}}" "$2"; }
companies() { ask blood_business crm company_list_full '{}' "$1"; }
project() { ask blood_planner project project_set "{\"data\":{\"name\":\"$1\",\"purpose\":{},\"focus\":{},\"thresholds\":{},\"counters\":{}}}" "$2"; }
projects() { ask blood_planner project project_list_full '{}' "$1"; }
service() { hero_proc -q service add "$1"; hero_proc -q service add-job "$1" "$1" --exec "exec /opt/hero/bin/$2" --restart always; hero_proc -q service start "$1"; }
case $1 in
start)
  for _ in $(seq 100); do hero_proc system ping >/dev/null 2>&1 && break; sleep 0.1; done
  mkdir -p "$HOME/hero/var/data"
  service router "hrouter --server hero_router $HOME/hero/var/data/router.sqlite"
  service foundry "hfoundry --server"
  until_ 30 "Foundry answers" '.result | type == "array"' ask blood_foundry server server_list_repositories '{}'
  service business "hbiz --server"
  service planner "hplanner --server"
  until_ 40 "Business answers in vault 0" '.result == []' companies 0
  until_ 40 "Planner answers in vault 0" '.result == []' projects 0 ;;
empty)
  is "a row in vault 0" "$(company Zero 0)" '.result | length > 0'
  is "a vault without a repository" "$(vault vault_create '{"req":{"name":"test_lumen"}}')" '.result.vid > 0 and .result.repos[0].foundry.name == "test_lumen_data"'
  V=$(vid_of test_lumen)
  until_ 15 "Business writes in it" '.result | length > 0' company Lumen "$V"
  is "and reads its own only" "$(companies "$V")" '[.result[].name] == ["Lumen"]'
  is "vault 0 has its own only" "$(companies 0)" '[.result[].name] == ["Zero"]'
  until_ 10 "the row is a file in its repository" '.result.files | map(select(.path | endswith(".otoml"))) | length == 1' files test_lumen_data '_osis/business/test_lumen/crm/company/*'
  until_ 15 "Planner writes in it" '.result | length > 0' project Plan "$V"
  is "and reads it" "$(projects "$V")" '[.result[].name] == ["Plan"]'
  is "vault 0 has no project" "$(projects 0)" '.result == []'
  until_ 10 "its row is there too" '.result.files | length >= 1' files test_lumen_data '_osis/planner/test_lumen/**'
  until_ 10 "that of vault 0 is in default" '.result.files | map(select(.path | endswith(".otoml"))) | length == 1' files default '_osis/business/system/crm/company/*'
  is "the router knows both places" "$(vault vault_contents "{\"vid\":$V}")" '[.result.osis[].path] | sort == ["_osis/business/test_lumen", "_osis/planner/test_lumen"]' ;;
archive)
  V=$(vid_of test_lumen)
  is "it is archived" "$(vault vault_archive "{\"vid\":$V}")" '.result.state == "archived"'
  is "a write directly after is refused" "$(company Late "$V")" '.error.code == -32006'
  is "in Planner too" "$(project Late "$V")" '.error.code == -32006'
  is "a read is not" "$(companies "$V")" '[.result[].name] | index("Lumen") != null'
  is "it is in use again" "$(vault vault_unarchive "{\"vid\":$V}")" '.result.state == "active"'
  is "and written in at once" "$(company Again "$V")" '.result | length > 0'
  is "another place" "$(vault vault_instance_create "{\"req\":{\"vid\":$V,\"category\":\"business\",\"instance\":\"second\"}}")" '.result.path == "_osis/business/second"'
  is "a write directly after goes" "$(company Moved "$V")" '.result | length > 0'
  until_ 10 "it is in the new place" '.result.files | map(select(.path | endswith(".otoml"))) | length == 1' files test_lumen_data '_osis/business/second/crm/company/*'
  is "and not in the old one" "$(files test_lumen_data '_osis/business/test_lumen/crm/company/*')" '.result.files | map(select(.path | endswith(".otoml"))) | length == 2'
  until_ 10 "a read shows the new place only" '[.result[].name] == ["Moved"]' companies "$V" ;;
again)
  is "the vault with a place" "$(vault vault_create '{"req":{"name":"test_stays"}}')" '.result.vid > 0'
  V=$(vid_of test_stays)
  until_ 15 "a row in it" '.result | length > 0' company Stays "$V"
  hero_proc -q service restart router
  until_ 30 "the same place" '.result.path == "_osis/business/test_stays"' vault vault_osis "{\"req\":{\"vid\":$V,\"category\":\"business\"}}"
  until_ 15 "and the row" '[.result[].name] == ["Stays"]' companies "$V" ;;
remove)
  V=$(vid_of test_lumen); before=$(companies 0)
  is "it is taken away" "$(vault vault_remove "{\"vid\":$V}")" '.result == true'
  until_ 15 "it is not known any more" '.error.code == -32005' companies "$V"
  until_ 15 "nor to Planner" '.error.code == -32005' projects "$V"
  [ "$(companies 0)" = "$before" ] && echo "ok    vault 0 is as it was" || { echo "WRONG vault 0 changed" >&2; exit 1; }
  is "the repository stays in Foundry" "$(repos)" 'index("test_lumen_data") != null' ;;
foreign)
  K=$(printf 'ab%.0s' $(seq 32)); before=$(repos)
  is "a vault on the repository of another Hero" "$(vault vault_create "{\"req\":{\"name\":\"test_theirs\",\"repos\":[{\"foundry\":{\"introducer\":\"$K\",\"name\":\"test_far_data\"}}]}}")" '.result.vid > 0'
  V=$(vid_of test_theirs)
  is "its number is a new one" "$V" '. > 1'
  is "the router gives no place" "$(vault vault_osis "{\"req\":{\"vid\":$V,\"category\":\"business\"}}")" '.error.code == -32004'
  is "Business says so" "$(company Theirs "$V")" '.error.code == -32004'
  is "Planner too" "$(project Theirs "$V")" '.error.code == -32004'
  sleep 3
  [ "$(repos)" = "$before" ] && echo "ok    no new repository in Foundry" || { echo "WRONG new repositories: $before then $(repos)" >&2; exit 1; } ;;
esac
