#!/usr/bin/env bash
# One method without params that only reads, for each service that runs: SERVICE DOMAIN METHOD. reads.sh SOCKET_NAME
ask() { curl -sS -m 5 --unix-socket "$HOME/hero/var/sockets/local/$1/rpc.sock" "http://x/$2" "${@:3}"; }
OURS=$1
for s in $("$(dirname "$0")/../target/hrouter" services | awk -F: '/same ids/ && !/^test_|^hero_router:/ {print $1}'); do
  for d in $(ask "$OURS" "local/$OURS/api/services/rpc" -d "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"service_get\",\"params\":{\"service_id\":\"$s\"}}" | jq -r '.result.domains[]?'); do
    m=$(ask "$OURS" "local/$s/api/$d/openrpc.json" | jq -r '[.methods[]? | select((.params|length)==0) | .name | select(test("(^|_)(status|list|info|version|ping|stats)$"))][0] // empty')
    if [ -n "$m" ]; then echo "$s $d $m"; break; fi
  done
done
