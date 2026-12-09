-- Prueffaelle fuer die Gruppenregeln aus Spec 4.
-- Jede Pruefung ist ein SELECT, das nur im Fehlerfall eine Zeile liefert.
-- Keine Ausgabe = alle Pruefungen bestanden.
--
-- Bewusst KEIN "set time zone" am Anfang: die Zeitzone der Datenbank ist
-- selbst Gegenstand der Pruefung C1.

-- ---------------------------------------------------------------------------
-- Teil C: Umgebung
-- ---------------------------------------------------------------------------

select 'C1 Zeitzone ist ' || current_setting('TimeZone') || ', erwartet Europe/Berlin' as fehler
where current_setting('TimeZone') <> 'Europe/Berlin';

-- ---------------------------------------------------------------------------
-- Teil A: Regelfunktion gruppe(), datumsunabhaengig geprueft
-- ---------------------------------------------------------------------------

with faelle(nr, beschreibung, faellig, status, schlummert, stichtag, erwartet) as (values
  ( 1, 'Frist gestern',           date '2026-11-02', 'offen',    null::date,        date '2026-11-03', 'ueberfaellig'),
  ( 2, 'Frist heute',             date '2026-11-03', 'offen',    null::date,        date '2026-11-03', 'heute'),
  ( 3, 'Frist morgen',            date '2026-11-04', 'offen',    null::date,        date '2026-11-03', 'ohne_frist'),
  ( 4, 'keine Frist',             null::date,        'offen',    null::date,        date '2026-11-03', 'ohne_frist'),
  ( 5, 'Schlummer laeuft heute aus', null::date,     'offen',    date '2026-11-03', date '2026-11-03', 'ohne_frist'),
  ( 6, 'Schlummer bis morgen',    null::date,        'offen',    date '2026-11-04', date '2026-11-03', 'unsichtbar'),
  ( 7, 'wartet',                  null::date,        'wartet',   null::date,        date '2026-11-03', 'wartet'),
  ( 8, 'wartet mit Frist gestern',date '2026-11-02', 'wartet',   null::date,        date '2026-11-03', 'wartet'),
  ( 9, 'erledigt',                null::date,        'erledigt', null::date,        date '2026-11-03', 'unsichtbar'),
  (10, 'verworfen',               null::date,        'verworfen',null::date,        date '2026-11-03', 'unsichtbar'),
  (11, 'Jahreswechsel',           date '2026-12-31', 'offen',    null::date,        date '2027-01-01', 'ueberfaellig'),
  (12, 'Monatswechsel',           date '2026-10-31', 'offen',    null::date,        date '2026-11-01', 'ueberfaellig'),
  (13, 'Tag der Zeitumstellung',  date '2026-10-25', 'offen',    null::date,        date '2026-10-25', 'heute'),
  (14, 'Mitternacht davor',       date '2026-11-03', 'offen',    null::date,        date '2026-11-03', 'heute'),
  (15, 'Mitternacht danach',      date '2026-11-03', 'offen',    null::date,        date '2026-11-04', 'ueberfaellig'),
  (16, 'Schlummer vorbei, Frist gestern', date '2026-11-01', 'offen', date '2026-11-02', date '2026-11-03', 'ueberfaellig')
)
select 'A' || nr || ' ' || beschreibung || ': erwartet ' || erwartet
       || ', erhalten ' || coalesce(gruppe(faellig, status, schlummert, stichtag), '<null>') as fehler
from faelle
where coalesce(gruppe(faellig, status, schlummert, stichtag), '<null>') <> erwartet;

-- A17/A18 halten fest, wie gerechnet wird; sie koennen nicht fehlschlagen,
-- solange Postgres Datumsarithmetik beherrscht. Die Zeitzone selbst pruefen
-- C1 oben und C2/C3 in regeln.sh - das sind die Pruefungen, die eine falsch
-- gesetzte Container-Zeitzone wirklich finden. A19 zeigt, warum der Code auf
-- dem Datum rechnet und nicht auf dem Zeitstempel.
-- Datumsaddition ueber die Zeitumstellung: die Nacht vom 25.10.2026 hat 25 Stunden.
select 'A17 Tagesaddition ueber die Zeitumstellung ergibt '
       || (date '2026-10-24' + 1)::text || ', erwartet 2026-10-25' as fehler
where (date '2026-10-24' + 1) <> date '2026-10-25';

select 'A18 Wochenaddition ueber die Zeitumstellung ergibt '
       || (date '2026-10-24' + 7)::text || ', erwartet 2026-10-31' as fehler
where (date '2026-10-24' + 7) <> date '2026-10-31';

-- Ein Kalendertag ist nicht immer 24 Stunden. Postgres addiert
-- "interval '1 day'" auf einem Zeitstempel kalendarisch und trifft damit den
-- Folgetag; "interval '24 hours'" tut das an einem Umstellungstag nicht.
-- Genau deshalb rechnet der Code auf Datumswerten. Schlaegt diese Pruefung
-- fehl, ist der Unterschied verschwunden und die Begruendung hinfaellig.
select 'A19 Stundenaddition trifft am Umstellungstag denselben Tag wie die '
       || 'Datumsaddition - die Begruendung fuer current_date + 1 traegt nicht mehr' as fehler
