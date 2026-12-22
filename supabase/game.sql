-- =====================================================================
-- Гра «Додзьо»: особисті рекорди спортсменів (fight — перемог поспіль, combo — технік у серії, belt — найвищий складений тест на пояс, індекс у BELTS)
create table if not exists public.game_records (
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  mode        text not null check (mode in ('fight', 'combo', 'belt')),
  best        integer not null check (best >= 0),
  updated_at  timestamptz not null default now(),
  primary key (athlete_id, mode)
);
alter table public.game_records enable row level security;
drop policy if exists coach_all on public.game_records;
drop policy if exists athlete_own on public.game_records;
create policy coach_all on public.game_records for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_own on public.game_records for all to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text))
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text));
revoke all on public.game_records from anon;
grant select, insert, update, delete on public.game_records to authenticated;
