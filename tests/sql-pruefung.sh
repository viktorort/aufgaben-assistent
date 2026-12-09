#!/usr/bin/env bash
# Faehrt eine SQL-Pruefdatei gegen die Aufgaben-Datenbank.
# Verbindung ueber die ueblichen psql-Variablen (PGHOST, PGPORT, PGUSER,
# PGPASSWORD, PGDATABASE). Die Zeitzone setzt die Pruefung selbst auf
# Europe/Berlin, falls PGTZ nicht gesetzt ist.
# Vereinbarung: jede Pruefung im SQL liefert nur im Fehlerfall eine Zeile.
# Erfolg: keine Ausgabe, Exit 0. Fehler: eine Zeile je Fehler, Exit 1.

set -uo pipefail

datei="${1:?Aufruf: sql-pruefung.sh <datei.sql>}"
export PGTZ="${PGTZ:-Europe/Berlin}"

if ! command -v psql >/dev/null 2>&1; then
  echo "FEHLER: psql ist nicht installiert"
  exit 1
fi

ausgabe="$(psql -X -At -q -v ON_ERROR_STOP=1 < "$datei" 2>&1)"
status=$?

if [ $status -ne 0 ]; then
  echo "FEHLER: psql brach ab:"
  echo "$ausgabe"
  exit 1
fi

if [ -n "$ausgabe" ]; then
  echo "$ausgabe" | sed '/^$/d; s/^/FEHLER: /'
  exit 1
fi

exit 0
