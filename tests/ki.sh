#!/usr/bin/env bash
# Prueft die KI-Einordnung beim Erfassen (Spec 5.1) ueber die echte Route.
# Jeder Fall kostet einen Modellaufruf, also wenige Cent insgesamt.
#
# NICHT hier geprueft, weil es von aussen nicht ausloesbar ist:
#   f15  KI nicht erreichbar -> Zeile mit eingeordnet = false.
#        Handprobe: im Workflow "KI einordnen" den Modellnamen verfaelschen,
#        einen Zuruf schicken, zuruecksetzen. Am 20.10.2026 so beobachtet.
#   f16  Transkription scheitert -> Zeile mit Verweis zum Nachhoeren.
#        Braucht eine echte Sprachnachricht; Bot-eigene Nachrichten loesen
#        den Trigger nicht aus.
#   f17  Datenbank nicht erreichbar -> 503 und Telegram-Rueckmeldung.
#        Handprobe mit "docker stop aufgaben-db"; am 20.10.2026 bestanden.

set -uo pipefail

BASIS="${AUFGABEN_BASIS:-https://n8n.example.com/webhook/v1}"
TOKEN_DATEI="${AUFGABEN_TOKEN_DATEI:-$HOME/.config/aufgaben-dashboard/token}"
TOKEN="${AUFGABEN_TOKEN:-$(cat "$TOKEN_DATEI" 2>/dev/null)}"
HIER="$(cd "$(dirname "$0")" && pwd)"

[ -n "$TOKEN" ] || { echo "FEHLER: kein Token in $TOKEN_DATEI"; exit 1; }

ARBEIT="$(mktemp -d)"
fehlerzahl=0
pruefungen=0

sql() { psql -X -At -q -c "$1" 2>/dev/null; }
aufraeumen() { sql "delete from aufgabe where bereich = '__test__' or quelle_kennung like '__test%' or original like '__KI_TEST__%'" >/dev/null; }
trap 'aufraeumen; rm -rf "$ARBEIT"' EXIT

melde() { echo "FEHLER: $1"; fehlerzahl=$((fehlerzahl + 1)); }

erfasse() {  # erfasse <originaltext> <kennung>
  # Die Kennung ist Pflicht und wird vom Aufrufer vergeben. Ohne sie bleiben
  # die Zeilen nach dem Lauf stehen (der Bereich kommt von der KI und taugt
  # nicht zum Aufraeumen). Sie darf nicht in der Funktion gezaehlt werden:
  # der Aufruf steht in $( ), und was eine Subshell zaehlt, bleibt dort.
  local text="$1" kennung="${2:?Kennung fehlt}"
  jq -n --arg o "$text" --arg k "$kennung" \
    '{original: $o, quelle: "telegram", quelle_kennung: $k}' \
  | curl -s -o "$ARBEIT/rumpf" -w "%{http_code}" \
      -H "X-Dashboard-Token: $TOKEN" \
      -H 'Content-Type: application/json; charset=utf-8' \
      -d @- "$BASIS/aufgabe"
}

aufraeumen

# --- f01 bis f12: Einordnung echter Zurufe ---------------------------------
anzahl=$(jq 'length' "$HIER/ki-faelle.json")
for i in $(seq 0 $((anzahl - 1))); do
  nr=$(jq -r ".[$i].nr"        "$HIER/ki-faelle.json")
  original=$(jq -r ".[$i].original"  "$HIER/ki-faelle.json")
  was=$(jq -r ".[$i].was"      "$HIER/ki-faelle.json")
  bedingung=$(jq -r ".[$i].bedingung" "$HIER/ki-faelle.json")

  pruefungen=$((pruefungen + 1))
  code=$(erfasse "$original" "__test_ki_${nr}__")
  if [ "$code" != "200" ]; then
    melde "$nr HTTP $code statt 200 ($was)"
    continue
  fi
  if ! jq -e "$bedingung" < "$ARBEIT/rumpf" >/dev/null 2>&1; then
    melde "$nr $was - erhalten: $(jq -c '{titel: .aufgabe.titel, bereich: .aufgabe.bereich, faellig_am: .aufgabe.faellig_am, aufwand: .aufgabe.aufwand, status: .aufgabe.status, wartet_auf: .aufgabe.wartet_auf}' < "$ARBEIT/rumpf")"
  fi
  # Rohtext muss unveraendert erhalten bleiben.
  pruefungen=$((pruefungen + 1))
  if [ "$(jq -r '.aufgabe.original' < "$ARBEIT/rumpf")" != "$original" ]; then
    melde "$nr der Rohtext wurde veraendert"
  fi
done

# --- f13: leerer Zuruf -----------------------------------------------------
pruefungen=$((pruefungen + 1))
code=$(erfasse "   " "__test_ki_f13__")
[ "$code" = "400" ] || melde "f13 leerer Zuruf: HTTP $code, erwartet 400"

# --- f14: sehr langer Zuruf ------------------------------------------------
pruefungen=$((pruefungen + 1))
lang="$(head -c 5000 < /dev/zero | tr '\0' 'a')"
code=$(erfasse "Sehr langer Zuruf: $lang" "__test_ki_f14__")
if [ "$code" != "200" ]; then
  melde "f14 langer Zuruf: HTTP $code, erwartet 200"
else
  pruefungen=$((pruefungen + 1))
  laenge=$(jq -r '.aufgabe.titel | length' < "$ARBEIT/rumpf")
  [ "$laenge" -le 80 ] || melde "f14 Titel ist $laenge Zeichen lang, erwartet hoechstens 80"
  pruefungen=$((pruefungen + 1))
  roh=$(jq -r '.aufgabe.original | length' < "$ARBEIT/rumpf")
  [ "$roh" -gt 4000 ] || melde "f14 der Rohtext wurde gekuerzt ($roh Zeichen)"
fi

# --- Ergebnis --------------------------------------------------------------
if [ "$fehlerzahl" -eq 0 ]; then
  echo "ki.sh: alle $pruefungen Pruefungen bestanden"
  exit 0
fi
echo "$fehlerzahl von $pruefungen Pruefungen fehlgeschlagen"
exit 1
