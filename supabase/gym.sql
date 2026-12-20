-- =====================================================================
-- Зал: гайд по тренуваннях у тренажерному залі (два тренування по черзі)
-- gym_guide — сам гайд (редагує сенсей; бачать спортсмени груп із data->'groups')
-- gym_log   — відмітки «Виконано» (спортсмен — собі, сенсей — усім)
-- gym_max   — особистий максимум з тесту, ват (напр. k = 'bike', 'ski')
create table if not exists public.gym_guide (
  key         text primary key,
  data        jsonb not null,
  updated_at  timestamptz not null default now()
);
alter table public.gym_guide enable row level security;
drop policy if exists coach_all on public.gym_guide;
drop policy if exists athlete_read on public.gym_guide;
create policy coach_all on public.gym_guide for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_read on public.gym_guide for select to authenticated
  using (public.my_role() = 'athlete' and exists (
    select 1 from jsonb_array_elements_text(coalesce(data -> 'groups', '[]'::jsonb)) g where public.is_my_group(g, null)));
revoke all on public.gym_guide from anon;
grant select, insert, update, delete on public.gym_guide to authenticated;

create table if not exists public.gym_log (
  id          bigint generated always as identity primary key,
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  workout     integer not null check (workout between 1 and 9),
  date        date not null default (now() at time zone 'Europe/Kyiv')::date,
  created_at  timestamptz not null default now(),
  unique (athlete_id, workout, date)
);
alter table public.gym_log enable row level security;
drop policy if exists coach_all on public.gym_log;
drop policy if exists athlete_own on public.gym_log;
create policy coach_all on public.gym_log for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_own on public.gym_log for all to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text))
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text));
revoke all on public.gym_log from anon;
grant select, insert, update, delete on public.gym_log to authenticated;

create table if not exists public.gym_max (
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  k           text not null,
  w           integer not null check (w between 20 and 3000),
  updated_at  timestamptz not null default now(),
  primary key (athlete_id, k)
);
alter table public.gym_max enable row level security;
drop policy if exists coach_all on public.gym_max;
drop policy if exists athlete_own on public.gym_max;
create policy coach_all on public.gym_max for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_own on public.gym_max for all to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text))
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text));
revoke all on public.gym_max from anon;
grant select, insert, update, delete on public.gym_max to authenticated;
notify pgrst, 'reload schema';
