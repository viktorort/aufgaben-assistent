-- Prueffaelle fuer die Schnittstellen-Funktionen (Spec 6).
-- Jede Pruefung liefert nur im Fehlerfall eine Zeile.
-- Laeuft in einer Transaktion, die zurueckgerollt wird.

begin;

create temporary table t_id (name text primary key, id bigint) on commit drop;
-- Aktionen werden in einem eigenen Statement ausgefuehrt und ihr Ergebnis hier
-- abgelegt. Im selben Statement zu schreiben und die Tabelle zu lesen geht
-- nicht: eine Anweisung sieht den Datenstand von ihrem Beginn.
create temporary table t_r (name text primary key, r jsonb) on commit drop;

-- ---------------------------------------------------------------------------
-- aufgabe_anlegen
-- ---------------------------------------------------------------------------

insert into t_id
select 'a', (aufgabe_anlegen('{"titel":"F Test A","bereich":"__test__"}'::jsonb, 'dashboard', null)->'aufgabe'->>'id')::bigint;

select 'F1 angelegte Aufgabe hat falsche Grundwerte' as fehler
from aufgabe where id = (select id from t_id where name = 'a')
  and (status <> 'offen' or quelle <> 'dashboard' or eingeordnet <> true
       or verschoben_anzahl <> 0 or titel <> 'F Test A');

select 'F2 anlegen ohne Titel wurde angenommen' as fehler
where (aufgabe_anlegen('{"bereich":"__test__"}'::jsonb, 'dashboard', null)->>'ok') <> 'false';

select 'F3 anlegen ohne Titel liefert nicht Code 400' as fehler
where (aufgabe_anlegen('{}'::jsonb, 'dashboard', null)->>'code') <> '400';

select 'F4 anlegen mit leerem Titel wurde angenommen' as fehler
where (aufgabe_anlegen('{"titel":"   "}'::jsonb, 'dashboard', null)->>'ok') <> 'false';

-- Doppelte Kennung: zweiter Aufruf gibt dieselbe Zeile zurueck, keine zweite Zeile.
insert into t_id
select 'k', (aufgabe_anlegen('{"titel":"F Test K","bereich":"__test__"}'::jsonb, 'siri', '__test_k1__')->'aufgabe'->>'id')::bigint;

select 'F5 zweiter Aufruf mit gleicher Kennung liefert andere id' as fehler
where (aufgabe_anlegen('{"titel":"F Test K anders","bereich":"__test__"}'::jsonb, 'siri', '__test_k1__')->'aufgabe'->>'id')::bigint
      <> (select id from t_id where name = 'k');

select 'F6 doppelte Kennung erzeugte eine zweite Zeile' as fehler
where (select count(*) from aufgabe where quelle_kennung = '__test_k1__') <> 1;

select 'F7 Umlaute und Emoji ueberleben das Anlegen nicht' as fehler
where (aufgabe_anlegen('{"titel":"Grüße an Jörg über Größe 🙂","bereich":"__test__"}'::jsonb, 'dashboard', null)
       ->'aufgabe'->>'titel') <> 'Grüße an Jörg über Größe 🙂';

select 'F8 original wird beim Anlegen ueber felder nicht gefuellt' as fehler
from aufgabe where id = (select id from t_id where name = 'a') and (original is null or original = '');

-- ---------------------------------------------------------------------------
-- aufgabe_aktion
-- ---------------------------------------------------------------------------

insert into t_r select 'F9', aufgabe_aktion((select id from t_id where name = 'a'), 'morgen', null, null);

select 'F9 aktion morgen setzt schlummert_bis oder Zaehler falsch' as fehler
from aufgabe a, t_r r
where r.name = 'F9' and a.id = (select id from t_id where name = 'a')
  and ((r.r->>'ok') <> 'true' or a.schlummert_bis <> current_date + 1 or a.verschoben_anzahl <> 1);

insert into t_r select 'F10', aufgabe_aktion((select id from t_id where name = 'a'), 'woche', null, null);

select 'F10 aktion woche setzt schlummert_bis oder Zaehler falsch' as fehler
from aufgabe a, t_r r
where r.name = 'F10' and a.id = (select id from t_id where name = 'a')
  and ((r.r->>'ok') <> 'true' or a.schlummert_bis <> current_date + 7 or a.verschoben_anzahl <> 2);

insert into t_r select 'F11', aufgabe_aktion((select id from t_id where name = 'a'), 'aendern', null,
  '{"titel":"F Test A geaendert","faellig_am":"2026-11-09","bereich":"__test__"}'::jsonb);

select 'F11 aktion aendern uebernimmt die Felder nicht' as fehler
from aufgabe a, t_r r
where r.name = 'F11' and a.id = (select id from t_id where name = 'a')
  and ((r.r->>'ok') <> 'true' or a.titel <> 'F Test A geaendert' or a.faellig_am <> date '2026-11-09');

