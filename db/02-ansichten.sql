-- Gruppenregeln des Dashboards (Spec 4).
--
-- Die Regel steckt in genau einer Funktion. Sie bekommt den Stichtag als
-- Parameter, statt current_date selbst zu lesen - nur so ist sie fuer
-- Jahreswechsel, Monatswechsel und die Zeitumstellung pruefbar, ohne die
-- Uhr des Servers zu stellen. Die Ansichten rufen sie mit current_date auf.

drop view if exists v_spaeter      cascade;
drop view if exists v_ueberfaellig cascade;
drop view if exists v_heute        cascade;
drop view if exists v_ohne_frist   cascade;
drop view if exists v_wartet       cascade;
drop view if exists v_aktiv        cascade;

create or replace function gruppe(
  faellig_am     date,
  status         text,
  schlummert_bis date,
  stichtag       date
) returns text
language sql
immutable
as $$
  select case
    -- Abgeschlossenes zuerst: es ist nie sichtbar, egal welche Frist daran haengt.
    when status in ('erledigt','verworfen')                      then 'unsichtbar'
    -- Wartendes bleibt wartend, auch mit abgelaufener Frist - es liegt bei anderen.
    when status = 'wartet'                                       then 'wartet'
    when schlummert_bis is not null and schlummert_bis > stichtag then 'unsichtbar'
    when faellig_am is not null and faellig_am < stichtag        then 'ueberfaellig'
    when faellig_am = stichtag                                   then 'heute'
    else                                                              'ohne_frist'
  end
$$;

comment on function gruppe(date, text, date, date) is
  'Gruppe einer Aufgabe am Stichtag: ueberfaellig, heute, ohne_frist, wartet, unsichtbar.';

create view v_aktiv as
select a.*,
       (current_date - a.angelegt_am::date) as tage_offen
from aufgabe a
where gruppe(a.faellig_am, a.status, a.schlummert_bis, current_date)
      in ('ueberfaellig','heute','ohne_frist');

create view v_ueberfaellig as
select * from v_aktiv
where gruppe(faellig_am, status, schlummert_bis, current_date) = 'ueberfaellig'
order by faellig_am;

create view v_heute as
select * from v_aktiv
where gruppe(faellig_am, status, schlummert_bis, current_date) = 'heute'
order by case aufwand when 'kurz' then 0 when 'mittel' then 1 else 2 end;

create view v_ohne_frist as
select * from v_aktiv
where gruppe(faellig_am, status, schlummert_bis, current_date) = 'ohne_frist'
order by rang asc nulls last, angelegt_am asc;

create view v_wartet as
select a.*,
       (current_date - a.angelegt_am::date)  as tage_offen,
       (current_date - a.geaendert_am::date) as tage_wartend,
       (current_date - a.geaendert_am::date) >= 7 as nachfassen
from aufgabe a
where gruppe(a.faellig_am, a.status, a.schlummert_bis, current_date) = 'wartet'
order by a.geaendert_am asc;

-- Was weggeschoben wurde. Nicht "aktiv", aber auch nicht verschwunden: das
-- Dashboard zeigt es am Ende mit dem Tag der Wiedervorlage. Wer nicht sieht,
-- was er alles verschoben hat, gewoehnt es sich nicht ab.
create view v_spaeter as
select a.*,
       (current_date - a.angelegt_am::date) as tage_offen,
       (a.schlummert_bis - current_date)    as tage_bis_wieder
from aufgabe a
where a.status = 'offen'
  and a.schlummert_bis is not null
  and a.schlummert_bis > current_date
order by a.schlummert_bis, a.titel;
