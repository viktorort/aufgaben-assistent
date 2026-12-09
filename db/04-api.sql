-- Schnittstellen-Funktionen des Dashboards (Spec 6).
--
-- Die Logik liegt hier und nicht in n8n-Knoten: so ist sie ohne HTTP pruefbar
-- (tests/funktionen.sql) und die Workflows bleiben Webhook -> Postgres -> Antwort.
-- Jede Funktion gibt jsonb zurueck: entweder {ok:true, ...} oder
-- {ok:false, code:<HTTP-Code>, fehler:"..."}. Den Code setzt der Workflow
-- unveraendert als Antwortstatus.

-- ---------------------------------------------------------------------------
-- Anlegen
-- ---------------------------------------------------------------------------

create or replace function aufgabe_anlegen(
  p_felder  jsonb,
  p_quelle  text,
  p_kennung text default null
) returns jsonb
language plpgsql
as $$
declare
  v_titel       text;
  v_kennung     text;
  v_faellig     date;
  v_schlummert  date;
  v_eingeordnet boolean;
  v_rohdatum    text;
  v_vorhanden   aufgabe;
  v_neu         aufgabe;
begin
  -- Einmal trimmen, dann ueberall derselbe Wert: sonst findet die Suche eine
  -- Zeile nicht wieder, die mit Leerzeichen am Rand hereinkam.
  v_kennung := nullif(btrim(coalesce(p_kennung, '')), '');

  -- Gleiche Kennung schon da: bestehende Zeile zurueckgeben, nichts anlegen.
  -- Telegram wiederholt Nachrichten bei Zeitueberschreitung.
  if v_kennung is not null then
    select * into v_vorhanden from aufgabe where quelle_kennung = v_kennung;
    if found then
      return jsonb_build_object('ok', true, 'hinweis', 'bereits erfasst',
                                'aufgabe', to_jsonb(v_vorhanden));
    end if;
  end if;

  v_titel := nullif(btrim(coalesce(p_felder->>'titel', '')), '');
  if v_titel is null then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'titel fehlt');
  end if;

  v_eingeordnet := coalesce((p_felder->>'eingeordnet')::boolean, true);

  -- Ein Datum, das keines ist ("Freitag", "2026-11-31"), darf den Zuruf nicht
  -- kosten. Es wird verworfen und die Aufgabe gilt als nicht eingeordnet -
  -- lieber unsortiert als verloren (Spec 9).
  v_faellig := null;
  v_rohdatum := nullif(btrim(coalesce(p_felder->>'faellig_am', '')), '');
  if v_rohdatum is not null then
    begin
      v_faellig := v_rohdatum::date;
    exception when others then
      v_faellig := null;
      v_eingeordnet := false;
    end;
  end if;

  v_schlummert := null;
  v_rohdatum := nullif(btrim(coalesce(p_felder->>'schlummert_bis', '')), '');
  if v_rohdatum is not null then
    begin
      v_schlummert := v_rohdatum::date;
    exception when others then
      v_schlummert := null;
      v_eingeordnet := false;
    end;
  end if;

  insert into aufgabe (
    titel, original, notiz, bereich, status, faellig_am, wartet_auf,
    aufwand, schlummert_bis, quelle, quelle_kennung, eingeordnet
  ) values (
    v_titel,
    -- original ist pflicht: ohne eigenen Rohtext steht der Titel darin.
    coalesce(nullif(btrim(coalesce(p_felder->>'original', '')), ''), v_titel),
    nullif(btrim(coalesce(p_felder->>'notiz', '')), ''),
    coalesce(nullif(btrim(coalesce(p_felder->>'bereich', '')), ''), 'Unsortiert'),
    coalesce(nullif(p_felder->>'status', ''), 'offen'),
    v_faellig,
    nullif(btrim(coalesce(p_felder->>'wartet_auf', '')), ''),
    coalesce(nullif(p_felder->>'aufwand', ''), 'mittel'),
    v_schlummert,
    p_quelle,
    v_kennung,
    v_eingeordnet
  ) returning * into v_neu;

  return jsonb_build_object('ok', true, 'aufgabe', to_jsonb(v_neu));
