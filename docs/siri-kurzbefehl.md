# Aufgabe per Siri oder Kurzbefehl notieren

Ziel: unterwegs eine Aufgabe diktieren, ohne eine App zu oeffnen. Das Diktat
geht an die Schnittstelle, die KI formt daraus den naechsten Schritt.

## Einmalig einrichten

1. **Kurzbefehle** auf dem iPhone oeffnen, oben rechts **+**.
2. Aktion **Text diktieren** hinzufuegen (Suchfeld: "diktieren").
   Bei *Beenden nach* die Einstellung **Nach Pause** waehlen.
3. Aktion **Inhalte von URL abrufen** hinzufuegen. Dann **Pfeil nach unten**
   antippen, um die Felder zu zeigen, und eintragen:

   | Feld | Wert |
   |---|---|
   | URL | `https://n8n.example.com/webhook/v1/aufgabe` |
   | Methode | `POST` |
   | Header | Name `X-Dashboard-Token`, Wert: der Token (siehe unten) |
   | Body anfordern | `JSON` |

   Im JSON-Body drei Felder anlegen:

   | Schluessel | Typ | Wert |
   |---|---|---|
   | `original` | Text | die Variable **Diktierter Text** |
   | `quelle` | Text | `siri` |
   | `quelle_kennung` | Text | `siri-` + die Variable **Aktuelles Datum** (Format: beliebig, nur eindeutig) |

4. Aktion **Benachrichtigung anzeigen** anhaengen, Inhalt: den Wert
   `aufgabe.titel` aus der Antwort. So siehst du sofort, was notiert wurde.
5. Den Kurzbefehl **Aufgabe notieren** nennen. Damit laeuft er auch per Zuruf:
   *"Hey Siri, Aufgabe notieren"*.

## Der Token

Der Token steht auf diesem Rechner in `~/.config/aufgaben-dashboard/token`.
Anzeigen mit:

```bash
cat ~/.config/aufgaben-dashboard/token
```

Er gehoert in das Header-Feld des Kurzbefehls. Nicht in eine Notiz, nicht in
eine Nachricht, nicht in dieses Verzeichnis - hier steht er bewusst nicht.

## Pruefen

Kurzbefehl starten, "Fahrradinspektion" diktieren. Erwartet: die
Benachrichtigung zeigt einen Titel wie "Fahrradwerkstatt anrufen und
Inspektionstermin vereinbaren". Die Aufgabe steht danach im Dashboard und in der
naechsten Morgennachricht.

## Wenn nichts passiert

- **HTTP 403:** Der Token im Header stimmt nicht.
- **HTTP 400:** Das Feld `original` ist leer - das Diktat hat nichts erkannt.
- **HTTP 503:** Die Datenbank ist nicht erreichbar. Der Zuruf kommt per
  Telegram zurueck, einfach spaeter nochmal.