insert into t_r select 'F12', aufgabe_aktion((select id from t_id where name = 'k'), 'wartet', 'Schreiner', null);

select 'F12 aktion wartet setzt Status oder wartet_auf nicht' as fehler
from aufgabe a, t_r r
where r.name = 'F12' and a.id = (select id from t_id where name = 'k')
  and ((r.r->>'ok') <> 'true' or a.status <> 'wartet' or a.wartet_auf <> 'Schreiner');

insert into t_r select 'F13', aufgabe_aktion((select id from t_id where name = 'a'), 'erledigt', null, null);

select 'F13 aktion erledigt setzt Status oder erledigt_am nicht' as fehler
from aufgabe a, t_r r
where r.name = 'F13' and a.id = (select id from t_id where name = 'a')
  and ((r.r->>'ok') <> 'true' or a.status <> 'erledigt' or a.erledigt_am is null);

-- Zweiter Knopfdruck auf eine erledigte Aufgabe: freundlich, ohne Nebenwirkung. [Review 3]
insert into t_r select 'F14', aufgabe_aktion((select id from t_id where name = 'a'), 'erledigt', null, null);

select 'F14 zweites erledigt meldet keinen Hinweis oder ist nicht ok' as fehler
from t_r r where r.name = 'F14'
  and ((r.r->>'ok') <> 'true' or (r.r->>'hinweis') is null);

select 'F15 zweites erledigt hat den Verschiebe-Zaehler veraendert' as fehler
from aufgabe where id = (select id from t_id where name = 'a') and verschoben_anzahl <> 2;

select 'F16 unbekannte id liefert nicht Code 404' as fehler
where (aufgabe_aktion(999999999, 'erledigt', null, null)->>'code') <> '404';

select 'F17 unbekannte Aktion liefert nicht Code 400' as fehler
where (aufgabe_aktion((select id from t_id where name = 'k'), 'fliegen', null, null)->>'code') <> '400';

select 'F18 geaendert_am wird bei einer Aktion nicht nachgezogen' as fehler
from aufgabe where id = (select id from t_id where name = 'k')
  and geaendert_am < now() - interval '1 minute';

-- ---------------------------------------------------------------------------
-- dashboard_json
-- ---------------------------------------------------------------------------

select 'F19 dashboard_json fehlen Pflichtschluessel' as fehler
from (select dashboard_json(null) as r) t
where not (t.r ? 'ok' and t.r ? 'stand' and t.r ? 'rang_am'
           and t.r ? 'zaehler' and t.r ? 'gruppen' and t.r ? 'bereiche');

select 'F20 dashboard_json fehlen Gruppen' as fehler
from (select dashboard_json(null) as r) t
where not (t.r->'gruppen' ? 'ueberfaellig' and t.r->'gruppen' ? 'heute'
           and t.r->'gruppen' ? 'jetzt' and t.r->'gruppen' ? 'wartet'
           and t.r->'gruppen' ? 'alles_offen');

-- Frische Lage fuer die Gruppenpruefung: drei offene Aufgaben im Testbereich.
update aufgabe set status = 'verworfen' where bereich = '__test__';
insert into aufgabe (titel, original, bereich, status, faellig_am, aufwand, quelle)
values ('G1 ueberfaellig', 'x', '__test__', 'offen', current_date - 2, 'mittel', 'dashboard'),
       ('G2 heute',        'x', '__test__', 'offen', current_date,     'kurz',   'dashboard'),
       ('G3 ohne Frist',   'x', '__test__', 'offen', null,             'mittel', 'dashboard'),
       ('G4 ohne Frist 2', 'x', '__test__', 'offen', null,             'gross',  'dashboard'),
       ('G5 wartet',       'x', '__test__', 'wartet', null,            'mittel', 'dashboard');

select 'F21 Zaehler des Testbereichs sind falsch: ' || (dashboard_json('__test__')->'zaehler')::text as fehler
from (select dashboard_json('__test__') as r) t
where (t.r->'zaehler'->>'ueberfaellig') <> '1'
   or (t.r->'zaehler'->>'heute') <> '1'
   or (t.r->'zaehler'->>'offen') <> '4'
   or (t.r->'zaehler'->>'wartet') <> '1';

select 'F22 gruppen.ueberfaellig enthaelt nicht genau G1' as fehler
from (select dashboard_json('__test__') as r) t
where jsonb_array_length(t.r->'gruppen'->'ueberfaellig') <> 1
   or (t.r->'gruppen'->'ueberfaellig'->0->>'titel') <> 'G1 ueberfaellig';

