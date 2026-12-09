-- Prueffaelle fuer die Rangvergabe (Spec 5.2).
-- Jede Pruefung liefert nur im Fehlerfall eine Zeile.

begin;

create temporary table b_id (name text primary key, id bigint) on commit drop;
create temporary table b_r  (name text primary key, r jsonb)  on commit drop;

insert into aufgabe (titel, original, bereich, status, faellig_am, aufwand, quelle, rang, rang_grund)
values ('R1 ohne Frist',  'x', '__test__', 'offen', null,             'mittel', 'dashboard', null, null),
       ('R2 ohne Frist',  'x', '__test__', 'offen', null,             'kurz',   'dashboard', null, null),
       ('R3 ohne Frist',  'x', '__test__', 'offen', null,             'gross',  'dashboard', 99,   'alter Grund'),
       ('R4 Frist heute', 'x', '__test__', 'offen', current_date,     'mittel', 'dashboard', null, null),
       ('R5 Frist kuenftig','x','__test__', 'offen', current_date + 3, 'mittel', 'dashboard', null, null);

insert into b_id select 'r1', id from aufgabe where titel = 'R1 ohne Frist';
insert into b_id select 'r2', id from aufgabe where titel = 'R2 ohne Frist';
insert into b_id select 'r3', id from aufgabe where titel = 'R3 ohne Frist';
insert into b_id select 'r4', id from aufgabe where titel = 'R4 Frist heute';
insert into b_id select 'r5', id from aufgabe where titel = 'R5 Frist kuenftig';

-- b01: gueltige Rangliste
insert into b_r select 'b01', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', (select id from b_id where name='r2'), 'rang', 1, 'grund', 'schnell vom Tisch'),
  jsonb_build_object('id', (select id from b_id where name='r1'), 'rang', 2, 'grund', 'blockiert nichts'))));

select 'b01 Rangvergabe liefert nicht ok' as fehler
from b_r where name = 'b01' and (r->>'ok') <> 'true';

select 'b01 Rang oder Begruendung nicht gesetzt' as fehler
from aufgabe a, b_id i
where i.name = 'r2' and a.id = i.id
  and (a.rang <> 1 or a.rang_grund <> 'schnell vom Tisch' or a.rang_am is null);

select 'b01 zweite Aufgabe hat nicht Rang 2' as fehler
from aufgabe a, b_id i where i.name = 'r1' and a.id = i.id and a.rang <> 2;

-- b04: nicht genannte Aufgabe behaelt ihren alten Rang
select 'b04 nicht genannte Aufgabe verlor ihren Rang' as fehler
from aufgabe a, b_id i
where i.name = 'r3' and a.id = i.id and (a.rang <> 99 or a.rang_grund <> 'alter Grund');

-- b06: Aufgaben mit akuter Frist (heute, ueberfaellig) bekommen keinen Rang -
-- sie stehen in eigenen Gruppen. Eine kuenftige Frist schliesst den Rang
-- dagegen nicht aus (Spec 4: ohne_frist umfasst faellig_am > heute).
insert into b_r select 'b06', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', (select id from b_id where name='r4'), 'rang', 1, 'grund', 'sollte nicht gesetzt werden'))));

select 'b06 Aufgabe mit Frist heute bekam einen Rang' as fehler
from aufgabe a, b_id i where i.name = 'r4' and a.id = i.id and a.rang is not null;

insert into b_r select 'b09', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', (select id from b_id where name='r5'), 'rang', 1, 'grund', 'kuenftige Frist zaehlt mit'))));

select 'b09 Aufgabe mit kuenftiger Frist bekam keinen Rang' as fehler
from aufgabe a, b_id i where i.name = 'r5' and a.id = i.id and a.rang is null;

-- b02: unbekannte id wird uebergangen, der Rest wird gesetzt
insert into b_r select 'b02', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', 999999999, 'rang', 1, 'grund', 'gibt es nicht'),
  jsonb_build_object('id', (select id from b_id where name='r1'), 'rang', 2, 'grund', 'bleibt gueltig'))));

select 'b02 unbekannte id liess den Lauf scheitern' as fehler
from b_r where name = 'b02' and (r->>'ok') <> 'true';

