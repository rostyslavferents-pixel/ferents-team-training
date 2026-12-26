-- =====================================================================
-- Гра «Karate Fighting Championship»: прогрес, монети й доступ.
-- Наявні таблиці (attendance, awards, gradings, athletes) лише читаються.
-- Спортсмени не мають прямого доступу до таблиць гри: усе йде через функції game_*.

create table if not exists public.game_config (
  id          boolean primary key default true check (id),
  groups      text[] not null default '{Старша,Середня}', -- кому відкрита гра
  start_date  date   not null default '2027-01-01',      -- з якого дня рахуються тренування, атестації й медалі
  prices      jsonb  not null,
  medals      jsonb  not null                            -- рівень -> [золото, срібло, бронза]
);
insert into public.game_config (id, prices, medals) values (true,
  '{"gi:wblue":300,"gi:silver":300,"gi:red":300,"gi:blue":300,"gi:graph":300,
    "bd:white":300,"bd:black":300,"bd:gold":1000,
    "au:fire":1000,"au:bolt":1000,"au:ice":1000,"au:gold":2500,
    "en:smoke":1000,"en:bolt":1000,
    "gi:dragon":1000,"gi:tiger":1000,"gi:camo":1000,"gi:shadow":2500,"gi:ice":2500,"gi:lava":2500,"gi:neon":2500,
    "fx:fire":1000,"fx:ice":1000,"win:confetti":1000,"hall:night":2500,"hall:xmas":2500,"hall:arena":2500}',
  '{"first_step":[150,100,75],"region":[300,200,150],"ua_cup":[600,400,300],"intl":[600,400,300],
    "ua_champ":[1000,700,500],"euro_cup":[2000,1400,1000],"world_cup":[2000,1400,1000],"euro_champ":[2000,1400,1000]}')
on conflict (id) do nothing;

create table if not exists public.game_players (
  pid         text primary key,                          -- id спортсмена або 'coach:пошта'
  athlete_id  uuid unique references public.athletes(id) on delete cascade,
  state       jsonb not null default '{}',               -- образ, рекорди, титули
  rev         integer not null default 0,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create table if not exists public.game_own (
  pid text not null references public.game_players(pid) on delete cascade,
  item text not null, price integer not null check (price >= 0),
  created_at timestamptz not null default now(), primary key (pid, item)
);
-- зароблене в самій грі: ключ (вид, день або тиждень, номер) не дає перевищити межу
create table if not exists public.game_gains (
  pid text not null references public.game_players(pid) on delete cascade,
  kind text not null check (kind in ('win','task','path')),
  period date not null, n integer not null,
  coins integer not null, xp integer not null,
  created_at timestamptz not null default now(), primary key (pid, kind, period, n)
);
alter table public.game_config  enable row level security;
alter table public.game_players enable row level security;
alter table public.game_own     enable row level security;
alter table public.game_gains   enable row level security;
revoke all on public.game_config, public.game_players, public.game_own, public.game_gains from anon, authenticated;
grant select on public.game_config, public.game_players, public.game_own, public.game_gains to authenticated;
create policy coach_read on public.game_config  for select to authenticated using (public.is_coach());
create policy coach_read on public.game_players for select to authenticated using (public.is_coach());
create policy coach_read on public.game_own     for select to authenticated using (public.is_coach());
create policy coach_read on public.game_gains   for select to authenticated using (public.is_coach());

-- хто грає: спортсмен дозволеної групи або сенсей
create or replace function public.game_who(out pid text, out athlete uuid, out name text)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  if public.is_coach() then
    pid := 'coach:' || lower(auth.jwt() ->> 'email'); name := 'Сенсей'; return;
  end if;
  select a.id::text, a.id, a.full_name into pid, athlete, name
    from member_athletes ma
    join members m on m.email = ma.email and m.role = 'athlete'
    join athletes a on a.id = ma.athlete_id
    cross join game_config c
   where ma.email = lower(auth.jwt() ->> 'email')
     and a.group_name = any(c.groups) and a.archived_at is null and coalesce(a.active, true)
   order by a.full_name limit 1;
end $$;

create or replace function public.game_ok() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select pid is not null from game_who()), false) $$;

-- за що дали монети в залі та на змаганнях. Рахується щоразу наново, тож виправлена відмітка одразу враховується
create or replace function public.game_earned(p_athlete uuid)
returns table(day date, kind text, title text, coins integer)
language sql stable security definer set search_path = public as $$
  with c as (select start_date s, medals m from game_config),
  t as (select distinct a.date d from attendance a, c where a.athlete_id = p_athlete and a.present and a.date >= c.s),
  w as (select a.*, coalesce(a.title, '') tt from awards a, c where a.athlete_id = p_athlete and a.status = 'ok' and a.date >= c.s)
  select d, 'train', 'Тренування', 50 from t
  union all select max(d), 'week', 'Повний тиждень', 50 from t group by date_trunc('week', d) having count(*) >= 3
  union all select g.date, 'grade', 'Атестація', 300 from gradings g, c where g.athlete_id = p_athlete and g.passed and g.date >= c.s
  union all select w.date, 'part', 'Участь: ' || max(w.tt), 100 from w group by w.date, lower(btrim(w.tt))
  union all select w.date, 'medal', case w.place when '1' then 'Золото: ' when '2' then 'Срібло: ' else 'Бронза: ' end || w.tt,
           coalesce((c.m -> w.level ->> (w.place::int - 1))::int, 0) from w, c where w.place in ('1','2','3')
$$;