select 'F23 gruppen.jetzt enthaelt fristige Aufgaben oder mehr als drei' as fehler
from (select dashboard_json('__test__') as r) t
where jsonb_array_length(t.r->'gruppen'->'jetzt') > 3
   or exists (
     select 1 from jsonb_array_elements(t.r->'gruppen'->'jetzt') e
     where (e->>'titel') in ('G1 ueberfaellig', 'G2 heute')
   );

select 'F24 gruppen.alles_offen enthaelt nicht alle vier offenen' as fehler
from (select dashboard_json('__test__') as r) t
where jsonb_array_length(t.r->'gruppen'->'alles_offen') <> 4;

select 'F25 gruppen.wartet traegt kein nachfassen-Merkmal' as fehler
from (select dashboard_json('__test__') as r) t
where not (t.r->'gruppen'->'wartet'->0 ? 'nachfassen');

select 'F26 Bereichsfilter wirkt nicht' as fehler
from (select dashboard_json('__kein_solcher_bereich__') as r) t
where (t.r->'zaehler'->>'offen') <> '0';

select 'F27 Zeilen tragen nicht die Pflichtfelder' as fehler
from (select dashboard_json('__test__') as r) t
where not (t.r->'gruppen'->'alles_offen'->0 ? 'id'
           and t.r->'gruppen'->'alles_offen'->0 ? 'titel'
           and t.r->'gruppen'->'alles_offen'->0 ? 'aufwand'
           and t.r->'gruppen'->'alles_offen'->0 ? 'verschoben_anzahl'
           and t.r->'gruppen'->'alles_offen'->0 ? 'eingeordnet'
           and t.r->'gruppen'->'alles_offen'->0 ? 'rang_grund');

-- ---------------------------------------------------------------------------
-- api_*: ein einziger jsonb-Parameter je Route. So braucht der n8n-Knoten
-- keinen zerlegten Parametersatz und es gibt keine Stelle, an der ein Wert
-- in die Abfrage hineingeschrieben wird.
-- ---------------------------------------------------------------------------

insert into t_r select 'F28', api_aufgabe_anlegen(
  '{"felder":{"titel":"F Test API","bereich":"__test__"},"quelle":"dashboard"}'::jsonb);

select 'F28 api_aufgabe_anlegen liefert nicht ok' as fehler
from t_r r where r.name = 'F28' and (r.r->>'ok') <> 'true';

select 'F29 api_aufgabe_anlegen ohne felder liefert nicht Code 400' as fehler
where (api_aufgabe_anlegen('{"quelle":"dashboard"}'::jsonb)->>'code') <> '400';

select 'F30 api_aufgabe_anlegen ohne quelle nimmt nicht dashboard an' as fehler
from (select api_aufgabe_anlegen('{"felder":{"titel":"F Test Q","bereich":"__test__"}}'::jsonb) as r) t
where (t.r->'aufgabe'->>'quelle') <> 'dashboard';

insert into t_id select 'api', (select (r->'aufgabe'->>'id')::bigint from t_r where name = 'F28');

-- id kommt aus JSON oft als Zeichenkette an.
insert into t_r select 'F31', api_aufgabe_aktion(
  jsonb_build_object('id', (select id from t_id where name = 'api')::text, 'aktion', 'morgen'));

select 'F31 api_aufgabe_aktion nimmt eine id als Zeichenkette nicht an' as fehler
from t_r r where r.name = 'F31' and (r.r->>'ok') <> 'true';

select 'F32 api_aufgabe_aktion ohne id liefert nicht Code 400' as fehler
where (api_aufgabe_aktion('{"aktion":"erledigt"}'::jsonb)->>'code') <> '400';

select 'F33 api_aufgabe_aktion mit unsinniger id liefert nicht Code 400' as fehler
where (api_aufgabe_aktion('{"id":"abc","aktion":"erledigt"}'::jsonb)->>'code') <> '400';

select 'F34 api_aufgabe_aktion ohne aktion liefert nicht Code 400' as fehler
where (api_aufgabe_aktion(jsonb_build_object('id', (select id from t_id where name = 'api')))->>'code') <> '400';

select 'F35 api_aufgabe_aktion reicht felder bei aendern nicht durch' as fehler
from (select api_aufgabe_aktion(jsonb_build_object(
        'id', (select id from t_id where name = 'api'),
        'aktion', 'aendern',
        'felder', '{"titel":"F Test API neu"}'::jsonb)) as r) t
where (t.r->>'ok') <> 'true';

select 'F36 api_aufgabe_aktion reicht wert bei wartet nicht durch' as fehler
from (select api_aufgabe_aktion(jsonb_build_object(
        'id', (select id from t_id where name = 'api'),
        'aktion', 'wartet', 'wert', 'Schreiner')) as r) t
where (t.r->>'ok') <> 'true';

select 'F37 api_aufgabe_anlegen mit leerem Rumpf liefert nicht Code 400' as fehler
where (api_aufgabe_anlegen('{}'::jsonb)->>'code') <> '400';

