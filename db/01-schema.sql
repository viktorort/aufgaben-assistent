-- Tabelle des Aufgaben-Dashboards (Spec 3).
-- Mehrfaches Einspielen ist unschaedlich.

create table if not exists aufgabe (
  id                bigserial primary key,
  titel             text        not null,
  original          text        not null,
  notiz             text,
  bereich           text        not null default 'Unsortiert',
  status            text        not null default 'offen'
                      check (status in ('offen','wartet','erledigt','verworfen')),
  faellig_am        date,
  wartet_auf        text,
  aufwand           text        not null default 'mittel'
                      check (aufwand in ('kurz','mittel','gross')),
  schlummert_bis    date,
  verschoben_anzahl integer     not null default 0,
  quelle            text        not null
                      check (quelle in ('telegram','siri','dashboard','unbekannt')),
  quelle_kennung    text        unique,
  eingeordnet       boolean     not null default true,
  angelegt_am       timestamptz not null default now(),
  geaendert_am      timestamptz not null default now(),
  erledigt_am       timestamptz,
  rang              integer,
  rang_grund        text,
  rang_am           timestamptz
);

create index if not exists aufgabe_aktiv_idx on aufgabe (status, schlummert_bis);
create index if not exists aufgabe_frist_idx on aufgabe (faellig_am);