exception
  when check_violation then
    return jsonb_build_object('ok', false, 'code', 400,
      'fehler', 'unerlaubter Wert in status, aufwand oder quelle');
  when unique_violation then
    -- Wettlauf zweier gleichzeitiger Anfragen mit derselben Kennung.
    select * into v_vorhanden from aufgabe where quelle_kennung = v_kennung;
    return jsonb_build_object('ok', true, 'hinweis', 'bereits erfasst',
                              'aufgabe', to_jsonb(v_vorhanden));
end;
$$;

-- ---------------------------------------------------------------------------
-- Aktionen
-- ---------------------------------------------------------------------------

create or replace function aufgabe_aktion(
  p_id     bigint,
  p_aktion text,
  p_wert   text  default null,
  p_felder jsonb default null
) returns jsonb
language plpgsql
as $$
declare
  a aufgabe;
begin
  -- Sperre fuer die Dauer der Aktion: ohne sie sehen zwei fast gleichzeitige
  -- Anfragen (Doppelklick, Knopf und Dashboard) beide den alten Stand und
  -- schreiben beide - der Verschiebe-Zaehler waere dann falsch.
  select * into a from aufgabe where id = p_id for update;
  if not found then
    return jsonb_build_object('ok', false, 'code', 404, 'fehler', 'unbekannte Aufgabe');
  end if;

  if p_aktion not in ('erledigt', 'morgen', 'woche', 'verworfen', 'wartet', 'aendern') then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'unbekannte Aktion');
  end if;

  -- Knoepfe bleiben in alten Telegram-Nachrichten anklickbar. Ein zweiter
  -- Druck bestaetigt freundlich und aendert nichts - auch nicht den Zaehler.
  if a.status in ('erledigt', 'verworfen')
     and p_aktion in ('erledigt', 'verworfen', 'morgen', 'woche') then
    return jsonb_build_object('ok', true, 'hinweis', 'war bereits ' || a.status,
                              'aufgabe', to_jsonb(a));
  end if;

  -- Eine wartende Aufgabe schlummert ohnehin nicht in der Liste; sie zu
  -- verschieben bewirkt nichts, wuerde aber den Zaehler hochtreiben und sie
  -- spaeter faelschlich unter "schon oefter verschoben" fuehren.
  if a.status = 'wartet' and p_aktion in ('morgen', 'woche') then
    return jsonb_build_object('ok', true,
      'hinweis', 'wartet auf ' || coalesce(a.wartet_auf, 'jemand anderen')
                 || ' - verschieben aendert daran nichts',
      'aufgabe', to_jsonb(a));
  end if;

  case p_aktion
    when 'erledigt' then
      update aufgabe set status = 'erledigt', erledigt_am = now(), geaendert_am = now()
      where id = p_id returning * into a;

    when 'verworfen' then
      update aufgabe set status = 'verworfen', geaendert_am = now()
      where id = p_id returning * into a;

    when 'morgen' then
      update aufgabe set schlummert_bis = current_date + 1,
                         verschoben_anzahl = verschoben_anzahl + 1,
                         geaendert_am = now()
      where id = p_id returning * into a;

    when 'woche' then
      update aufgabe set schlummert_bis = current_date + 7,
                         verschoben_anzahl = verschoben_anzahl + 1,
                         geaendert_am = now()
      where id = p_id returning * into a;

    when 'wartet' then
      if nullif(btrim(coalesce(p_wert, '')), '') is null then
        return jsonb_build_object('ok', false, 'code', 400,
          'fehler', 'wartet braucht einen Wert: auf wen oder was');
      end if;
      update aufgabe set status = 'wartet', wartet_auf = btrim(p_wert), geaendert_am = now()
      where id = p_id returning * into a;

    when 'aendern' then
      if p_felder is null or p_felder = '{}'::jsonb then
        return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'aendern braucht felder');
      end if;
      -- Nur uebergebene Schluessel werden angefasst; fehlende bleiben, wie sie sind.
      update aufgabe set
        titel          = coalesce(nullif(btrim(coalesce(p_felder->>'titel', '')), ''), titel),
        bereich        = coalesce(nullif(btrim(coalesce(p_felder->>'bereich', '')), ''), bereich),
        aufwand        = coalesce(nullif(p_felder->>'aufwand', ''), aufwand),
        status         = coalesce(nullif(p_felder->>'status', ''), status),
        notiz          = case when p_felder ? 'notiz'
                              then nullif(btrim(coalesce(p_felder->>'notiz', '')), '') else notiz end,
        wartet_auf     = case when p_felder ? 'wartet_auf'
                              then nullif(btrim(coalesce(p_felder->>'wartet_auf', '')), '') else wartet_auf end,
        faellig_am     = case when p_felder ? 'faellig_am'
                              then (nullif(p_felder->>'faellig_am', ''))::date else faellig_am end,
        schlummert_bis = case when p_felder ? 'schlummert_bis'
                              then (nullif(p_felder->>'schlummert_bis', ''))::date else schlummert_bis end,
        -- Wird eine erledigte Aufgabe wieder geoeffnet, darf der alte
        -- Erledigungszeitpunkt nicht stehen bleiben: der Freitagsrueckblick
        -- zaehlt sonst weiter mit.
        erledigt_am    = case when coalesce(nullif(p_felder->>'status', ''), status) <> 'erledigt'
                              then null else erledigt_am end,
        geaendert_am   = now()
      where id = p_id returning * into a;
  end case;

  return jsonb_build_object('ok', true, 'hinweis', null, 'aufgabe', to_jsonb(a));