-- ---------------------------------------------------------------------------
-- Befunde der Abschlusspruefung
-- ---------------------------------------------------------------------------

-- W1: "morgen" auf eine wartende Aufgabe darf den Zaehler nicht erhoehen.
insert into t_id select 'w', (aufgabe_anlegen('{"titel":"F Test Wartend","bereich":"__test__","status":"wartet","wartet_auf":"Schreiner"}'::jsonb, 'dashboard', null)->'aufgabe'->>'id')::bigint;

insert into t_r select 'F38', aufgabe_aktion((select id from t_id where name = 'w'), 'morgen', null, null);

select 'F38 morgen auf eine wartende Aufgabe wurde ausgefuehrt' as fehler
from t_r r where r.name = 'F38' and (r.r->>'hinweis') is null;

select 'F39 morgen auf eine wartende Aufgabe hat den Zaehler erhoeht' as fehler
from aufgabe where id = (select id from t_id where name = 'w') and verschoben_anzahl <> 0;

select 'F40 morgen auf eine wartende Aufgabe hat sie schlummern lassen' as fehler
from aufgabe where id = (select id from t_id where name = 'w') and schlummert_bis is not null;

-- W2: ein unlesbares Datum darf den Zuruf nicht verlieren.
insert into t_r select 'F41', aufgabe_anlegen(
  '{"titel":"F Test Datum","original":"irgendwas mit Freitag","bereich":"__test__","faellig_am":"Freitag"}'::jsonb,
  'telegram', null);

select 'F41 unlesbares Datum wies den Zuruf ab' as fehler
from t_r r where r.name = 'F41' and (r.r->>'ok') <> 'true';

select 'F42 unlesbares Datum wurde nicht als unsortiert vermerkt' as fehler
from t_r r where r.name = 'F41'
  and ((r.r->'aufgabe'->>'eingeordnet') <> 'false' or (r.r->'aufgabe'->>'faellig_am') is not null);

select 'F43 der Rohtext ging beim unlesbaren Datum verloren' as fehler
from t_r r where r.name = 'F41' and (r.r->'aufgabe'->>'original') <> 'irgendwas mit Freitag';

-- K3: wird eine erledigte Aufgabe wieder geoeffnet, darf erledigt_am nicht stehen bleiben.
insert into t_r select 'F44', aufgabe_aktion((select id from t_id where name = 'k'), 'erledigt', null, null);
insert into t_r select 'F45', aufgabe_aktion((select id from t_id where name = 'k'), 'aendern', null, '{"status":"offen"}'::jsonb);

select 'F45 erledigt_am blieb nach dem Wiederoeffnen stehen' as fehler
from aufgabe where id = (select id from t_id where name = 'k') and status = 'offen' and erledigt_am is not null;

-- Weggeschobene Aufgaben duerfen nicht spurlos verschwinden: wer nicht sieht,
-- was er alles verschoben hat, gewoehnt es sich nicht ab.
insert into aufgabe (titel, original, bereich, status, schlummert_bis, aufwand, quelle)
values ('S1 ab morgen',  'x', '__test__', 'offen', current_date + 1, 'kurz',   'dashboard'),
       ('S2 ab naechster Woche', 'x', '__test__', 'offen', current_date + 7, 'mittel', 'dashboard');

select 'F46 gruppen.spaeter fehlt' as fehler
from (select dashboard_json('__test__') as r) t
where not (t.r->'gruppen' ? 'spaeter');

select 'F47 gruppen.spaeter enthaelt nicht die beiden weggeschobenen Aufgaben' as fehler
from (select dashboard_json('__test__') as r) t
where jsonb_array_length(t.r->'gruppen'->'spaeter') <> 2;

select 'F48 spaeter ist nicht nach Wiedervorlage sortiert' as fehler
from (select dashboard_json('__test__') as r) t
where (t.r->'gruppen'->'spaeter'->0->>'titel') <> 'S1 ab morgen';

select 'F49 die Wiedervorlage fehlt in der Zeile' as fehler
from (select dashboard_json('__test__') as r) t
where (t.r->'gruppen'->'spaeter'->0->>'schlummert_bis') is null;

select 'F50 weggeschobene Aufgaben zaehlen faelschlich als offen' as fehler
from (select dashboard_json('__test__') as r) t
where (t.r->'zaehler'->>'offen')::int <> (select count(*) from v_aktiv where bereich = '__test__');

select 'F51 weggeschobene Aufgaben stehen auch unter alles_offen' as fehler
from (select dashboard_json('__test__') as r) t
where exists (
  select 1 from jsonb_array_elements(t.r->'gruppen'->'alles_offen') e
  where (e->>'titel') like 'S_ ab%');

rollback;
