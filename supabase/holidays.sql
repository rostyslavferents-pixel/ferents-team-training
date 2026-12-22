-- =====================================================================
-- Канікулярний розклад: на період (дати від–до) замінює звичайний тижневий розклад секції
-- days     — дні тижня (1 = понеділок … 7 = неділя)
-- slots    — час груп: [{ "group_name": "Старша", "start_time": "09:30", "end_time": "11:30" }, …]
-- off_dates — вихідні дні всередині періоду
-- published_at — поки порожнє, бачить лише сенсей; «Опублікувати» = бачать усі + сповіщення
create table if not exists public.schedule_periods (
  id           bigint generated always as identity primary key,
  title        text not null default 'Зимові канікули',
  section      text not null,
  date_from    date not null,
  date_to      date not null,
  days         smallint[] not null default '{}',
  slots        jsonb not null default '[]'::jsonb,
  off_dates    date[] not null default '{}',
  place        text,
  published_at timestamptz,
  created_at   timestamptz not null default now(),
  check (date_to >= date_from)
);
alter table public.schedule_periods enable row level security;
drop policy if exists coach_all on public.schedule_periods;
drop policy if exists member_read on public.schedule_periods;
create policy coach_all on public.schedule_periods for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy member_read on public.schedule_periods for select to authenticated
  using (published_at is not null and public.is_member());
revoke all on public.schedule_periods from anon;
grant select, insert, update, delete on public.schedule_periods to authenticated;