where (timestamptz '2026-10-25 00:30+02:00' + interval '24 hours')::date
      = (date '2026-10-25' + 1);

select 'A20 die kalendarische Addition verfehlt den Folgetag' as fehler
where (timestamptz '2026-10-25 00:30+02:00' + interval '1 day')::date
      <> (date '2026-10-25' + 1);

-- ---------------------------------------------------------------------------
-- Teil B: Ansichten gegen echte Zeilen.
-- Laeuft in einer Transaktion, die zurueckgerollt wird - die Tabelle bleibt
-- unberuehrt, auch wenn eine Pruefung fehlschlaegt.
-- ---------------------------------------------------------------------------

begin;

insert into aufgabe (titel, original, bereich, status, faellig_am, schlummert_bis, aufwand, quelle, geaendert_am) values
  ('B1 ueberfaellig', 'x', '__test__', 'offen',    current_date - 1, null,             'mittel', 'dashboard', now()),
  ('B2 heute',        'x', '__test__', 'offen',    current_date,     null,             'kurz',   'dashboard', now()),
  ('B3 ohne Frist',   'x', '__test__', 'offen',    null,             null,             'mittel', 'dashboard', now()),
  ('B4 schlummert',   'x', '__test__', 'offen',    null,             current_date + 1, 'mittel', 'dashboard', now()),
  ('B5 wartet alt',   'x', '__test__', 'wartet',   null,             null,             'mittel', 'dashboard', now() - interval '8 days'),
  ('B6 wartet neu',   'x', '__test__', 'wartet',   null,             null,             'mittel', 'dashboard', now() - interval '2 days'),
  ('B7 erledigt',     'x', '__test__', 'erledigt', null,             null,             'mittel', 'dashboard', now());

select 'B1 v_ueberfaellig enthaelt nicht genau B1' as fehler
where (select count(*) from v_ueberfaellig where bereich = '__test__') <> 1
   or not exists (select 1 from v_ueberfaellig where titel = 'B1 ueberfaellig');

select 'B2 v_heute enthaelt nicht genau B2' as fehler
where (select count(*) from v_heute where bereich = '__test__') <> 1
   or not exists (select 1 from v_heute where titel = 'B2 heute');

select 'B3 v_ohne_frist enthaelt nicht genau B3' as fehler
where (select count(*) from v_ohne_frist where bereich = '__test__') <> 1
   or not exists (select 1 from v_ohne_frist where titel = 'B3 ohne Frist');

select 'B4 v_aktiv enthaelt nicht genau B1, B2, B3' as fehler
where (select count(*) from v_aktiv where bereich = '__test__') <> 3
   or exists (select 1 from v_aktiv where titel in ('B4 schlummert', 'B5 wartet alt', 'B6 wartet neu', 'B7 erledigt'));

select 'B5 v_wartet enthaelt nicht genau B5 und B6' as fehler
where (select count(*) from v_wartet where bereich = '__test__') <> 2;

select 'B6 nachfassen nicht nur bei B5 gesetzt' as fehler
where not exists (select 1 from v_wartet where titel = 'B5 wartet alt' and nachfassen)
   or exists (select 1 from v_wartet where titel = 'B6 wartet neu' and nachfassen);

select 'B7 tage_wartend bei B5 ist '
       || (select tage_wartend::text from v_wartet where titel = 'B5 wartet alt')
       || ', erwartet 8' as fehler
where (select tage_wartend from v_wartet where titel = 'B5 wartet alt') <> 8;

select 'B8 tage_offen bei B3 ist nicht 0' as fehler
where (select tage_offen from v_ohne_frist where titel = 'B3 ohne Frist') <> 0;

select 'B9 Pflichtspalten fehlen in v_ueberfaellig' as fehler
where not exists (
  select 1 from v_ueberfaellig
  where bereich = '__test__'
    and titel is not null and status is not null and aufwand is not null
    and verschoben_anzahl is not null and eingeordnet is not null
);

-- Doppelte quelle_kennung muss die Datenbank selbst verhindern. Die Pruefung
-- legt die Kennung erst an und versucht sie dann ein zweites Mal - sonst
-- zaehlte sie nur Zeilen, die niemand eingefuegt hat, und waere immer gruen.
create temporary table b_dopp (gelungen boolean) on commit drop;

insert into aufgabe (titel, original, bereich, status, aufwand, quelle, quelle_kennung)
values ('B10 Kennung', 'x', '__test__', 'offen', 'kurz', 'dashboard', '__test_b10__');

do $$
begin
  insert into aufgabe (titel, original, bereich, status, aufwand, quelle, quelle_kennung)
  values ('B10 Kennung doppelt', 'x', '__test__', 'offen', 'kurz', 'dashboard', '__test_b10__');
  insert into b_dopp values (true);
exception when unique_violation then
  insert into b_dopp values (false);
end $$;

select 'B10 doppelte quelle_kennung wurde angenommen' as fehler
from b_dopp where gelungen;

rollback;
