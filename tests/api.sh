#!/usr/bin/env bash
# Prueft die drei Routen der Schnittstelle (Spec 6) ueber HTTP.
# Legt echte Zeilen an und raeumt sie am Ende weg.

set -uo pipefail

BASIS="${AUFGABEN_BASIS:-https://n8n.example.com/webhook/v1}"
TOKEN_DATEI="${AUFGABEN_TOKEN_DATEI:-$HOME/.config/aufgaben-dashboard/token}"
TOKEN="${AUFGABEN_TOKEN:-$(cat "$TOKEN_DATEI" 2>/dev/null)}"

if [ -z "$TOKEN" ]; then
  echo "FEHLER: kein Token. Erwartet in $TOKEN_DATEI oder in AUFGABEN_TOKEN."
  exit 1
fi

ARBEIT="$(mktemp -d)"
trap 'rm -rf "$ARBEIT"' EXIT

fehlerzahl=0
pruefungen=0

melde() { echo "FEHLER: $1"; fehlerzahl=$((fehlerzahl + 1)); }
zaehle() { pruefungen=$((pruefungen + 1)); }

# curl-Hilfen: schreiben den Rumpf nach $ARBEIT/rumpf, geben den Status zurueck.
hole() {  # hole <pfad> [token]
  local pfad="$1" tok="${2-$TOKEN}"
  if [ -z "$tok" ]; then
    curl -s -o "$ARBEIT/rumpf" -w "%{http_code}" "$BASIS/$pfad"
  else
    curl -s -o "$ARBEIT/rumpf" -w "%{http_code}" -H "X-Dashboard-Token: $tok" "$BASIS/$pfad"
  fi
}
sende() {  # sende <pfad> <json>
  curl -s -o "$ARBEIT/rumpf" -w "%{http_code}" \
    -H "X-Dashboard-Token: $TOKEN" \
    -H 'Content-Type: application/json; charset=utf-8' \
    -d "$2" "$BASIS/$1"
}
rumpf() { cat "$ARBEIT/rumpf"; }
feld() { jq -r "$1" < "$ARBEIT/rumpf" 2>/dev/null; }

sql() { psql -X -At -q -c "$1" 2>/dev/null; }

aufraeumen() {
  sql "delete from aufgabe where bereich = '__test__' or quelle_kennung like '__test%'" >/dev/null
}
trap 'aufraeumen; rm -rf "$ARBEIT"' EXIT

aufraeumen

# --- t01/t02: Zugang -------------------------------------------------------
# n8n weist einen fehlenden oder falschen Header-Token mit 403 ab, nicht mit
# 401. Fuer den Benutzer ist beides "Zugang verweigert"; ein eigener
# Anmeldeweg nur fuer den Zahlencode waere Aufwand ohne Gewinn.
zaehle; code=$(hole "aufgaben" "")
[ "$code" = "403" ] || melde "t01 ohne Token: HTTP $code, erwartet 403"

zaehle; code=$(hole "aufgaben" "falsches-token")
[ "$code" = "403" ] || melde "t02 falscher Token: HTTP $code, erwartet 403"

# --- t03: lesen ------------------------------------------------------------
zaehle; code=$(hole "aufgaben")
if [ "$code" != "200" ]; then
  melde "t03 lesen: HTTP $code, erwartet 200"
