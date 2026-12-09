-- Impulstexte (Spec 8).
--
-- Der Text entsteht hier und nicht im Workflow: so ist prüfbar, dass
-- Überfälliges oben steht, Begründungen mitkommen und eine leere Lage
-- trotzdem eine Nachricht erzeugt.
--
-- Rückgabe: { ok, leer, text, aufgaben: [{id, nr, titel}] }
-- "aufgaben" sind die höchstens fünf Einträge, die eigene Knopf-Nachrichten
-- bekommen. Mehr wäre morgens kein Impuls, sondern eine Flut.

set client_encoding = 'UTF8';

create or replace function impuls_taeglich()
returns jsonb
language plpgsql
as $$
declare
  v_zeilen   text[] := array[]::text[];
  v_knoepfe  jsonb  := '[]'::jsonb;
  v_anzahl_u integer;
  v_anzahl_h integer;
  v_anzahl_o integer;
  v_nr       integer := 0;
  v_lauf     timestamptz;
  r          record;
begin
  select count(*) into v_anzahl_u from v_ueberfaellig;
  select count(*) into v_anzahl_h from v_heute;
  select count(*) into v_anzahl_o from v_aktiv;

  if v_anzahl_o = 0 then
    return jsonb_build_object(
      'ok', true, 'leer', true, 'aufgaben', '[]'::jsonb,
      'text', 'Guten Morgen. Es ist nichts offen - weder fällig noch überfällig.'
              || E'\n' || 'Wenn dir etwas einfällt, schick es mir einfach.');
  end if;

  v_zeilen := array_append(v_zeilen, 'Guten Morgen. ' ||
    case when v_anzahl_u > 0 then v_anzahl_u || ' überfällig' else '' end ||
    case when v_anzahl_u > 0 and v_anzahl_h > 0 then ', ' else '' end ||
    case when v_anzahl_h > 0 then v_anzahl_h || ' heute fällig' else '' end ||
    case when v_anzahl_u = 0 and v_anzahl_h = 0 then 'Heute ist nichts fällig.' else '.' end);

  -- Überfällig zuerst. Diese Reihenfolge ist Absicht und wird geprüft.
  if v_anzahl_u > 0 then
    v_zeilen := v_zeilen || array[''::text, 'Überfällig'];
    for r in select * from v_ueberfaellig loop
      v_zeilen := array_append(v_zeilen, '- ' || r.titel
        || ' (seit ' || (current_date - r.faellig_am) || ' T'
        || case when r.verschoben_anzahl >= 3
                then ', ' || r.verschoben_anzahl || '× verschoben' else '' end || ')');
    end loop;
  end if;

  if v_anzahl_h > 0 then
    v_zeilen := v_zeilen || array[''::text, 'Heute fällig'];
    for r in select * from v_heute loop
      v_zeilen := array_append(v_zeilen, '- ' || r.titel || ' (' || r.aufwand || ')');
    end loop;
  end if;

  -- Die drei wichtigsten ohne akute Frist, mit der Begründung aus der Nacht.
  if exists (select 1 from v_ohne_frist) then
    v_zeilen := v_zeilen || array[''::text, 'Jetzt dran'];
    for r in select * from v_ohne_frist limit 3 loop
      v_zeilen := array_append(v_zeilen, '- ' || r.titel || ' (' || r.aufwand || ')');
      if coalesce(r.rang_grund, '') <> '' then
        v_zeilen := array_append(v_zeilen, '  ' || r.rang_grund);
      end if;
    end loop;

    -- Fiel der nächtliche Lauf aus, stammt diese Reihenfolge von vorgestern.
    -- Spec 9 verlangt den Hinweis für Dashboard und Morgennachricht.
    v_lauf := letzter_bewertungslauf();
    if v_lauf is null then
      v_zeilen := array_append(v_zeilen, '  (noch keine Rangfolge - der erste Lauf steht aus)');
    elsif v_lauf < now() - interval '30 hours' then
      v_zeilen := array_append(v_zeilen, '  (Rangfolge von gestern - der nächtliche Lauf fiel aus)');
    end if;
  end if;

  if exists (select 1 from v_wartet where nachfassen) then
    v_zeilen := v_zeilen || array[''::text, 'Nachfassen'];
    for r in select * from v_wartet where nachfassen loop
      v_zeilen := array_append(v_zeilen, '- ' || r.titel || ' (wartet seit ' || r.tage_wartend || ' T'
        || case when coalesce(r.wartet_auf, '') <> '' then ' auf ' || r.wartet_auf else '' end || ')');
    end loop;
  end if;

  -- Knopf-Nachrichten: überfällig, dann heute, dann die wichtigsten, höchstens fünf.
  for r in
    select id, titel, 1 as stufe, faellig_am, rang from v_ueberfaellig
    union all
    select id, titel, 2 as stufe, faellig_am, rang from v_heute
    union all
    select id, titel, 3 as stufe, faellig_am, rang from (select * from v_ohne_frist limit 3) o
    order by stufe, faellig_am nulls last, rang nulls last
    limit 5
  loop
    v_nr := v_nr + 1;
    v_knoepfe := v_knoepfe || jsonb_build_object('id', r.id, 'nr', v_nr, 'titel', r.titel);
  end loop;

  return jsonb_build_object('ok', true, 'leer', false,
    'text', array_to_string(v_zeilen, E'\n'), 'aufgaben', v_knoepfe);