create or replace function public.game_state(p_pid text, p_athlete uuid, p_name text) returns jsonb
language sql stable security definer set search_path = public as $$
  with e as (select * from game_earned(p_athlete)),
  g as (select coalesce(sum(coins),0)::int c, coalesce(sum(xp),0)::int x from game_gains where pid = p_pid),
  o as (select coalesce(sum(price),0)::int p, coalesce(jsonb_agg(item), '[]') l from game_own where pid = p_pid),
  z as (select coalesce(sum(coins),0)::int c from e)
  select jsonb_build_object('ok', true, 'name', p_name, 'coach', p_athlete is null,
    'coins', greatest(0, z.c + g.c - o.p), 'xp', z.c + g.x, 'earned', z.c,
    'own', o.l || case when exists (select 1 from awards a, game_config c where a.athlete_id = p_athlete and a.status = 'ok'
              and a.level = 'ua_champ' and a.place = '1' and a.date >= c.start_date) then '["gi:statue"]'::jsonb else '[]'::jsonb end,
    'week', (select count(*) from game_gains where pid = p_pid and kind = 'win'
              and period = date_trunc('week', now() at time zone 'Europe/Kyiv')::date) * 5,
    'start', (select start_date from game_config),
    'log', coalesce((select jsonb_agg(jsonb_build_object('d', day, 't', title, 'c', coins) order by day desc, kind) from (select * from e order by day desc, kind limit 30) q), '[]'),
    'state', p.state, 'rev', p.rev)
  from game_players p, g, o, z where p.pid = p_pid
$$;

create or replace function public.game_me() returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record;
begin
  if auth.uid() is null then return '{"ok":false,"why":"login"}'; end if;
  select * into w from game_who();
  if w.pid is null then return '{"ok":false,"why":"group"}'; end if;
  insert into game_players(pid, athlete_id) values (w.pid, w.athlete) on conflict (pid) do nothing;
  return game_state(w.pid, w.athlete, w.name);
end $$;

-- образ, рекорди й титули. Монет, досвіду й куплених речей тут немає: їх рахує сервер
create or replace function public.game_save(p_state jsonb, p_rev integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; r integer;
begin
  select * into w from game_who();
  if w.pid is null then raise exception 'forbidden'; end if;
  if jsonb_typeof(p_state) <> 'object' or length(p_state::text) > 12000 then raise exception 'bad state'; end if;
  update game_players set state = p_state - 'coins' - 'xp' - 'own', rev = rev + 1, updated_at = now()
   where pid = w.pid and rev = p_rev returning rev into r;
  if r is null then return (select jsonb_build_object('ok', false, 'state', state, 'rev', rev) from game_players where pid = w.pid); end if;
  return jsonb_build_object('ok', true, 'rev', r);
end $$;

-- win: 5 монет і 5 досвіду, до 10 разів на тиждень; task: 5 досвіду, до 3 на день; path: 10 досвіду, 10 разів за весь час
create or replace function public.game_gain(p_kind text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; t date := (now() at time zone 'Europe/Kyiv')::date; per date; cap int; c int; x int; k int;
begin
  select * into w from game_who();
  if w.pid is null then raise exception 'forbidden'; end if;
  case p_kind
    when 'win'  then per := date_trunc('week', t)::date; cap := 10; c := 5; x := 5;
    when 'task' then per := t;                           cap := 3;  c := 0; x := 5;
    when 'path' then per := '2000-01-01';                cap := 10; c := 0; x := 10;
    else raise exception 'bad kind';
  end case;
  perform 1 from game_players where pid = w.pid for update;
  if not found then raise exception 'no player'; end if;
  select count(*) into k from game_gains where pid = w.pid and kind = p_kind and period = per;
  if k < cap then insert into game_gains values (w.pid, p_kind, per, k + 1, c, x); end if;
  return game_state(w.pid, w.athlete, w.name) - 'state' - 'log' || jsonb_build_object('got', k < cap);
end $$;

create or replace function public.game_buy(p_item text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare w record; pr int; s jsonb;
begin
  select * into w from game_who();
  if w.pid is null then raise exception 'forbidden'; end if;
  select (prices ->> p_item)::int into pr from game_config;
  if pr is null then raise exception 'bad item'; end if;
  perform 1 from game_players where pid = w.pid for update;
  if not found then raise exception 'no player'; end if;
  s := game_state(w.pid, w.athlete, w.name);
  if not (s -> 'own') ? p_item then
    if (s ->> 'coins')::int < pr then return s - 'state' - 'log' || '{"ok":false,"why":"coins"}'; end if;
    insert into game_own(pid, item, price) values (w.pid, p_item, pr);
  end if;
  return game_state(w.pid, w.athlete, w.name) - 'state' - 'log';
end $$;

revoke all on function public.game_who(), public.game_ok(), public.game_earned(uuid), public.game_state(text, uuid, text),
  public.game_me(), public.game_save(jsonb, integer), public.game_gain(text), public.game_buy(text) from public, anon, authenticated;
grant execute on function public.game_ok(), public.game_me(), public.game_save(jsonb, integer), public.game_gain(text), public.game_buy(text) to authenticated;

-- бій із різних телефонів: приватні канали kfc-####, лише для тих, кому відкрита гра
create policy kfc_listen on realtime.messages for select to authenticated using (realtime.topic() like 'kfc-%' and public.game_ok());
create policy kfc_send   on realtime.messages for insert to authenticated with check (realtime.topic() like 'kfc-%' and public.game_ok());
