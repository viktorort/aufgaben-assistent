#!/usr/bin/env bash
# Prueft die Gruppenregeln der Aufgaben-Datenbank und die Zeitzone.
# Erfolg: "alle Pruefungen bestanden", Exit 0.
# Verbindung ueber die psql-Variablen (PGHOST, PGUSER, PGPASSWORD, PGDATABASE).

set -uo pipefail

HIER="$(cd "$(dirname "$0")" && pwd)"
export PGTZ="${PGTZ:-Europe/Berlin}"

fehlerzahl=0
melde() { echo "FEHLER: $1"; fehlerzahl=$((fehlerzahl + 1)); }

# C2/C3: Datum und Stunde der Datenbank gegen die Uhr des Rechners, beides in
# Berliner Zeit. Deckt eine falsch eingestellte Zeitzone der Sitzung auf.
host_datum="$(TZ=Europe/Berlin date +%F)"
db_datum="$(psql -X -At -q -c 'select current_date' 2>/dev/null)"
[ "$host_datum" = "$db_datum" ] || melde "C2 Datum der Datenbank ist $db_datum, Rechner sagt $host_datum"

host_stunde="$(TZ=Europe/Berlin date +%H)"
db_stunde="$(psql -X -At -q -c "select to_char(now(), 'HH24')" 2>/dev/null)"
[ "$host_stunde" = "$db_stunde" ] || melde "C3 Stunde der Datenbank ist $db_stunde, Rechner sagt $host_stunde"

# Teil A, B und C1
ausgabe="$(bash "$HIER/sql-pruefung.sh" "$HIER/faelle.sql" 2>&1)"
if [ -n "$ausgabe" ]; then
  while IFS= read -r zeile; do
    [ -n "$zeile" ] && { echo "$zeile"; fehlerzahl=$((fehlerzahl + 1)); }
  done <<< "$ausgabe"
fi

if [ "$fehlerzahl" -eq 0 ]; then
  echo "regeln.sh: alle Pruefungen bestanden"
  exit 0
fi
echo "$fehlerzahl Pruefungen fehlgeschlagen"
exit 1
