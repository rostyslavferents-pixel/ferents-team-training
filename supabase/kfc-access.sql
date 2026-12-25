-- Гра: облік часу й керування доступом (бачить і змінює лише сенсей)
alter table public.game_config add column if not exists open boolean not null default true;
alter table public.game_config add column if not exists daily_min integer check (daily_min between 5 and 600);

create table if not exists public.game_access (
  athlete_id uuid primary key references public.athletes(id) on delete cascade,
  blocked    boolean not null default false,
  daily_min  integer check (daily_min between 0 and 600),   -- null: як у всіх, 0: без обмеження
  updated_at timestamptz not null default now()
);
create table if not exists public.game_days (
  pid    text not null references public.game_players(pid) on delete cascade,
  day    date not null,
  secs   integer not null default 0,
  bouts  integer not null default 0,
  last_at timestamptz not null default now(),
  primary key (pid, day)
);
alter table public.game_access enable row level security;
alter table public.game_days   enable row level security;
revoke all on public.game_access, public.game_days from anon, authenticated;
grant select on public.game_access, public.game_days to authenticated;
drop policy if exists coach_read on public.game_access;
drop policy if exists coach_read on public.game_days;
create policy coach_read on public.game_access for select to authenticated using (public.is_coach());
create policy coach_read on public.game_days   for select to authenticated using (public.is_coach());

-- чи можна грати зараз: null (можна), 'closed', 'blocked' або 'limit'; left: скільки секунд лишилося (null: без обмеження)
create or replace function public.game_gate(p_athlete uuid, out why text, out remain integer, out lim integer)
language plpgsql stable security definer set search_path = public as $$
declare c record; a record; used int;
begin
  if p_athlete is null then return; end if;
  select open, daily_min into c from game_config;
  select blocked, daily_min into a from game_access where athlete_id = p_athlete;
  lim := nullif(coalesce(a.daily_min, c.daily_min), 0);
  if not c.open then why := 'closed'; return; end if;
  if coalesce(a.blocked, false) then why := 'blocked'; return; end if;
  if lim is null then return; end if;
  select secs into used from game_days where pid = p_athlete::text and day = (now() at time zone 'Europe/Kyiv')::date;
  remain := greatest(0, lim * 60 - coalesce(used, 0));
  if remain = 0 then why := 'limit'; end if;
end $$;

create or replace function public.game_ok() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare w record;
begin
  select * into w from game_who();
  if w.pid is null then return false; end if;
  return (select why is null from game_gate(w.athlete));
end $$;

create or replace function public.game_me() returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; g record;
begin
  if auth.uid() is null then return '{"ok":false,"why":"login"}'; end if;
  select * into w from game_who();
  if w.pid is null then return '{"ok":false,"why":"group"}'; end if;
  select * into g from game_gate(w.athlete);
  if g.why is not null then return jsonb_build_object('ok', false, 'why', g.why, 'limit', g.lim); end if;
  insert into game_players(pid, athlete_id) values (w.pid, w.athlete) on conflict (pid) do nothing;
  return game_state(w.pid, w.athlete, w.name) || jsonb_build_object('left', g.remain, 'limit', g.lim);
end $$;

-- гра нагадує про себе раз на 20 секунд, поки справді грають. Час рахує сервер, довша перерва не зараховується
create or replace function public.game_beat(p_bouts integer default 0) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; g record; t date := (now() at time zone 'Europe/Kyiv')::date; b int := least(greatest(coalesce(p_bouts, 0), 0), 5);
begin
  select * into w from game_who();
  if w.pid is null then return '{"ok":false,"why":"group"}'; end if;
  if exists (select 1 from game_players where pid = w.pid) then
    insert into game_days as d (pid, day, bouts) values (w.pid, t, b)
    on conflict (pid, day) do update set
      secs = d.secs + case when now() - d.last_at <= interval '45 seconds' then extract(epoch from now() - d.last_at)::int else 0 end,
      bouts = d.bouts + b, last_at = now();
  end if;
  select * into g from game_gate(w.athlete);
  return jsonb_build_object('ok', g.why is null, 'why', g.why, 'left', g.remain, 'limit', g.lim);
end $$;

create or replace function public.game_stats() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t date := (now() at time zone 'Europe/Kyiv')::date;
begin
  if not public.is_coach() then raise exception 'forbidden'; end if;
  return (select jsonb_build_object('open', c.open, 'limit', c.daily_min, 'list', coalesce((
    select jsonb_agg(jsonb_build_object('id', a.id, 'name', a.full_name, 'section', a.section,
        'today', coalesce(d.t, 0), 'week', coalesce(d.w, 0), 'all', coalesce(d.s, 0), 'bouts', coalesce(d.b, 0), 'btoday', coalesce(d.bt, 0),
        'days', d.days, 'opened', p.rev > 0 or d.s is not null,
        'last', greatest(case when p.rev > 0 then p.updated_at end, d.l),
        'wins', coalesce((p.state -> 'st' ->> 'win')::numeric, 0), 'sv', p.state -> 'sv', 'tm', p.state -> 'tm',
        'path', case when jsonb_typeof(p.state -> 'ps') = 'array' then jsonb_array_length(p.state -> 'ps') else 0 end,
        'blocked', coalesce(x.blocked, false), 'limit', x.daily_min,
        'account', exists (select 1 from member_athletes ma join members m on m.email = ma.email and m.role = 'athlete' where ma.athlete_id = a.id))
      order by a.full_name)
    from athletes a
    left join game_players p on p.athlete_id = a.id
    left join game_access x on x.athlete_id = a.id
    left join lateral (select sum(secs) s, sum(secs) filter (where day = t) t, sum(secs) filter (where day > t - 7) w,
        sum(bouts) b, sum(bouts) filter (where day = t) bt, max(last_at) l,
        jsonb_object_agg(day, secs) filter (where day > t - 7) days from game_days where pid = p.pid) d on true
    where a.group_name = any(c.groups) and a.archived_at is null and coalesce(a.active, true)), '[]')) from game_config c);
end $$;

create or replace function public.game_set_access(p_athlete uuid, p_blocked boolean, p_min integer) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_coach() then raise exception 'forbidden'; end if;
  insert into game_access(athlete_id, blocked, daily_min) values (p_athlete, coalesce(p_blocked, false), p_min)
  on conflict (athlete_id) do update set blocked = excluded.blocked, daily_min = excluded.daily_min, updated_at = now();
end $$;
create or replace function public.game_set_common(p_open boolean, p_min integer) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_coach() then raise exception 'forbidden'; end if;
  update game_config set open = coalesce(p_open, true), daily_min = nullif(p_min, 0) where id;
end $$;

revoke all on function public.game_gate(uuid), public.game_beat(integer), public.game_stats(), public.game_set_access(uuid, boolean, integer), public.game_set_common(boolean, integer) from public, anon, authenticated;
grant execute on function public.game_beat(integer), public.game_stats(), public.game_set_access(uuid, boolean, integer), public.game_set_common(boolean, integer) to authenticated;
