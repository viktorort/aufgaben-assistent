-- Rangvergabe (Spec 5.2).
--
-- Die Saeuberung der Modellantwort liegt hier, nicht im Workflow: unbekannte
-- Kennungen, doppelte Raenge und eine leere Liste sind Faelle, die man pruefen
-- koennen muss, ohne das Modell zu rufen.

-- Marke je Lauf. Ohne sie waere "wann lief die Bewertung zuletzt" an rang_am
-- der Zeilen abzulesen - und ein Lauf, bei dem es nichts zu bewerten gab,
-- saehe aus wie ein ausgefallener.
create table if not exists bewertung_lauf (
  id          bigserial primary key,
  gelaufen_am timestamptz not null default now(),
  gesetzt     integer not null default 0
);

create or replace function lauf_vermerken(p_gesetzt integer default 0)
returns timestamptz
language sql
as $$
  insert into bewertung_lauf (gelaufen_am, gesetzt)
  values (now(), coalesce(p_gesetzt, 0))
  returning gelaufen_am
$$;

create or replace function letzter_bewertungslauf()
returns timestamptz
language sql
stable
as $$
  select max(gelaufen_am) from bewertung_lauf
$$;

create or replace function rang_setzen(p_antwort jsonb)
returns jsonb
language plpgsql
as $$
declare
  v_liste      jsonb;
  v_gesetzt    integer := 0;
  v_uebergangen integer := 0;
  v_jetzt      timestamptz := now();
begin
  v_liste := p_antwort->'rangliste';
  if v_liste is null or jsonb_typeof(v_liste) <> 'array' then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'rangliste fehlt');
  end if;

  -- Reihenfolge der Antwort zaehlt, nicht der gelieferte Rangwert: so sind
  -- doppelte oder luckenhafte Raenge unschaedlich und das Ergebnis ist
  -- immer fortlaufend ab 1.
  with genannt as (
    select (e.wert->>'id')::text as id_text,
           e.wert->>'grund'      as grund,
           e.nr                  as nr
    from jsonb_array_elements(v_liste) with ordinality as e(wert, nr)
  ),
  vorschlag as (
    -- Nennt das Modell dieselbe Kennung zweimal, zaehlt die erste Nennung.
    -- Zwei Quellzeilen fuer dieselbe Zielzeile waeren in "update ... from"
    -- sonst unbestimmt: welche gewinnt, sagt Postgres nicht zu.
    select distinct on (id_text) id_text, grund,
           row_number() over (order by nr) as reihe
    from genannt
    order by id_text, nr
  ),
  gueltig as (
    -- Nur Aufgaben, die ueberhaupt einen Rang tragen duerfen: offen, sichtbar,
    -- ohne akute Frist. Alles andere steht in eigenen Gruppen.
    select v.*, o.id
    from vorschlag v
    join v_ohne_frist o on o.id::text = v.id_text
  ),
  nummeriert as (
    select id, grund, row_number() over (order by reihe) as neuer_rang
    from gueltig
  ),
  geschrieben as (
    update aufgabe a
       set rang       = n.neuer_rang,
           rang_grund = left(coalesce(n.grund, ''), 200),
           rang_am    = v_jetzt
      from nummeriert n
     where a.id = n.id
    returning a.id
  )
  select count(*) into v_gesetzt from geschrieben;

  -- Uebergangen sind nur unbekannte oder nicht bewertbare Kennungen, nicht
  -- die Wiederholungen derselben.
  select count(distinct id_text) - v_gesetzt into v_uebergangen
  from jsonb_array_elements(v_liste) e(wert),
       lateral (select (e.wert->>'id')::text as id_text) x;

  perform lauf_vermerken(v_gesetzt);

  return jsonb_build_object('ok', true, 'gesetzt', v_gesetzt,
                            'uebergangen', greatest(v_uebergangen, 0), 'rang_am', v_jetzt);
end;
$$;

-- Liste fuer das Modell: nur was bewertet werden darf, mit den Angaben aus
-- Spec 5.2 und ohne alles, was die Entscheidung nicht braucht.
create or replace function bewertung_liste()
returns jsonb
language sql
stable
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', id,
           'titel', titel,
           'bereich', bereich,
           'aufwand', aufwand,
           'tage_offen', tage_offen,
           'verschoben_anzahl', verschoben_anzahl
         ) order by angelegt_am), '[]'::jsonb)
  from v_ohne_frist
$$;