exception
  when check_violation then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'unerlaubter Wert');
  when invalid_datetime_format or datetime_field_overflow then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'kein gueltiges Datum');
end;
$$;

-- ---------------------------------------------------------------------------
-- Dashboard-Antwort
-- ---------------------------------------------------------------------------

create or replace function dashboard_json(p_bereich text default null)
returns jsonb
language sql
stable
as $$
with
  -- Leerer Bereich wirkt wie kein Filter.
  ak as (
    select a.* from v_aktiv a
    where nullif(btrim(coalesce(p_bereich, '')), '') is null
       or a.bereich = nullif(btrim(coalesce(p_bereich, '')), '')
  ),
  -- Einmal die Felder festlegen, die eine Zeile nach aussen zeigt.
  z as (
    select id, titel, bereich, status, faellig_am, aufwand, verschoben_anzahl,
           eingeordnet, rang, rang_grund, notiz, tage_offen,
           gruppe(faellig_am, status, schlummert_bis, current_date) as grp,
           case aufwand when 'kurz' then 0 when 'mittel' then 1 else 2 end as aufwand_rang
    from ak
  ),
  sp as (
    select id, titel, bereich, notiz, aufwand, schlummert_bis, verschoben_anzahl,
           eingeordnet, tage_offen, tage_bis_wieder
    from v_spaeter
    where nullif(btrim(coalesce(p_bereich, '')), '') is null
       or bereich = nullif(btrim(coalesce(p_bereich, '')), '')
  ),
  w as (
    select id, titel, bereich, notiz, wartet_auf, tage_offen, tage_wartend, nachfassen
    from v_wartet
    where nullif(btrim(coalesce(p_bereich, '')), '') is null
       or bereich = nullif(btrim(coalesce(p_bereich, '')), '')
  )
