#!/usr/bin/env bash
# hlab runs this after gen/ was written: how to speak to a client of a ledger
set -e
cd "$(dirname "$0")/.."
OSCHEMA_REPO=${OSCHEMA_REPO:-../blood_oschema}
make --no-print-directory -C $OSCHEMA_REPO generator >/dev/null
$OSCHEMA_REPO/target/bin/oschema gen lib/ledger_client/oschemas ledger_client lib/ledger_client ledger_client >/dev/null
rm -f lib/ledger_client/client_live.blood
