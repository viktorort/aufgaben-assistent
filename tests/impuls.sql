-- Prueffaelle fuer die Impulstexte (Spec 8).
-- Jede Pruefung liefert nur im Fehlerfall eine Zeile.

begin;

create temporary table i_r (name text primary key, r jsonb) on commit drop;

-- i02 zuerst, solange die Lage leer ist: keine offene Aufgabe im Bestand.
update aufgabe set status = 'verworfen' where status in ('offen', 'wartet');

insert into i_r select 'i02', impuls_taeglich();

select 'i02 leere Lage wird nicht als leer gemeldet' as fehler
from i_r where name = 'i02' and (r->>'leer') <> 'true';

select 'i02 leere Lage erzeugt keinen Text' as fehler
from i_r where name = 'i02' and (length(coalesce(r->>'text', '')) < 10);

-- Lage aufbauen
insert into aufgabe (titel, original, bereich, status, faellig_am, aufwand, quelle,
                     rang, rang_grund, verschoben_anzahl, geaendert_am, angelegt_am)
values ('Workshop-Unterlagen schicken', 'x', '__test__', 'offen', current_date - 6, 'mittel', 'dashboard', null, null, 3, now(), now() - interval '20 days'),
       ('Newsletter-Entwurf pruefen',         'x', '__test__', 'offen', current_date - 1, 'kurz',   'dashboard', null, null, 0, now(), now() - interval '3 days'),
       ('Korrektur lesen',                   'x', '__test__', 'offen', current_date,     'kurz',   'dashboard', null, null, 0, now(), now() - interval '2 days'),
       ('Reifen wechseln lassen',            'x', '__test__', 'offen', current_date,     'mittel', 'dashboard', null, null, 0, now(), now() - interval '2 days'),
       ('Fahrradwerkstatt anrufen',                  'x', '__test__', 'offen', null,             'kurz',   'dashboard', 1, 'in vier Minuten vom Tisch', 0, now(), now() - interval '5 days'),
       ('Regal anbringen',                   'x', '__test__', 'offen', null,             'mittel', 'dashboard', 2, 'liegt seit zwei Wochen',     0, now(), now() - interval '14 days'),
       ('Ausflug planen',                     'x', '__test__', 'offen', null,             'gross',  'dashboard', 3, 'kein Druck, aber im Kopf',   0, now(), now() - interval '9 days'),
       ('Angebot Schreiner',                'x', '__test__', 'wartet', null,            'mittel', 'dashboard', null, null, 0, now() - interval '9 days', now() - interval '12 days');

insert into i_r select 'i01', impuls_taeglich();

select 'i01 ueberfaellige Aufgaben fehlen im Text' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%Workshop-Unterlagen schicken%';

select 'i01 heute faellige Aufgaben fehlen im Text' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%Korrektur lesen%';

select 'i01 ueberfaellig steht nicht vor heute' as fehler
from i_r where name = 'i01'
  and position('Workshop-Unterlagen' in (r->>'text')) > position('Korrektur lesen' in (r->>'text'));

select 'i01 Lage wird faelschlich als leer gemeldet' as fehler
from i_r where name = 'i01' and (r->>'leer') <> 'false';

select 'i03 Begruendung der Rangfolge fehlt im Text' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%in vier Minuten vom Tisch%';

select 'i04 Knopfliste traegt nicht die echten Kennungen' as fehler
from i_r r, aufgabe a
where r.name = 'i01' and a.titel = 'Workshop-Unterlagen schicken'
  and not exists (
    select 1 from jsonb_array_elements(r.r->'aufgaben') e
    where (e->>'id')::bigint = a.id);

select 'i04 Knopfliste ist laenger als fuenf' as fehler
from i_r where name = 'i01' and jsonb_array_length(r->'aufgaben') > 5;

select 'i04 Knopfliste beginnt nicht mit der ueberfaelligsten Aufgabe' as fehler
from i_r where name = 'i01'
  and (r->'aufgaben'->0->>'titel') <> 'Workshop-Unterlagen schicken';