select jsonb_build_object(
  'ok',      true,
  'stand',   to_char(now(), 'YYYY-MM-DD"T"HH24:MI:SSOF'),
  -- Die Marke des letzten Laufs, nicht der juengste Rang einer Zeile: ein Lauf
  -- ohne zu bewertende Aufgaben ist kein ausgefallener Lauf.
  'rang_am', (select to_char(letzter_bewertungslauf(), 'YYYY-MM-DD"T"HH24:MI:SSOF')),
  'zaehler', jsonb_build_object(
    'ueberfaellig', (select count(*) from z where grp = 'ueberfaellig'),
    'heute',        (select count(*) from z where grp = 'heute'),
    'offen',        (select count(*) from z),
    'wartet',       (select count(*) from w),
    'spaeter',      (select count(*) from sp)
  ),
  'gruppen', jsonb_build_object(
    'ueberfaellig', (select coalesce(jsonb_agg((to_jsonb(z) - 'grp' - 'aufwand_rang')
                                               order by z.faellig_am), '[]'::jsonb)
                     from z where z.grp = 'ueberfaellig'),
    'heute',        (select coalesce(jsonb_agg((to_jsonb(z) - 'grp' - 'aufwand_rang')
                                               order by z.aufwand_rang), '[]'::jsonb)
                     from z where z.grp = 'heute'),
    -- Jetzt dran: nur Aufgaben ohne akute Frist. Fristiges steht in seinen
    -- eigenen Gruppen und wird hier nicht wiederholt.
    'jetzt',        (select coalesce(jsonb_agg((to_jsonb(d) - 'grp' - 'aufwand_rang')), '[]'::jsonb)
                     from (select * from z where z.grp = 'ohne_frist'
                           order by z.rang asc nulls last, z.aufwand_rang asc limit 3) d),
    'wartet',       (select coalesce(jsonb_agg(to_jsonb(w) order by w.tage_wartend desc), '[]'::jsonb)
                     from w),
    'spaeter',      (select coalesce(jsonb_agg(to_jsonb(sp) order by sp.schlummert_bis), '[]'::jsonb)
                     from sp),
    'alles_offen',  (select coalesce(jsonb_agg((to_jsonb(z) - 'grp' - 'aufwand_rang')
                                               order by z.faellig_am asc nulls last,
                                                        z.rang asc nulls last), '[]'::jsonb)
                     from z)
  ),
  'bereiche', (select coalesce(jsonb_agg(distinct bereich order by bereich), '[]'::jsonb) from ak)
)
$$;

-- ---------------------------------------------------------------------------
-- Eingaenge fuer die Webhooks: je Route eine Funktion mit genau einem
-- jsonb-Parameter, naemlich dem Anfragerumpf. Der n8n-Knoten uebergibt ihn
-- unveraendert als einzigen Abfrageparameter - damit wird kein Wert in die
-- Abfrage geschrieben und ein Komma im Text kann nichts zerlegen.
-- ---------------------------------------------------------------------------

create or replace function api_aufgabe_anlegen(p_rumpf jsonb)
returns jsonb
language plpgsql
as $$
declare
  v_felder jsonb;
begin
  if p_rumpf is null or jsonb_typeof(p_rumpf) <> 'object' then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'Rumpf fehlt');
  end if;

  v_felder := p_rumpf->'felder';
  if v_felder is null or jsonb_typeof(v_felder) <> 'object' then
    -- Der original-Zweig (Rohtext mit KI-Einordnung) kommt in Task 4 dazu.
    return jsonb_build_object('ok', false, 'code', 400,
      'fehler', 'felder fehlt');
  end if;

  return aufgabe_anlegen(
    v_felder,
    coalesce(nullif(btrim(coalesce(p_rumpf->>'quelle', '')), ''), 'dashboard'),
    p_rumpf->>'quelle_kennung'
  );
end;
$$;

create or replace function api_aufgabe_aktion(p_rumpf jsonb)
returns jsonb
language plpgsql
as $$
declare
  v_id     bigint;
  v_aktion text;
begin
  if p_rumpf is null or jsonb_typeof(p_rumpf) <> 'object' then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'Rumpf fehlt');
  end if;

  -- Aus JSON kommt die id mal als Zahl, mal als Zeichenkette.
  begin
    v_id := (nullif(btrim(coalesce(p_rumpf->>'id', '')), ''))::bigint;
  exception when invalid_text_representation then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'id ist keine Zahl');
  end;

  if v_id is null then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'id fehlt');
  end if;

  v_aktion := nullif(btrim(coalesce(p_rumpf->>'aktion', '')), '');
  if v_aktion is null then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'aktion fehlt');
  end if;

  return aufgabe_aktion(v_id, v_aktion, p_rumpf->>'wert', p_rumpf->'felder');
end;
$$;