select 'b02 gueltige Aufgabe wurde nicht gesetzt' as fehler
from aufgabe a, b_id i where i.name = 'r1' and a.id = i.id and a.rang_grund <> 'bleibt gueltig';

select 'b02 uebergangene Zeilen werden nicht gemeldet' as fehler
from b_r where name = 'b02' and (r->>'uebergangen')::int <> 1;

-- b03: doppelter Rang wird eindeutig gemacht
insert into b_r select 'b03', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', (select id from b_id where name='r1'), 'rang', 2, 'grund', 'erste mit 2'),
  jsonb_build_object('id', (select id from b_id where name='r2'), 'rang', 2, 'grund', 'zweite mit 2'),
  jsonb_build_object('id', (select id from b_id where name='r3'), 'rang', 2, 'grund', 'dritte mit 2'))));

select 'b03 doppelte Raenge wurden nicht eindeutig gemacht' as fehler
where (select count(distinct rang) from aufgabe a, b_id i
       where i.name in ('r1','r2','r3') and a.id = i.id and a.rang is not null) <> 3;

select 'b03 Raenge sind nicht fortlaufend ab 1' as fehler
where (select array_agg(a.rang order by a.rang) from aufgabe a, b_id i
       where i.name in ('r1','r2','r3') and a.id = i.id) <> array[1,2,3];

select 'b03 Reihenfolge der Antwort wurde nicht beibehalten' as fehler
from aufgabe a, b_id i where i.name = 'r1' and a.id = i.id and a.rang <> 1;

-- b07: leere Rangliste veraendert nichts und meldet es
insert into b_r select 'b07', rang_setzen('{"rangliste":[]}'::jsonb);
select 'b07 leere Rangliste liefert nicht ok' as fehler
from b_r where name = 'b07' and (r->>'ok') <> 'true';

select 'b07 leere Rangliste meldet nicht 0 gesetzte Zeilen' as fehler
from b_r where name = 'b07' and (r->>'gesetzt')::int <> 0;

-- b08: fehlende rangliste ist ein Fehler
select 'b08 fehlende rangliste liefert nicht Code 400' as fehler
where (rang_setzen('{}'::jsonb)->>'code') <> '400';

-- W3: dieselbe Kennung zweimal in der Rangliste. "UPDATE ... FROM" mit zwei
-- passenden Quellzeilen nimmt eine davon, welche ist unbestimmt - die Liste
-- muss vorher entdoppelt werden.
insert into b_r select 'b10', rang_setzen(jsonb_build_object('rangliste', jsonb_build_array(
  jsonb_build_object('id', (select id from b_id where name='r1'), 'rang', 1, 'grund', 'erste Nennung'),
  jsonb_build_object('id', (select id from b_id where name='r2'), 'rang', 2, 'grund', 'zweite Aufgabe'),
  jsonb_build_object('id', (select id from b_id where name='r1'), 'rang', 3, 'grund', 'dieselbe nochmal'))));

select 'b10 doppelte id ergab keine fortlaufenden Raenge ab 1' as fehler
where (select array_agg(a.rang order by a.rang) from aufgabe a, b_id i
       where i.name in ('r1','r2') and a.id = i.id) <> array[1,2];

select 'b10 die erste Nennung bestimmt nicht den Rang' as fehler
from aufgabe a, b_id i where i.name = 'r1' and a.id = i.id
  and (a.rang <> 1 or a.rang_grund <> 'erste Nennung');

select 'b10 die doppelte Nennung wurde als unbekannt gezaehlt' as fehler
from b_r where name = 'b10' and (r->>'uebergangen')::int <> 0;

-- W13: jeder Lauf hinterlaesst eine Marke, auch wenn nichts zu bewerten war.
-- Sonst meldet check.sh einen Ausfall, den es nicht gab.
insert into b_r select 'b11', rang_setzen('{"rangliste":[]}'::jsonb);

select 'b11 leerer Lauf hinterliess keine Laufmarke' as fehler
where (select extract(epoch from (now() - max(gelaufen_am))) from bewertung_lauf) > 60;

select 'b12 letzter_bewertungslauf() meldet die Marke nicht' as fehler
where letzter_bewertungslauf() is null
   or extract(epoch from (now() - letzter_bewertungslauf())) > 60;

rollback;
