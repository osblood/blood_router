#!/usr/bin/env bash
# hlab runs this after gen/ was written: the client of apps on a ledger
set -e
cd "$(dirname "$0")/.."
OSCHEMA_REPO=${OSCHEMA_REPO:-../blood_oschema}
make --no-print-directory -C $OSCHEMA_REPO generator >/dev/null
$OSCHEMA_REPO/target/bin/oschema gen lib/ledger_door/oschemas on_ledger lib/ledger_door ledger_door >/dev/null
rm -f lib/ledger_door/app_live.blood lib/ledger_door/node_live.blood