end;
$$;

create or replace function impuls_woche(p_art text)
returns jsonb
language plpgsql
as $$
declare
  v_zeilen   text[] := array[]::text[];
  v_knoepfe  jsonb  := '[]'::jsonb;
  v_erledigt integer := 0;
  v_neu      integer := 0;
  v_nr       integer := 0;
  r          record;
begin
  if p_art not in ('montag', 'freitag') then
    return jsonb_build_object('ok', false, 'code', 400, 'fehler', 'unbekannte Art');
  end if;

  if p_art = 'montag' then
    v_zeilen := array_append(v_zeilen, 'Die Woche im Blick.');

    if exists (select 1 from v_aktiv where faellig_am is not null
                 and faellig_am <= current_date + 7) then
      v_zeilen := v_zeilen || array[''::text, 'Fristen dieser Woche'];
      for r in select * from v_aktiv where faellig_am is not null
               and faellig_am <= current_date + 7 order by faellig_am loop
        v_zeilen := array_append(v_zeilen, '- ' || to_char(r.faellig_am, 'DD.MM.') || ' ' || r.titel);
        v_nr := v_nr + 1;
        if v_nr <= 5 then
          v_knoepfe := v_knoepfe || jsonb_build_object('id', r.id, 'nr', v_nr, 'titel', r.titel);
        end if;
      end loop;
    else
      v_zeilen := v_zeilen || array[''::text, 'Diese Woche läuft keine Frist ab.'];
    end if;

    if exists (select 1 from v_aktiv where verschoben_anzahl >= 3) then
      v_zeilen := v_zeilen || array[''::text, 'Schon öfter verschoben'];
      for r in select * from v_aktiv where verschoben_anzahl >= 3
               order by verschoben_anzahl desc limit 5 loop
        v_zeilen := array_append(v_zeilen, '- ' || r.titel || ' (' || r.verschoben_anzahl || '×)');
      end loop;
    end if;

  else
    -- Nur, was heute noch als erledigt gilt: eine wieder geöffnete Aufgabe
    -- zählt nicht mit.
    select count(*) into v_erledigt from aufgabe
     where status = 'erledigt' and erledigt_am >= now() - interval '7 days';
    select count(*) into v_neu from aufgabe
     where angelegt_am >= now() - interval '7 days';

    v_zeilen := array_append(v_zeilen,
      'Rückblick: ' || v_erledigt || ' erledigt, ' || v_neu || ' neu dazu.');

    if exists (select 1 from v_aktiv where verschoben_anzahl >= 3) then
      v_zeilen := v_zeilen || array[''::text, 'Das bleibt liegen - zerlegen oder verwerfen?'];
      for r in select * from v_aktiv where verschoben_anzahl >= 3
               order by verschoben_anzahl desc limit 5 loop
        v_zeilen := array_append(v_zeilen, '- ' || r.titel || ' (' || r.verschoben_anzahl || '× verschoben)');
        v_nr := v_nr + 1;
        v_knoepfe := v_knoepfe || jsonb_build_object('id', r.id, 'nr', v_nr, 'titel', r.titel);
      end loop;
    else
      v_zeilen := v_zeilen || array[''::text, 'Nichts bleibt auffällig liegen.'];
    end if;
  end if;

  return jsonb_build_object('ok', true, 'leer', false, 'art', p_art,
    'erledigt_woche', v_erledigt, 'neu_woche', v_neu,
    'text', array_to_string(v_zeilen, E'\n'), 'aufgaben', v_knoepfe);
end;
$$;
