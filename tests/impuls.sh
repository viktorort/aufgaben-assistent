#!/usr/bin/env bash
# Prueft die Impulstexte (Spec 8).
set -uo pipefail
HIER="$(cd "$(dirname "$0")" && pwd)"
if bash "$HIER/sql-pruefung.sh" "$HIER/impuls.sql"; then
  echo "impuls.sh: alle Pruefungen bestanden"; exit 0
fi
echo "impuls.sh: Pruefungen fehlgeschlagen"; exit 1
