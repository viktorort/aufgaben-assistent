# Aufgaben-Assistent

Aufgaben per Telegram, Siri oder Browser erfassen. Eine KI ordnet sie ein, bildet jeden Morgen eine Rangliste und schickt tägliche und wöchentliche Impulse.

## Was es macht

- **Erfassen:** Ein Zuruf per Telegram (Text oder Sprachnachricht), ein Siri-Kurzbefehl oder das Eingabefeld im Dashboard genügt. Aus dem Rohtext macht die KI einen Titel als Handlung, erkennt Frist, Aufwand, Bereich und ob die Aufgabe auf jemanden wartet. Der Rohtext bleibt immer erhalten.
- **Priorisieren:** Jeden Morgen um 5:30 bildet die KI für alles ohne akute Frist eine Rangfolge und begründet sie in einem Satz.
- **Erinnern:** Um 6:30 kommt die Morgennachricht (überfällig, heute fällig, die wichtigsten drei, Nachfass-Hinweise) mit drei Knöpfen je Aufgabe. Montag 7:00 folgt der Wochenblick, Freitag 17:00 der Rückblick.
- **Nichts geht verloren:** Erledigt verschwindet eine Aufgabe, verschoben steht sie unter „Später“, wartend unter „Wartet auf“. Fällt die KI aus, wird die Aufgabe trotzdem gespeichert und als „nicht eingeordnet“ markiert.

## Wie es funktioniert

```mermaid
flowchart LR
  T[Telegram] --> N[n8n-Workflows]
  S[Siri-Kurzbefehl] --> N
  D[Dashboard im Browser] --> P[api.php] --> N
  N -->|Zuruf einordnen, Rangliste| K[Claude API]
  N -->|Sprachnachricht| W[Whisper]
  N <-->|je Route eine SQL-Funktion| DB[(PostgreSQL)]
  N -->|Morgen- und Wochenimpuls| T
```

Die Logik liegt bewusst in der Datenbank: Gruppenregeln (überfällig, heute, ohne Frist, wartet), Schnittstellenfunktionen und Impulstexte sind SQL-Funktionen. Jede Route in n8n übergibt genau einen JSON-Parameter an eine Funktion. So lässt sich alles ohne HTTP testen, und kein Nutzertext wird in eine Abfrage geschrieben.

## Technik

- **n8n:** fünf Workflows in `workflows/` (Schnittstelle, Telegram, Rangliste, täglicher und wöchentlicher Impuls). Die Exporte enthalten keine Zugangsdaten. Zugänge und IDs sind Platzhalter.
- **PostgreSQL:** Tabelle, Ansichten und Funktionen in `db/`. Das Einspielen ist beliebig oft wiederholbar.
- **KI:** Claude über die Anthropic API für Einordnung und Rangliste, Whisper für Sprachnachrichten. Die Antwort der KI wird geprüft, bevor sie in die Datenbank geht.
- **Dashboard:** statische Seite in JavaScript (`dashboard/`) mit kleinem PHP-Vermittler. Der Token liegt nur in der Server-Konfiguration, nie im Seitenquelltext. Der Vermittler lässt nur drei bekannte Routen durch.
- **Schutz:** Alle Routen verlangen einen Token im Header. Der Telegram-Bot reagiert nur auf den eigenen Chat.

## Datenschutz und Sicherheit

Die Aufgaben liegen in der eigenen Datenbank auf dem eigenen Server. An die KI geht nur der Text der einzelnen Aufgabe. In diesem Repository stehen keine Schlüssel, Tokens, Chat-IDs oder echten Domains. Die Beispieldaten in den Tests sind erfunden.

## Tests

Die Tests laufen in der CI (GitHub Actions) mit einem Postgres-Service-Container.

| Prüfung | Befehl | Braucht |
|---|---|---|
| Darstellungslogik (19 Tests) | `node --test tests/logik.test.mjs` | Node.js |
| Gruppenregeln und Zeitzone | `bash tests/regeln.sh` | Postgres |
| Schnittstellenfunktionen | `bash tests/funktionen.sh` | Postgres |
| Impulstexte | `bash tests/impuls.sh` | Postgres |
| Rangvergabe, Logik | `bash tests/sql-pruefung.sh tests/bewerten.sql` | Postgres |
| Shell-Skripte | `shellcheck tests/*.sh scripts/*.sh` | shellcheck |

Datenbanktests lokal:

```bash
docker run -d --name aufgaben-test -p 5432:5432 \
  -e POSTGRES_USER=aufgaben -e POSTGRES_PASSWORD=aufgaben -e POSTGRES_DB=aufgaben postgres:16
export PGHOST=localhost PGUSER=aufgaben PGPASSWORD=aufgaben PGDATABASE=aufgaben PGTZ=Europe/Berlin
bash scripts/einspielen.sh
bash tests/regeln.sh && bash tests/funktionen.sh && bash tests/impuls.sh
bash tests/sql-pruefung.sh tests/bewerten.sql
node --test tests/logik.test.mjs
```

Nicht in der CI laufen die Tests gegen eine laufende n8n-Instanz, weil sie einen echten Modellaufruf brauchen und Kosten verursachen:

- `tests/api.sh`: die drei Routen über HTTP
- `tests/ki.sh`: Einordnung von zwölf Beispielzurufen (`tests/ki-faelle.json`) und Sonderfälle
- `tests/bewerten.sh`: Rangvergabe mit echtem Lauf

Sie brauchen `AUFGABEN_BASIS` (zum Beispiel `https://n8n.example.com/webhook/v1`), `AUFGABEN_TOKEN` und die `PG*`-Variablen für dieselbe Datenbank.

## Starten

1. Postgres bereitstellen und `bash scripts/einspielen.sh` ausführen.
2. Die Workflows aus `workflows/` in n8n importieren. Danach Zugänge zuordnen (Postgres, Header-Token, Telegram, Anthropic, OpenAI) und `<TELEGRAM_CHAT_ID>` in den Knoten durch die eigene Chat-ID ersetzen.
3. Die Dateien aus `dashboard/` auf einen Webserver mit PHP legen, `aufgaben-konfig.example.php` als `aufgaben-konfig.php` ablegen und ausfüllen. In `.htaccess` den Pfad zur Passwortdatei anpassen.
4. Optional: Siri-Kurzbefehl nach `docs/siri-kurzbefehl.md`.

## Status

Gebaut im Oktober 2026. Das System läuft auf meinem eigenen n8n-Server, den ich seit August 2025 betreibe.