select 'i05 wartende Aufgabe mit Nachfassbedarf fehlt' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%Schreiner%';

select 'i05 Hinweis auf das Nachfassen fehlt' as fehler
from i_r where name = 'i01' and lower(r->>'text') not like '%nachfass%';

select 'i07 Verschiebe-Zaehler wird nicht genannt' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%3%verschoben%';

-- Montag und Freitag.
-- Der Rueckblick zaehlt ueber den ganzen Bestand - das ist so gewollt, es ist
-- der Woche. Die Pruefung misst deshalb die Veraenderung, nicht die
-- absolute Zahl: sonst haengt sie davon ab, was er selbst erledigt hat.
create temporary table i_vorher (erledigt integer) on commit drop;
insert into i_vorher
select (impuls_woche('freitag')->>'erledigt_woche')::int;

insert into aufgabe (titel, original, bereich, status, aufwand, quelle, erledigt_am, angelegt_am)
values ('Diese Woche erledigt A', 'x', '__test__', 'erledigt', 'kurz', 'dashboard', now() - interval '2 days', now() - interval '9 days'),
       ('Diese Woche erledigt B', 'x', '__test__', 'erledigt', 'kurz', 'dashboard', now() - interval '1 day',  now() - interval '8 days'),
       ('Vor drei Wochen fertig', 'x', '__test__', 'erledigt', 'kurz', 'dashboard', now() - interval '21 days', now() - interval '30 days');

insert into i_r select 'i06', impuls_woche('freitag');

select 'i06 Rueckblick zaehlt die zwei neuen erledigten Aufgaben nicht' as fehler
from i_r r, i_vorher v
where r.name = 'i06' and (r.r->>'erledigt_woche')::int <> v.erledigt + 2;

select 'i13 Rueckblick zaehlt eine vor drei Wochen erledigte Aufgabe mit' as fehler
from i_r r, i_vorher v
where r.name = 'i06' and (r.r->>'erledigt_woche')::int > v.erledigt + 2;

select 'i06 Rueckblick nennt Liegenbleiber nicht' as fehler
from i_r where name = 'i06' and (r->>'text') not like '%Workshop-Unterlagen schicken%';

insert into i_r select 'i08', impuls_woche('montag');

select 'i08 Wochenplan nennt die Fristen dieser Woche nicht' as fehler
from i_r where name = 'i08' and (r->>'text') not like '%Korrektur lesen%';

select 'i08 unbekannte Art liefert keinen Fehler' as fehler
where (impuls_woche('mittwoch')->>'ok') <> 'false';

-- W7: Oberflaechentexte tragen Umlaute (Global Constraints).
select 'i09 der Impulstext schreibt Umlaute in Ersatzschreibung' as fehler
from i_r where name = 'i01'
  and ((r->>'text') like '%ueberfaellig%' or (r->>'text') like '%UEBERFAELLIG%'
    or (r->>'text') like '%faellig%' or (r->>'text') like '%Rueckblick%');

select 'i10 die Ueberschrift der ueberfaelligen Aufgaben fehlt mit Umlaut' as fehler
from i_r where name = 'i01' and (r->>'text') not like '%Überfällig%';

-- W6: faellt der naechtliche Lauf aus, sagt die Morgennachricht das.
-- Spec 9 verlangt es fuer Dashboard UND Morgennachricht.
delete from bewertung_lauf;
insert into bewertung_lauf (gelaufen_am) values (now() - interval '40 hours');
insert into i_r select 'i11', impuls_taeglich();

select 'i11 alter Stand wird in der Morgennachricht verschwiegen' as fehler
from i_r where name = 'i11' and lower(r->>'text') not like '%von gestern%';

delete from bewertung_lauf;
insert into bewertung_lauf (gelaufen_am) values (now() - interval '2 hours');
insert into i_r select 'i12', impuls_taeglich();

select 'i12 frischer Stand wird faelschlich als alt gemeldet' as fehler
from i_r where name = 'i12' and lower(r->>'text') like '%von gestern%';

rollback;