else
  for schluessel in ok stand rang_am zaehler gruppen bereiche; do
    zaehle
    [ "$(feld "has(\"$schluessel\")")" = "true" ] || melde "t03 Antwort fehlt Schluessel $schluessel"
  done
fi

# --- t04/t05: anlegen und wiederfinden -------------------------------------
zaehle; code=$(sende "aufgabe" '{"felder":{"titel":"Test A","bereich":"__test__"},"quelle":"dashboard"}')
id_a="$(feld '.aufgabe.id')"
if [ "$code" != "200" ] || [ -z "$id_a" ] || [ "$id_a" = "null" ]; then
  melde "t04 anlegen: HTTP $code, Rumpf $(rumpf)"
else
  zaehle
  [ "$(feld '.aufgabe.status')" = "offen" ] || melde "t04 neue Aufgabe hat Status $(feld '.aufgabe.status'), erwartet offen"
fi

zaehle; hole "aufgaben?bereich=__test__" >/dev/null
[ "$(feld '[.gruppen.alles_offen[].titel] | index("Test A")')" != "null" ] \
  || melde "t05 angelegte Aufgabe erscheint nicht in alles_offen"

# --- t06/t07/t08: erledigen, auch zweimal ----------------------------------
zaehle; code=$(sende "aufgabe/aktion" "{\"id\":$id_a,\"aktion\":\"erledigt\"}")
[ "$code" = "200" ] || melde "t06 erledigen: HTTP $code, Rumpf $(rumpf)"

zaehle; hole "aufgaben?bereich=__test__" >/dev/null
[ "$(feld '[.gruppen.alles_offen[].titel] | index("Test A")')" = "null" ] \
  || melde "t07 erledigte Aufgabe steht noch in alles_offen"

zaehle; code=$(sende "aufgabe/aktion" "{\"id\":$id_a,\"aktion\":\"erledigt\"}")
if [ "$code" != "200" ]; then
  melde "t08 zweites erledigen: HTTP $code, erwartet 200"
else
  zaehle
  [ "$(feld '.hinweis')" != "null" ] || melde "t08 zweites erledigen meldet keinen Hinweis"
  zaehle
  [ "$(sql "select verschoben_anzahl from aufgabe where id = $id_a")" = "0" ] \
    || melde "t08 zweites erledigen hat den Verschiebe-Zaehler veraendert"
fi

# --- t09/t10/t11: Fehlerfaelle ---------------------------------------------
zaehle; code=$(sende "aufgabe/aktion" '{"id":999999999,"aktion":"erledigt"}')
[ "$code" = "404" ] || melde "t09 unbekannte id: HTTP $code, erwartet 404"

zaehle; code=$(sende "aufgabe/aktion" "{\"id\":$id_a,\"aktion\":\"fliegen\"}")
[ "$code" = "400" ] || melde "t10 unbekannte Aktion: HTTP $code, erwartet 400"

zaehle; code=$(sende "aufgabe" '{}')
[ "$code" = "400" ] || melde "t11 leerer Rumpf: HTTP $code, erwartet 400"

# --- t12: doppelte Kennung -------------------------------------------------
zaehle; sende "aufgabe" '{"felder":{"titel":"Test B","bereich":"__test__"},"quelle":"siri","quelle_kennung":"__test_k1__"}' >/dev/null
id_b1="$(feld '.aufgabe.id')"
sende "aufgabe" '{"felder":{"titel":"Test B anders","bereich":"__test__"},"quelle":"siri","quelle_kennung":"__test_k1__"}' >/dev/null
id_b2="$(feld '.aufgabe.id')"
[ -n "$id_b1" ] && [ "$id_b1" = "$id_b2" ] || melde "t12 gleiche Kennung ergab verschiedene ids: $id_b1 und $id_b2"
zaehle
[ "$(sql "select count(*) from aufgabe where quelle_kennung = '__test_k1__'")" = "1" ] \
  || melde "t12 gleiche Kennung erzeugte mehrere Zeilen"

# --- t13/t14: verschieben --------------------------------------------------
zaehle; sende "aufgabe/aktion" "{\"id\":$id_b1,\"aktion\":\"morgen\"}" >/dev/null
gelesen="$(sql "select schlummert_bis = current_date + 1 and verschoben_anzahl = 1 from aufgabe where id = $id_b1")"
[ "$gelesen" = "t" ] || melde "t13 morgen setzte schlummert_bis oder Zaehler falsch"

zaehle; sende "aufgabe/aktion" "{\"id\":$id_b1,\"aktion\":\"woche\"}" >/dev/null
gelesen="$(sql "select schlummert_bis = current_date + 7 and verschoben_anzahl = 2 from aufgabe where id = $id_b1")"
[ "$gelesen" = "t" ] || melde "t14 woche setzte schlummert_bis oder Zaehler falsch"

# --- t15: Bereichsfilter ---------------------------------------------------
zaehle; hole "aufgaben?bereich=__kein_solcher__" >/dev/null
[ "$(feld '.zaehler.offen')" = "0" ] || melde "t15 Bereichsfilter wirkt nicht: offen $(feld '.zaehler.offen')"

# --- t16/t17/t18: aendern, wartet, verworfen -------------------------------
zaehle; sende "aufgabe" '{"felder":{"titel":"Test C","bereich":"__test__"},"quelle":"dashboard"}' >/dev/null
id_c="$(feld '.aufgabe.id')"
code=$(sende "aufgabe/aktion" "{\"id\":$id_c,\"aktion\":\"aendern\",\"felder\":{\"titel\":\"Test C neu\",\"faellig_am\":\"2026-11-09\",\"bereich\":\"__test__\"}}")
gelesen="$(sql "select titel = 'Test C neu' and faellig_am = date '2026-11-09' from aufgabe where id = $id_c")"
{ [ "$code" = "200" ] && [ "$gelesen" = "t" ]; } || melde "t16 aendern: HTTP $code, Pruefung $gelesen"

zaehle; code=$(sende "aufgabe/aktion" "{\"id\":$id_c,\"aktion\":\"wartet\",\"wert\":\"Schreiner\"}")
gelesen="$(sql "select status = 'wartet' and wartet_auf = 'Schreiner' from aufgabe where id = $id_c")"
{ [ "$code" = "200" ] && [ "$gelesen" = "t" ]; } || melde "t17 wartet: HTTP $code, Pruefung $gelesen"

zaehle; code=$(sende "aufgabe/aktion" "{\"id\":$id_c,\"aktion\":\"verworfen\"}")
gelesen="$(sql "select status = 'verworfen' from aufgabe where id = $id_c")"
{ [ "$code" = "200" ] && [ "$gelesen" = "t" ]; } || melde "t18 verworfen: HTTP $code, Pruefung $gelesen"

# --- t19: Umlaute und Emoji durch die ganze Kette ---------------------------
# Ueber "felder", damit kein Modellaufruf noetig ist. Geprueft wird die
# Antwort und zusaetzlich, was wirklich in der Tabelle steht.
zaehle
probe='Grüße an Jörg über Größe 🙂'
sende "aufgabe" "$(jq -n --arg t "$probe" '{felder:{titel:$t,bereich:"__test__"},quelle:"dashboard"}')" >/dev/null
id_u="$(feld '.aufgabe.id')"
[ "$(feld '.aufgabe.titel')" = "$probe" ] \
  || melde "t19 Antwort gibt den Titel veraendert zurueck: $(feld '.aufgabe.titel')"

zaehle
gelesen="$(sql "select titel = '$probe' from aufgabe where id = $id_u")"
[ "$gelesen" = "t" ] || melde "t19 in der Tabelle steht nicht derselbe Titel"

zaehle
hole "aufgaben?bereich=__test__" >/dev/null
[ "$(feld "[.gruppen.alles_offen[].titel] | index(\"$probe\")")" != "null" ] \
  || melde "t19 der Titel kommt beim Lesen veraendert zurueck"

# --- Ergebnis --------------------------------------------------------------
if [ "$fehlerzahl" -eq 0 ]; then
  echo "api.sh: alle $pruefungen Pruefungen bestanden"
  exit 0
fi
echo "$fehlerzahl von $pruefungen Pruefungen fehlgeschlagen"
exit 1
