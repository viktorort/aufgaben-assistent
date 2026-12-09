#!/usr/bin/env bash
# Prueft die Schnittstellen-Funktionen der Datenbank (Spec 6).
set -uo pipefail
HIER="$(cd "$(dirname "$0")" && pwd)"

if bash "$HIER/sql-pruefung.sh" "$HIER/funktionen.sql"; then
  echo "funktionen.sh: alle Pruefungen bestanden"
  exit 0
fi
echo "funktionen.sh: Pruefungen fehlgeschlagen"
exit 1
