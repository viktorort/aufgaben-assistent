#!/usr/bin/env bash
# Prueft die Rangvergabe (Spec 5.2): erst die Logik, dann einen echten Lauf.
set -uo pipefail
HIER="$(cd "$(dirname "$0")" && pwd)"
BASIS="${AUFGABEN_BASIS:-https://n8n.example.com/webhook/v1}"
TOKEN="${AUFGABEN_TOKEN:-$(cat "${AUFGABEN_TOKEN_DATEI:-$HOME/.config/aufgaben-dashboard/token}" 2>/dev/null)}"

fehlerzahl=0
LAUF="$(mktemp)"
melde() { echo "FEHLER: $1"; fehlerzahl=$((fehlerzahl + 1)); }
sql() { psql -X -At -q -c "$1" 2>/dev/null; }

# Teil 1: die Logik
ausgabe="$(bash "$HIER/sql-pruefung.sh" "$HIER/bewerten.sql" 2>&1)"
if [ -n "$ausgabe" ]; then
  while IFS= read -r z; do [ -n "$z" ] && { echo "$z"; fehlerzahl=$((fehlerzahl+1)); }; done <<< "$ausgabe"
fi

# Teil 2: ein echter Lauf ueber den Webhook, mit echtem Modellaufruf
if [ -n "$TOKEN" ]; then
  sql "delete from aufgabe where bereich = '__bewerten_test__'" >/dev/null
  sql "insert into aufgabe (titel, original, bereich, status, aufwand, quelle) values
       ('Fahrradwerkstatt anrufen und Inspektionstermin vereinbaren','x','__bewerten_test__','offen','kurz','dashboard'),
       ('Jahresplanung 2026 zusammenstellen','x','__bewerten_test__','offen','gross','dashboard'),
       ('Regal im Keller anbringen','x','__bewerten_test__','offen','mittel','dashboard')" >/dev/null

  code=$(curl -s -o "$LAUF" -w "%{http_code}" -X POST \
          -H "X-Dashboard-Token: $TOKEN" "$BASIS/bewerten")
  if [ "$code" != "200" ]; then
    melde "echter Lauf: HTTP $code, Rumpf $(cat "$LAUF")"
  else
    ohne_rang=$(sql "select count(*) from aufgabe where bereich = '__bewerten_test__' and rang is null")
    [ "$ohne_rang" = "0" ] || melde "echter Lauf: $ohne_rang Aufgaben ohne Rang"
    ohne_grund=$(sql "select count(*) from aufgabe where bereich = '__bewerten_test__' and (rang_grund is null or rang_grund = '')")
    [ "$ohne_grund" = "0" ] || melde "echter Lauf: $ohne_grund Aufgaben ohne Begruendung"
    doppelt=$(sql "select count(*) - count(distinct rang) from aufgabe where bereich = '__bewerten_test__'")
    [ "$doppelt" = "0" ] || melde "echter Lauf: Raenge sind nicht eindeutig"
    alt=$(sql "select count(*) from aufgabe where bereich = '__bewerten_test__' and rang_am < now() - interval '5 minutes'")
    [ "$alt" = "0" ] || melde "echter Lauf: rang_am wurde nicht nachgezogen"
  fi
  sql "delete from aufgabe where bereich = '__bewerten_test__'" >/dev/null
else
  melde "kein Token - der echte Lauf wurde uebersprungen"
fi

if [ "$fehlerzahl" -eq 0 ]; then
  echo "bewerten.sh: alle Pruefungen bestanden"
  exit 0
fi
echo "$fehlerzahl Pruefungen fehlgeschlagen"
exit 1
