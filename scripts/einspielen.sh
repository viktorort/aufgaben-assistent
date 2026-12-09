#!/usr/bin/env bash
# Spielt Schema, Ansichten und Funktionen in die Datenbank.
# Verbindung ueber die psql-Variablen (PGHOST, PGUSER, PGPASSWORD, PGDATABASE).
# Mehrfaches Aufrufen ist unschaedlich.

set -euo pipefail

PROJEKT="$(cd "$(dirname "$0")/.." && pwd)"

for datei in "$PROJEKT"/db/*.sql; do
  echo "spiele ein: $(basename "$datei")"
  psql -X -q -v ON_ERROR_STOP=1 < "$datei"
done

echo "einspielen.sh: fertig"
