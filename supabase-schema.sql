-- =====================================================================
-- Ferents Team Training — схема бази даних
-- Як запустити: Supabase → SQL Editor → New query → вставити весь файл → Run.
-- Скрипт можна безпечно запускати повторно: він нічого не видаляє з даних.
--
-- ПЕРЕД ЗАПУСКОМ: заміни ВАШ_EMAIL@gmail.com нижче на свій email,
-- з яким будеш входити в додаток.
-- =====================================================================


-- 1. Тренери, яким дозволено бачити й змінювати дані
create table if not exists public.coaches (
  email text primary key
);

insert into public.coaches (email)
values (lower('ВАШ_EMAIL@gmail.com'))
on conflict do nothing;

-- Перевірка "чи поточний користувач — тренер"
create or replace function public.is_coach()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.coaches
    where email = lower(auth.jwt() ->> 'email')
  );
$$;


-- 2. Доповнюємо існуючу таблицю спортсменів новими полями
alter table public.athletes add column if not exists belt        text;
alter table public.athletes add column if not exists parent_name text;
alter table public.athletes add column if not exists phone       text;
alter table public.athletes add column if not exists notes       text;
alter table public.athletes add column if not exists active      boolean not null default true;
alter table public.athletes add column if not exists created_at  timestamptz not null default now();
alter table public.athletes add column if not exists section     text;  -- секція: Наварія / Сихів
alter table public.athletes add column if not exists achievements text;     -- заслуги (вписує тренер)
alter table public.athletes add column if not exists rating_place integer; -- місце в рейтингу (null — не в рейтингу)


-- 3. Відвідування та оплати (тип athlete_id підлаштовується під тип athletes.id)
do $$
declare
  id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a
  where a.attrelid = 'public.athletes'::regclass and a.attname = 'id';

  execute format($f$
    create table if not exists public.attendance (
      id          bigint generated always as identity primary key,
      athlete_id  %s not null references public.athletes(id) on delete cascade,
      date        date not null,
      present     boolean not null default true,
      unique (athlete_id, date)
    )$f$, id_type);

  execute format($f$
    create table if not exists public.payments (
      id          bigint generated always as identity primary key,
      athlete_id  %s not null references public.athletes(id) on delete cascade,
      month       date not null,               -- перше число місяця, напр. 2026-10-01
      amount      numeric(10,2) not null default 0,
      paid_at     date not null default current_date,
      note        text,
      unique (athlete_id, month)
    )$f$, id_type);
end $$;


-- 4. Розклад, події, матеріали
create table if not exists public.schedule (
  id          bigint generated always as identity primary key,
  group_name  text not null,
  weekday     smallint not null check (weekday between 1 and 7),  -- 1 = понеділок
  start_time  time not null,
  end_time    time,
  place       text
);
alter table public.schedule add column if not exists section text;  -- секція: Наварія / Сихів

create table if not exists public.events (
  id          bigint generated always as identity primary key,
  title       text not null,
  date        date not null,
  place       text,
  description text
);
alter table public.events add column if not exists participants jsonb not null default '[]'::jsonb;  -- id спортсменів-учасників
alter table public.events add column if not exists trip jsonb not null default '{}'::jsonb;  -- пам'ятка до виїзду, кімнати й місця в автобусі

create table if not exists public.materials (
  id          bigint generated always as identity primary key,
  title       text not null,
  url         text,
  description text,
  created_at  timestamptz not null default now()
);


-- 5. Безпека: доступ ТІЛЬКИ для залогіненого тренера.
--    Старі політики (зокрема відкритий доступ для anon) видаляються.
do $$
declare
  t text;
  p record;
begin
  foreach t in array array['athletes','attendance','payments','schedule','events','materials','coaches'] loop
    execute format('alter table public.%I enable row level security', t);

    for p in select policyname from pg_policies where schemaname = 'public' and tablename = t loop
      execute format('drop policy %I on public.%I', p.policyname, t);
    end loop;

    execute format(
      'create policy coach_all on public.%I for all to authenticated
         using (public.is_coach()) with check (public.is_coach())', t);

    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;


-- 6. Атестації (історія поясів)
do $$
declare id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a where a.attrelid = 'public.athletes'::regclass and a.attname = 'id';

  execute format($f$
    create table if not exists public.gradings (
      id          bigint generated always as identity primary key,
      athlete_id  %s not null references public.athletes(id) on delete cascade,
      date        date not null,
      belt        text not null,
      passed      boolean not null default true,
      note        text
    )$f$, id_type);
end $$;

alter table public.gradings enable row level security;
drop policy if exists coach_all on public.gradings;
create policy coach_all on public.gradings for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.gradings from anon;
notify pgrst, 'reload schema';


-- 7. Повна дата народження та історія ваги
alter table public.athletes add column if not exists birth_date date;

do $$
declare id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a where a.attrelid = 'public.athletes'::regclass and a.attname = 'id';

  execute format($f$
    create table if not exists public.weights (
      id          bigint generated always as identity primary key,
      athlete_id  %s not null references public.athletes(id) on delete cascade,
      date        date not null,
      weight      numeric(5,1) not null check (weight > 0),
      unique (athlete_id, date)
    )$f$, id_type);
end $$;

alter table public.weights enable row level security;
drop policy if exists coach_all on public.weights;
create policy coach_all on public.weights for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.weights from anon;
notify pgrst, 'reload schema';


-- 8. Завдання на тренування
create table if not exists public.training_plans (
  id          bigint generated always as identity primary key,
  date        date not null,
  group_name  text,             -- null = для всіх груп
  title       text not null,
  tasks       text,
  created_at  timestamptz not null default now()
);
alter table public.training_plans enable row level security;
drop policy if exists coach_all on public.training_plans;
create policy coach_all on public.training_plans for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.training_plans from anon;
notify pgrst, 'reload schema';


-- 9. Учасники команди (батьки, спортсмени, тренери) і чат
create table if not exists public.members (
  email       text primary key,
  full_name   text not null,
  role        text not null default 'parent' check (role in ('coach','parent','athlete')),
  created_at  timestamptz not null default now()
);

-- тренер = є в coaches або доданий у members з роллю coach
create or replace function public.is_coach()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.coaches where email = lower(auth.jwt() ->> 'email'))
      or exists (select 1 from public.members where email = lower(auth.jwt() ->> 'email') and role = 'coach');
$$;

create or replace function public.is_member()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_coach()
      or exists (select 1 from public.members where email = lower(auth.jwt() ->> 'email'));
$$;

create or replace function public.my_name()
returns text language sql stable security definer set search_path = public as $$
  select coalesce(
    (select full_name from public.members where email = lower(auth.jwt() ->> 'email')),
    case when public.is_coach() then 'Тренер' end);
$$;

create table if not exists public.chat_messages (
  id            bigint generated always as identity primary key,
  created_at    timestamptz not null default now(),
  author_email  text not null default lower(auth.jwt() ->> 'email'),
  author_name   text,
  body          text not null check (char_length(body) between 1 and 2000)
);

-- автор і час повідомлення ставляться автоматично (підробити не можна)
create or replace function public.chat_set_author()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.author_email := lower(auth.jwt() ->> 'email');
  new.author_name  := public.my_name();
  new.created_at   := now();
  return new;
end $$;
drop trigger if exists chat_set_author on public.chat_messages;
create trigger chat_set_author before insert on public.chat_messages
  for each row execute function public.chat_set_author();

-- доступ
alter table public.members enable row level security;
alter table public.chat_messages enable row level security;
do $$
declare p record;
begin
  for p in select policyname, tablename from pg_policies
           where schemaname = 'public' and tablename in ('members','chat_messages') loop
    execute format('drop policy %I on public.%I', p.policyname, p.tablename);
  end loop;
end $$;

create policy coach_all on public.members for all to authenticated
  using (public.is_coach()) with check (public.is_coach());

create policy chat_read   on public.chat_messages for select to authenticated using (public.is_member());
create policy chat_write  on public.chat_messages for insert to authenticated with check (public.is_member());
create policy chat_delete on public.chat_messages for delete to authenticated
  using (public.is_coach() or author_email = lower(auth.jwt() ->> 'email'));

-- батьки й спортсмени можуть переглядати розклад, події та матеріали
drop policy if exists member_read on public.schedule;
drop policy if exists member_read on public.events;
drop policy if exists member_read on public.materials;
create policy member_read on public.schedule  for select to authenticated using (public.is_member());
create policy member_read on public.events    for select to authenticated using (public.is_member());
create policy member_read on public.materials for select to authenticated using (public.is_member());

revoke all on public.members, public.chat_messages from anon;

-- повідомлення в чаті приходять миттєво
do $$
begin
  alter publication supabase_realtime add table public.chat_messages;
exception when duplicate_object then null;
end $$;

notify pgrst, 'reload schema';

-- =====================================================================
-- Фото спортсменів (приватне сховище, бачить лише тренер)
-- =====================================================================
alter table public.athletes add column if not exists photo text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('athlete-photos', 'athlete-photos', false, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists "coach athlete photos" on storage.objects;
create policy "coach athlete photos" on storage.objects for all to authenticated
  using (bucket_id = 'athlete-photos' and public.is_coach())
  with check (bucket_id = 'athlete-photos' and public.is_coach());


-- =====================================================================
-- 11. Батьки бачать лише свого спортсмена
do $$
declare id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a where a.attrelid = 'public.athletes'::regclass and a.attname = 'id';
  execute format($f$
    create table if not exists public.member_athletes (
      email      text not null references public.members(email) on delete cascade on update cascade,
      athlete_id %s not null references public.athletes(id) on delete cascade,
      primary key (email, athlete_id)
    )$f$, id_type);
end $$;
alter table public.member_athletes enable row level security;
drop policy if exists coach_all on public.member_athletes;
drop policy if exists own_read on public.member_athletes;
create policy coach_all on public.member_athletes for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
create policy own_read on public.member_athletes for select to authenticated
  using (email = lower(auth.jwt() ->> 'email'));
revoke all on public.member_athletes from anon;

create or replace function public.is_my_athlete(aid text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.member_athletes
    where email = lower(auth.jwt() ->> 'email') and athlete_id::text = aid);
$$;

drop policy if exists member_read on public.athletes;
drop policy if exists member_read on public.attendance;
drop policy if exists member_read on public.gradings;
drop policy if exists member_read on public.weights;
create policy member_read on public.athletes   for select to authenticated using (public.is_my_athlete(id::text));
create policy member_read on public.attendance for select to authenticated using (public.is_my_athlete(athlete_id::text));
create policy member_read on public.gradings   for select to authenticated using (public.is_my_athlete(athlete_id::text));
create policy member_read on public.weights    for select to authenticated using (public.is_my_athlete(athlete_id::text));

-- Рейтинг команди: бачать усі учасники (лише імʼя, група, пояс, місце, заслуги)
create or replace function public.team_rating()
returns table (id text, full_name text, section text, group_name text, belt text, rating_place integer, achievements text)
language sql stable security definer set search_path = public as $$
  select a.id::text, a.full_name, a.section, a.group_name, a.belt, a.rating_place, a.achievements
  from public.athletes a
  where public.is_member() and a.rating_place is not null
  order by a.rating_place;
$$;
revoke execute on function public.team_rating() from anon;
notify pgrst, 'reload schema';


-- =====================================================================
-- 12. Запрошення за посиланням і два рівні доступу (батьки / спортсмен)
do $$
declare id_type text;
begin
  select format_type(a.atttypid, a.atttypmod) into id_type
  from pg_attribute a where a.attrelid = 'public.athletes'::regclass and a.attname = 'id';
  execute format($f$
    create table if not exists public.invites (
      code       text primary key,
      athlete_id %s not null references public.athletes(id) on delete cascade,
      role       text not null check (role in ('parent','athlete')),
      uses_left  integer not null default 2,
      expires_at timestamptz not null default now() + interval '30 days',
      created_at timestamptz not null default now()
    )$f$, id_type);
end $$;
alter table public.invites enable row level security;
drop policy if exists coach_all on public.invites;
create policy coach_all on public.invites for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.invites from anon;

-- Роль поточного користувача: coach / parent / athlete
create or replace function public.my_role()
returns text language sql stable security definer set search_path = public as $$
  select case when public.is_coach() then 'coach'
    else (select role from public.members where email = lower(auth.jwt() ->> 'email')) end;
$$;

-- Спортсмен (або тренер)
create or replace function public.is_athlete_member()
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_coach() or exists (select 1 from public.members
    where email = lower(auth.jwt() ->> 'email') and role = 'athlete');
$$;

-- Чи це група одного з «моїх» спортсменів
create or replace function public.is_my_group(g text, s text)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.member_athletes ma
    join public.athletes a on a.id = ma.athlete_id
    where ma.email = lower(auth.jwt() ->> 'email')
      and (g is null or a.group_name = g)
      and (s is null or a.section is null or a.section = s));
$$;

-- Вступ за посиланням: створює учасника і привʼязує до спортсмена
create or replace function public.claim_invite(p_code text, p_name text)
returns text language plpgsql security definer set search_path = public as $$
declare
  inv public.invites;
  em text := lower(auth.jwt() ->> 'email');
  aname text;
begin
  if em is null then raise exception 'not_signed_in'; end if;
  select * into inv from public.invites where code = upper(trim(p_code)) for update;
  if not found then raise exception 'invite_not_found'; end if;
  select full_name into aname from public.athletes where id = inv.athlete_id;
  if exists (select 1 from public.member_athletes where email = em and athlete_id = inv.athlete_id) then
    return aname;
  end if;
  if inv.expires_at < now() or inv.uses_left <= 0 then raise exception 'invite_expired'; end if;
  insert into public.members (email, full_name, role)
    values (em, coalesce(nullif(trim(p_name), ''), em), inv.role)
    on conflict (email) do nothing;
  insert into public.member_athletes (email, athlete_id) values (em, inv.athlete_id)
    on conflict do nothing;
  update public.invites set uses_left = uses_left - 1 where code = inv.code;
  return aname;
end $$;
revoke execute on function public.claim_invite(text, text) from anon;

-- Розклад: лише своєї групи (тренер бачить усе через coach_all)
drop policy if exists member_read on public.schedule;
create policy member_read on public.schedule for select to authenticated
  using (public.is_my_group(group_name, section));

-- Завдання на тренування: лише спортсмени своєї групи
drop policy if exists member_read on public.training_plans;
create policy member_read on public.training_plans for select to authenticated
  using (public.is_athlete_member() and public.is_my_group(group_name, null));

-- Відео й матеріали: лише спортсмени
drop policy if exists member_read on public.materials;
create policy member_read on public.materials for select to authenticated
  using (public.is_athlete_member());

-- Чат: лише спортсмени й тренер
drop policy if exists chat_read on public.chat_messages;
drop policy if exists chat_write on public.chat_messages;
create policy chat_read  on public.chat_messages for select to authenticated using (public.is_athlete_member());
create policy chat_write on public.chat_messages for insert to authenticated with check (public.is_athlete_member());

notify pgrst, 'reload schema';


-- =====================================================================
-- 13. Оголошення від тренера + сповіщення на телефон
create table if not exists public.announcements (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  title       text not null check (char_length(title) between 1 and 120),
  body        text check (char_length(body) <= 3000),
  audience    text not null default 'all' check (audience in ('all','parents','athletes')),
  section     text,     -- null = обидві секції
  group_name  text,     -- null = усі групи
  important   boolean not null default false
);
alter table public.announcements enable row level security;
drop policy if exists coach_all on public.announcements;
drop policy if exists member_read on public.announcements;
create policy coach_all on public.announcements for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
create policy member_read on public.announcements for select to authenticated
  using (public.is_member()
    and (audience = 'all' or audience = public.my_role() || 's')
    and public.is_my_group(group_name, section));
revoke all on public.announcements from anon;

-- Підписки на сповіщення (кожен пристрій — окремий рядок)
create table if not exists public.push_subscriptions (
  endpoint    text primary key,
  email       text not null default lower(auth.jwt() ->> 'email'),
  sub         jsonb not null,
  created_at  timestamptz not null default now()
);
alter table public.push_subscriptions enable row level security;
drop policy if exists own_all on public.push_subscriptions;
create policy own_all on public.push_subscriptions for all to authenticated
  using (email = lower(auth.jwt() ->> 'email'))
  with check (email = lower(auth.jwt() ->> 'email'));
revoke all on public.push_subscriptions from anon;

-- Кому надсилати (викликає лише серверна функція notify)
create or replace function public.push_targets(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (endpoint text, sub jsonb)
language sql stable security definer set search_path = public as $$
  with coaches_all as (
    select email from public.coaches
    union select email from public.members where role = 'coach'
  ),
  linked as (
    select m.email, m.role, a.section, a.group_name
    from public.members m
    join public.member_athletes ma on ma.email = m.email
    join public.athletes a on a.id = ma.athlete_id
    where m.role in ('parent','athlete')
  ),
  who as (
    select email from linked where p_kind = 'announcement'
      and (p_audience = 'all' or role || 's' = p_audience)
      and (p_group is null or group_name = p_group)
      and (p_section is null or section is null or section = p_section)
    union select email from linked where p_kind = 'event'
    union select email from linked where p_kind = 'plan' and role = 'athlete'
      and (p_group is null or group_name = p_group)
    union select email from linked where p_kind = 'chat' and role = 'athlete'
    union select email from coaches_all where p_kind in ('chat','joined')
  )
  select s.endpoint, s.sub from public.push_subscriptions s
  join who on who.email = s.email
  where s.email is distinct from lower(p_exclude);
$$;
revoke execute on function public.push_targets(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.push_targets(text,text,text,text,text) to service_role;

notify pgrst, 'reload schema';


-- =====================================================================
-- Запити на доступ за одним спільним посиланням
create table if not exists public.join_requests (
  id          bigint generated always as identity primary key,
  email       text not null,
  full_name   text not null,
  role        text not null check (role in ('parent','athlete')),
  child_name  text not null,
  child_birth text,
  athlete_id  text,
  created_at  timestamptz not null default now()
);
alter table public.join_requests enable row level security;
drop policy if exists coach_all on public.join_requests;
create policy coach_all on public.join_requests for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
drop policy if exists own_read on public.join_requests;
create policy own_read on public.join_requests for select to authenticated
  using (email = lower(auth.jwt() ->> 'email'));
revoke all on public.join_requests from anon;

-- Імʼя без зайвих пробілів, апострофів і великих літер
create or replace function public.ft_norm(t text) returns text language sql immutable as $$
  select lower(regexp_replace(translate(trim(coalesce(t, '')), '’ʼ''', ''), '[[:space:]]+', ' ', 'g'));
$$;

-- Надіслати запит: шукає дитину за прізвищем та імʼям (у будь-якому порядку)
create or replace function public.request_join(p_name text, p_role text, p_child text, p_birth text)
returns text language plpgsql security definer set search_path = public as $$
declare
  em  text := lower(auth.jwt() ->> 'email');
  n   text := public.ft_norm(p_child);
  rev text;
  ids text[];
begin
  if em is null then raise exception 'not_signed_in'; end if;
  if p_role not in ('parent','athlete') then raise exception 'bad_role'; end if;
  if length(n) < 3 or length(n) > 80 or length(coalesce(p_name, '')) > 60 then raise exception 'bad_input'; end if;
  if (select count(*) from public.join_requests where email = em) >= 5 then raise exception 'too_many'; end if;
  rev := split_part(n, ' ', 2) || ' ' || split_part(n, ' ', 1);
  select array_agg(a.id::text) into ids from public.athletes a
   where public.ft_norm(a.full_name) in (n, rev)
     and (nullif(p_birth, '') is null or a.birth_date is null or a.birth_date::text = p_birth);
  delete from public.join_requests where email = em and public.ft_norm(child_name) = n;
  insert into public.join_requests (email, full_name, role, child_name, child_birth, athlete_id)
  values (em, coalesce(nullif(trim(p_name), ''), em), p_role, trim(p_child), nullif(p_birth, ''),
          case when cardinality(ids) = 1 then ids[1] end);
  return 'ok';
end $$;
revoke execute on function public.request_join(text, text, text, text) from public, anon;
grant execute on function public.request_join(text, text, text, text) to authenticated;

notify pgrst, 'reload schema';


-- =====================================================================
-- Фото від батьків і спортсменів (лише для своєї дитини)
alter table public.athletes add column if not exists photo text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('athlete-photos', 'athlete-photos', false, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists "coach athlete photos" on storage.objects;
create policy "coach athlete photos" on storage.objects for all to authenticated
  using (bucket_id = 'athlete-photos' and public.is_coach())
  with check (bucket_id = 'athlete-photos' and public.is_coach());
drop policy if exists "member athlete photos read" on storage.objects;
create policy "member athlete photos read" on storage.objects for select to authenticated
  using (bucket_id = 'athlete-photos' and public.is_my_athlete((storage.foldername(name))[1]));
drop policy if exists "member athlete photos add" on storage.objects;
create policy "member athlete photos add" on storage.objects for insert to authenticated
  with check (bucket_id = 'athlete-photos' and public.is_my_athlete((storage.foldername(name))[1]));
drop policy if exists "member athlete photos delete" on storage.objects;
create policy "member athlete photos delete" on storage.objects for delete to authenticated
  using (bucket_id = 'athlete-photos' and public.is_my_athlete((storage.foldername(name))[1]));

-- Записати шлях до фото у картку (повертає старий шлях, щоб прибрати старий файл)
create or replace function public.set_my_athlete_photo(p_athlete text, p_path text)
returns text language plpgsql security definer set search_path = public as $$
declare old text;
begin
  if not (public.is_coach() or public.is_my_athlete(p_athlete)) then raise exception 'not_mine'; end if;
  if p_path is not null and p_path not like p_athlete || '/%' then raise exception 'bad_path'; end if;
  select photo into old from public.athletes where id::text = p_athlete;
  update public.athletes set photo = p_path where id::text = p_athlete;
  return old;
end $$;
revoke execute on function public.set_my_athlete_photo(text, text) from public, anon;
grant execute on function public.set_my_athlete_photo(text, text) to authenticated;

notify pgrst, 'reload schema';


-- =====================================================================
-- Сповіщення тренеру про новий запит на доступ
create or replace function public.has_join_request()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.join_requests
    where email = lower(auth.jwt() ->> 'email') and created_at > now() - interval '10 minutes');
$$;
revoke execute on function public.has_join_request() from public, anon;
grant execute on function public.has_join_request() to authenticated;

-- Кому надсилати (викликає лише серверна функція notify)
create or replace function public.push_targets(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (endpoint text, sub jsonb)
language sql stable security definer set search_path = public as $$
  with coaches_all as (
    select email from public.coaches
    union select email from public.members where role = 'coach'
  ),
  linked as (
    select m.email, m.role, a.section, a.group_name
    from public.members m
    join public.member_athletes ma on ma.email = m.email
    join public.athletes a on a.id = ma.athlete_id
    where m.role in ('parent','athlete')
  ),
  who as (
    select email from linked where p_kind = 'announcement'
      and (p_audience = 'all' or role || 's' = p_audience)
      and (p_group is null or group_name = p_group)
      and (p_section is null or section is null or section = p_section)
    union select email from linked where p_kind = 'event'
    union select email from linked where p_kind = 'plan' and role = 'athlete'
      and (p_group is null or group_name = p_group)
    union select email from linked where p_kind = 'chat' and role = 'athlete'
    union select email from coaches_all where p_kind in ('chat','joined','request')
  )
  select s.endpoint, s.sub from public.push_subscriptions s
  join who on who.email = s.email
  where s.email is distinct from lower(p_exclude);
$$;
revoke execute on function public.push_targets(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.push_targets(text,text,text,text,text) to service_role;

notify pgrst, 'reload schema';


-- ===================================================================== (повна версія сповіщень)
-- Оголошення від тренера + сповіщення на телефон
create table if not exists public.announcements (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  title       text not null check (char_length(title) between 1 and 120),
  body        text check (char_length(body) <= 3000),
  audience    text not null default 'all' check (audience in ('all','parents','athletes')),
  section     text,     -- null = обидві секції
  group_name  text,     -- null = усі групи
  important   boolean not null default false
);
alter table public.announcements enable row level security;
drop policy if exists coach_all on public.announcements;
drop policy if exists member_read on public.announcements;
create policy coach_all on public.announcements for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
create policy member_read on public.announcements for select to authenticated
  using (public.is_member()
    and (audience = 'all' or audience = public.my_role() || 's')
    and public.is_my_group(group_name, section));
revoke all on public.announcements from anon;

-- Підписки на сповіщення (кожен пристрій — окремий рядок)
create table if not exists public.push_subscriptions (
  endpoint    text primary key,
  email       text not null default lower(auth.jwt() ->> 'email'),
  sub         jsonb not null,
  created_at  timestamptz not null default now()
);
alter table public.push_subscriptions enable row level security;
drop policy if exists own_all on public.push_subscriptions;
create policy own_all on public.push_subscriptions for all to authenticated
  using (email = lower(auth.jwt() ->> 'email'))
  with check (email = lower(auth.jwt() ->> 'email'));
revoke all on public.push_subscriptions from anon;

-- Кому надсилати (викликає лише серверна функція notify)
create or replace function public.push_targets(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (endpoint text, sub jsonb)
language sql stable security definer set search_path = public as $$
  with coaches_all as (
    select email from public.coaches
    union select email from public.members where role = 'coach'
  ),
  linked as (
    select m.email, m.role, a.section, a.group_name
    from public.members m
    join public.member_athletes ma on ma.email = m.email
    join public.athletes a on a.id = ma.athlete_id
    where m.role in ('parent','athlete')
  ),
  who as (
    select email from linked where p_kind = 'announcement'
      and (p_audience = 'all' or role || 's' = p_audience)
      and (p_group is null or group_name = p_group)
      and (p_section is null or section is null or section = p_section)
    union select email from linked where p_kind = 'event'
    union select email from linked where p_kind = 'plan' and role = 'athlete'
      and (p_group is null or group_name = p_group)
    union select email from linked where p_kind = 'chat' and role = 'athlete'
    union select email from coaches_all where p_kind in ('chat','joined','request')
  )
  select s.endpoint, s.sub from public.push_subscriptions s
  join who on who.email = s.email
  where s.email is distinct from lower(p_exclude);
$$;
revoke execute on function public.push_targets(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.push_targets(text,text,text,text,text) to service_role;

-- Сповіщення тренеру про новий запит на доступ
create or replace function public.has_join_request()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.join_requests
    where email = lower(auth.jwt() ->> 'email') and created_at > now() - interval '10 minutes');
$$;
revoke execute on function public.has_join_request() from public, anon;
grant execute on function public.has_join_request() to authenticated;

notify pgrst, 'reload schema';


-- =====================================================================
-- Керування командою: секції, групи, пояси, тексти, хто що бачить
create table if not exists public.team_settings (
  key        text primary key,
  value      jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.team_settings enable row level security;
drop policy if exists all_read on public.team_settings;
create policy all_read on public.team_settings for select to anon, authenticated using (true);
drop policy if exists coach_all on public.team_settings;
create policy coach_all on public.team_settings for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
grant select on public.team_settings to anon, authenticated;

-- Чи бачить поточний користувач розділ (тренер — усе)
create or replace function public.can_see(p_part text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.is_coach() or coalesce(
    (select (value -> 'access' -> public.my_role() ->> p_part)::boolean
       from public.team_settings where key = 'team'),
    public.my_role() = 'athlete', false);
$$;
revoke execute on function public.can_see(text) from public, anon;
grant execute on function public.can_see(text) to authenticated;

-- Завдання, відео й чат — за перемикачами «Хто що бачить»
drop policy if exists member_read on public.training_plans;
create policy member_read on public.training_plans for select to authenticated
  using (public.can_see('plans') and public.is_my_group(group_name, null));
drop policy if exists member_read on public.materials;
create policy member_read on public.materials for select to authenticated
  using (public.can_see('links'));
drop policy if exists chat_read on public.chat_messages;
drop policy if exists chat_write on public.chat_messages;
create policy chat_read  on public.chat_messages for select to authenticated using (public.can_see('chat'));
create policy chat_write on public.chat_messages for insert to authenticated with check (public.can_see('chat'));

notify pgrst, 'reload schema';


-- =====================================================================
-- Telegram-бот: сповіщення батькам, спортсменам і тренеру в Telegram
-- Підключені чати (один акаунт може мати кілька телефонів — мама й тато)
create table if not exists public.telegram_links (
  chat_id     bigint primary key,
  email       text not null,
  tg_name     text,
  created_at  timestamptz not null default now()
);
alter table public.telegram_links enable row level security;
drop policy if exists own_read on public.telegram_links;
drop policy if exists own_delete on public.telegram_links;
create policy own_read on public.telegram_links for select to authenticated
  using (email = lower(auth.jwt() ->> 'email'));
create policy own_delete on public.telegram_links for delete to authenticated
  using (email = lower(auth.jwt() ->> 'email'));
revoke all on public.telegram_links from anon;
grant select, delete on public.telegram_links to authenticated;

-- Одноразові коди для кнопки «Підключити Telegram»
create table if not exists public.telegram_codes (
  code        text primary key,
  email       text not null,
  created_at  timestamptz not null default now()
);
alter table public.telegram_codes enable row level security;
revoke all on public.telegram_codes from anon, authenticated;

create or replace function public.telegram_link_code()
returns text language plpgsql volatile security definer set search_path = public as $$
declare
  me text := lower(auth.jwt() ->> 'email');
  c  text := replace(gen_random_uuid()::text, '-', '');
begin
  if me is null or not (public.is_coach() or public.is_member()) then
    raise exception 'not_member';
  end if;
  delete from public.telegram_codes where email = me or created_at < now() - interval '1 day';
  insert into public.telegram_codes (code, email) values (c, me);
  return c;
end $$;
revoke execute on function public.telegram_link_code() from public, anon;
grant execute on function public.telegram_link_code() to authenticated;

-- Кому надсилати: спільний список email для push і Telegram
create or replace function public.notify_emails(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (email text)
language sql stable security definer set search_path = public as $$
  with coaches_all as (
    select email from public.coaches
    union select email from public.members where role = 'coach'
  ),
  linked as (
    select m.email, m.role, a.section, a.group_name
    from public.members m
    join public.member_athletes ma on ma.email = m.email
    join public.athletes a on a.id = ma.athlete_id
    where m.role in ('parent','athlete')
  ),
  who as (
    select email from linked where p_kind = 'announcement'
      and (p_audience = 'all' or role || 's' = p_audience)
      and (p_group is null or group_name = p_group)
      and (p_section is null or section is null or section = p_section)
    union select email from linked where p_kind = 'event'
    union select email from linked where p_kind = 'plan' and role = 'athlete'
      and (p_group is null or group_name = p_group)
    union select email from linked where p_kind = 'chat' and role = 'athlete'
    union select email from coaches_all where p_kind in ('chat','joined','request')
  )
  select distinct lower(email) from who where lower(email) is distinct from lower(p_exclude);
$$;
revoke execute on function public.notify_emails(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.notify_emails(text,text,text,text,text) to service_role;

create or replace function public.push_targets(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (endpoint text, sub jsonb)
language sql stable security definer set search_path = public as $$
  select s.endpoint, s.sub from public.push_subscriptions s
  where lower(s.email) in (select email from public.notify_emails(p_kind, p_audience, p_section, p_group, p_exclude));
$$;
revoke execute on function public.push_targets(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.push_targets(text,text,text,text,text) to service_role;

create or replace function public.telegram_targets(p_kind text, p_audience text, p_section text, p_group text, p_exclude text)
returns table (chat_id bigint)
language sql stable security definer set search_path = public as $$
  select t.chat_id from public.telegram_links t
  where lower(t.email) in (select email from public.notify_emails(p_kind, p_audience, p_section, p_group, p_exclude));
$$;
revoke execute on function public.telegram_targets(text,text,text,text,text) from public, anon, authenticated;
grant execute on function public.telegram_targets(text,text,text,text,text) to service_role;

notify pgrst, 'reload schema';


-- =====================================================================
-- Заяви-анкети від батьків (сторінка zayava.html, онлайн-підпис)
-- Батьки лише надсилають заяву без входу; читати й змінювати заяви може тільки тренер.
create table if not exists public.applications (
  id          bigint generated always as identity primary key,
  created_at  timestamptz not null default now(),
  child_name  text not null,
  section     text,
  group_name  text,
  signer_name text not null,
  data        jsonb not null,
  consents    jsonb not null,
  signature   text not null,
  status      text not null default 'new' check (status in ('new','accepted','archived')),
  athlete_id  text
);
alter table public.applications enable row level security;
drop policy if exists coach_all on public.applications;
create policy coach_all on public.applications for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
revoke all on public.applications from anon;

-- Надіслати заяву (доступно без входу, лише додати — не читати)
create or replace function public.submit_application(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare
  d   jsonb := coalesce(p -> 'data', '{}'::jsonb);
  c   jsonb := coalesce(p -> 'consents', '{}'::jsonb);
  sig text  := coalesce(p ->> 'signature', '');
  nm  text  := trim(coalesce(d ->> 'surname', '') || ' ' || coalesce(d ->> 'name', ''));
  who text  := trim(coalesce(p ->> 'signer_name', ''));
  new_id bigint;
begin
  if length(nm) < 3 or length(nm) > 80 or length(who) < 3 or length(who) > 100 then raise exception 'bad_input'; end if;
  if length(d::text) > 12000 then raise exception 'too_long'; end if;
  if sig not like 'data:image/png;base64,%' or length(sig) > 300000 then raise exception 'bad_signature'; end if;
  if coalesce((c ->> 'health')::boolean, false) is not true
     or coalesce((c ->> 'rules')::boolean, false) is not true
     or coalesce((c ->> 'data')::boolean, false) is not true then raise exception 'no_consent'; end if;
  if (select count(*) from public.applications where created_at > now() - interval '10 minutes') >= 30 then
    raise exception 'too_many';
  end if;
  insert into public.applications (child_name, section, group_name, signer_name, data, consents, signature)
  values (nm, nullif(d ->> 'section', ''), nullif(d ->> 'group', ''), who, d,
          c || jsonb_build_object('signed_at', now()), sig)
  returning id into new_id;
  return new_id;
end $$;
revoke execute on function public.submit_application(jsonb) from public;
grant execute on function public.submit_application(jsonb) to anon, authenticated;

notify pgrst, 'reload schema';


-- =====================================================================
-- Харчування (БЖВ): дані для калькулятора. Бачить і змінює тренер і сам спортсмен (роль «спортсмен»).
create table if not exists public.nutrition (
  athlete_id   uuid primary key references public.athletes(id) on delete cascade,
  sex          text check (sex in ('m','f')),
  height_cm    numeric(5,1) check (height_cm between 90 and 230),
  weight_kg    numeric(5,1) check (weight_kg between 15 and 200),
  sessions     integer not null default 3 check (sessions between 0 and 14),
  load         text not null default 'moderate' check (load in ('light','moderate','hard')),
  updated_at   timestamptz not null default now()
);
alter table public.nutrition enable row level security;
drop policy if exists coach_all on public.nutrition;
drop policy if exists athlete_own on public.nutrition;
create policy coach_all on public.nutrition for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
create policy athlete_own on public.nutrition for all to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text))
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text));
revoke all on public.nutrition from anon;
grant select, insert, update, delete on public.nutrition to authenticated;
notify pgrst, 'reload schema';


-- =====================================================================
-- Рецепти команди: спортсмени пропонують, тренер схвалює
create table if not exists public.recipes (
  id           bigint generated always as identity primary key,
  title        text not null check (length(title) between 2 and 80),
  tag          text not null default 'Перекус',
  ingredients  text not null check (length(ingredients) <= 1500),
  how          text check (length(how) <= 1500),
  p            numeric(6,1) not null default 0,
  f            numeric(6,1) not null default 0,
  c            numeric(6,1) not null default 0,
  author_name  text,
  status       text not null default 'pending' check (status in ('pending','approved')),
  created_by   text not null default lower(auth.jwt() ->> 'email'),
  created_at   timestamptz not null default now()
);
alter table public.recipes enable row level security;
drop policy if exists coach_all on public.recipes;
drop policy if exists member_read on public.recipes;
drop policy if exists athlete_suggest on public.recipes;
drop policy if exists athlete_own_delete on public.recipes;
create policy coach_all on public.recipes for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
create policy member_read on public.recipes for select to authenticated
  using (public.is_member() and (status = 'approved' or created_by = lower(auth.jwt() ->> 'email')));
create policy athlete_suggest on public.recipes for insert to authenticated
  with check (public.my_role() = 'athlete' and status = 'pending' and created_by = lower(auth.jwt() ->> 'email'));
create policy athlete_own_delete on public.recipes for delete to authenticated
  using (status = 'pending' and created_by = lower(auth.jwt() ->> 'email'));
revoke all on public.recipes from anon;
grant select, insert, update, delete on public.recipes to authenticated;
notify pgrst, 'reload schema';


-- =====================================================================
-- Готовність (ранкова відмітка старшої групи) — пробна версія /beta/
create table if not exists public.readiness (
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  date        date not null default (now() at time zone 'Europe/Kyiv')::date,
  sleep_h     numeric(4,2) not null check (sleep_h between 0 and 16),
  feel        integer not null check (feel between 1 and 5),
  sore        integer not null check (sore between 1 and 5),
  score       integer not null check (score between 0 and 100),
  created_at  timestamptz not null default now(),
  primary key (athlete_id, date)
);
alter table public.readiness enable row level security;
drop policy if exists coach_all on public.readiness;
drop policy if exists athlete_own on public.readiness;
create policy coach_all on public.readiness for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_own on public.readiness for all to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text))
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text));
revoke all on public.readiness from anon;
grant select, insert, update, delete on public.readiness to authenticated;
notify pgrst, 'reload schema';


-- =====================================================================
-- Нагадування спортсменам старшої групи (Telegram). Функція: supabase/functions/reminders (Verify JWT вимкнено).
-- Таблиці reminder_log, private_keys; функція reminder_targets(date); щогодинний запуск через pg_cron:
--   select cron.schedule('ft-reminders', '0 * * * *', $c$ select net.http_post(
--     url := 'https://<проєкт>.supabase.co/functions/v1/reminders',
--     headers := jsonb_build_object('Content-Type','application/json','x-cron-key',(select v from public.private_keys where k='cron')),
--     body := '{}'::jsonb, timeout_milliseconds := 30000); $c$);
-- Налаштування: team_settings key 'reminders' (вмикає тренер у застосунку).


-- =====================================================================
-- Відновлення мʼязів: що болить у ранковій відмітці + відео вправ від тренера
alter table public.readiness add column if not exists sore_zone text check (sore_zone in ('upper', 'lower', 'all'));
create table if not exists public.recovery_videos (
  id          uuid primary key default gen_random_uuid(),
  zone        text not null check (zone in ('upper', 'lower')),
  title       text not null,
  url         text not null,
  note        text,
  sort        integer not null default 1,
  created_at  timestamptz not null default now()
);
alter table public.recovery_videos enable row level security;
drop policy if exists coach_all on public.recovery_videos;
drop policy if exists athlete_read on public.recovery_videos;
create policy coach_all on public.recovery_videos for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_read on public.recovery_videos for select to authenticated using (public.is_athlete_member());
revoke all on public.recovery_videos from anon;
grant select, insert, update, delete on public.recovery_videos to authenticated;
-- Кілька відео в одній вправі (url лишається = перше посилання, для сумісності)
alter table public.recovery_videos add column if not exists urls text[] not null default '{}';
update public.recovery_videos set urls = array[url] where cardinality(urls) = 0 and url is not null;
create table if not exists public.recovery_plans (
  zone        text primary key check (zone in ('upper', 'lower')),
  text        text not null default '',
  updated_at  timestamptz not null default now()
);
alter table public.recovery_plans enable row level security;
drop policy if exists coach_all on public.recovery_plans;
drop policy if exists athlete_read on public.recovery_plans;
create policy coach_all on public.recovery_plans for all to authenticated using (public.is_coach()) with check (public.is_coach());
create policy athlete_read on public.recovery_plans for select to authenticated using (public.is_athlete_member());
revoke all on public.recovery_plans from anon;
grant select, insert, update, delete on public.recovery_plans to authenticated;
notify pgrst, 'reload schema';


-- =====================================================================
-- Перегляди завдань на тренування (бачить лише сенсей)
create table if not exists public.plan_views (
  plan_id    bigint not null references public.training_plans(id) on delete cascade,
  email      text   not null,
  viewed_at  timestamptz not null default now(),
  primary key (plan_id, email)
);
alter table public.plan_views enable row level security;
drop policy if exists coach_read on public.plan_views;
create policy coach_read on public.plan_views for select to authenticated using (public.is_coach());
revoke all on public.plan_views from anon;

-- спортсмен відкрив розділ «Завдання» — позначаємо показані завдання як переглянуті
create or replace function public.mark_plans_viewed(ids bigint[])
returns void language sql security definer set search_path = public as $$
  insert into public.plan_views (plan_id, email)
  select p.id, lower(auth.jwt() ->> 'email')
  from public.training_plans p
  where p.id = any(ids)
    and not public.is_coach()
    and exists (select 1 from public.members m where m.email = lower(auth.jwt() ->> 'email') and m.role = 'athlete')
    and public.is_my_group(p.group_name, null)
  on conflict do nothing;
$$;
revoke all on function public.mark_plans_viewed(bigint[]) from anon, public;
grant execute on function public.mark_plans_viewed(bigint[]) to authenticated;

-- для сенсея: хто переглянув кожне завдання і скільки спортсменів мали б його бачити
create or replace function public.plan_views_stats()
returns table (plan_id bigint, total int, viewers jsonb)
language sql stable security definer set search_path = public as $$
  select p.id,
    (select count(distinct m.email)::int from public.members m
       join public.member_athletes ma on ma.email = m.email
       join public.athletes a on a.id = ma.athlete_id
      where m.role = 'athlete' and a.active is not false
        and (p.group_name is null or a.group_name = p.group_name)),
    coalesce((select jsonb_agg(jsonb_build_object('name', coalesce(m.full_name, v.email), 'at', v.viewed_at) order by v.viewed_at)
       from public.plan_views v left join public.members m on m.email = v.email
      where v.plan_id = p.id), '[]'::jsonb)
  from public.training_plans p
  where public.is_coach();
$$;
revoke all on function public.plan_views_stats() from anon, public;
grant execute on function public.plan_views_stats() to authenticated;
notify pgrst, 'reload schema';

-- ===== Особисті повідомлення від сенсея одному спортсмену (і/або його батькам) =====
create table if not exists public.coach_messages (
  id          bigint generated always as identity primary key,
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  body        text not null check (length(btrim(body)) between 1 and 2000),
  to_athlete  boolean not null default true,
  to_parents  boolean not null default false,
  tg_sent     int not null default 0,
  created_at  timestamptz not null default now(),
  read_at     timestamptz
);
create index if not exists coach_messages_athlete on public.coach_messages (athlete_id, created_at desc);
alter table public.coach_messages enable row level security;
drop policy if exists coach_all on public.coach_messages;
drop policy if exists recipient_read on public.coach_messages;
create policy coach_all on public.coach_messages for all to authenticated
  using (public.is_coach()) with check (public.is_coach());
-- отримувач бачить лише повідомлення своєму спортсмену і лише адресовані його ролі
create policy recipient_read on public.coach_messages for select to authenticated using (
  exists (select 1 from public.member_athletes ma join public.members m on m.email = ma.email
           where ma.email = lower(auth.jwt() ->> 'email') and ma.athlete_id = coach_messages.athlete_id
             and ((m.role = 'athlete' and coach_messages.to_athlete) or (m.role = 'parent' and coach_messages.to_parents))));
revoke all on public.coach_messages from anon;
grant select, insert, update, delete on public.coach_messages to authenticated;

-- отримувач відкрив повідомлення — сенсей бачить «прочитано»
create or replace function public.mark_coach_messages_read(ids bigint[])
returns void language sql security definer set search_path = public as $$
  update public.coach_messages c set read_at = now()
  where c.id = any(ids) and c.read_at is null and not public.is_coach()
    and exists (select 1 from public.member_athletes ma join public.members m on m.email = ma.email
                 where ma.email = lower(auth.jwt() ->> 'email') and ma.athlete_id = c.athlete_id
                   and ((m.role = 'athlete' and c.to_athlete) or (m.role = 'parent' and c.to_parents)));
$$;
revoke all on function public.mark_coach_messages_read(bigint[]) from anon, public;
grant execute on function public.mark_coach_messages_read(bigint[]) to authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- Кілька посилань у матеріалі «Відео та посилання» (url лишається = перше посилання)
alter table public.materials add column if not exists urls text[] not null default '{}';
update public.materials set urls = array[url] where cardinality(urls) = 0 and url is not null and url <> '';
notify pgrst, 'reload schema';

-- =====================================================================
-- Особиста бібліотека сенсея (розминка тощо): бачить і змінює ТІЛЬКИ тренер
create table if not exists public.coach_library (
  key         text primary key,
  data        jsonb not null,
  updated_at  timestamptz not null default now()
);
alter table public.coach_library enable row level security;
drop policy if exists coach_all on public.coach_library;
create policy coach_all on public.coach_library for all to authenticated using (public.is_coach()) with check (public.is_coach());
revoke all on public.coach_library from anon;
grant select, insert, update, delete on public.coach_library to authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- Нагороди спортсменів (минулі й нові). Спортсмен (будь-якої групи) вносить свої (status = 'pending'),
-- сенсей підтверджує (status = 'ok'); бали рахуються в застосунку лише з підтверджених.
create table if not exists public.awards (
  id          uuid primary key default gen_random_uuid(),
  athlete_id  uuid not null references public.athletes(id) on delete cascade,
  level       text not null check (level in ('first_step','region','ua_champ','ua_cup','intl','euro_cup','euro_champ','world_cup')),
  title       text not null check (char_length(title) between 1 and 120),
  date        date,
  city        text check (char_length(city) <= 80),
  weight_cat  text check (char_length(weight_cat) <= 40),
  wins        int not null default 0 check (wins between 0 and 50),
  losses      int not null default 0 check (losses between 0 and 50),
  place       text not null check (place in ('1','2','3','4','5','u')),
  status      text not null default 'pending' check (status in ('pending','ok')),
  created_by  text default lower(auth.jwt() ->> 'email'),
  created_at  timestamptz not null default now()
);
create index if not exists awards_athlete_idx on public.awards(athlete_id);
alter table public.awards enable row level security;
drop policy if exists coach_all on public.awards;
create policy coach_all on public.awards for all to authenticated using (public.is_coach()) with check (public.is_coach());
drop policy if exists own_read on public.awards;
create policy own_read on public.awards for select to authenticated using (public.is_my_athlete(athlete_id::text));
drop policy if exists athlete_insert on public.awards;
create policy athlete_insert on public.awards for insert to authenticated with check (
  public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text) and status = 'pending');
drop policy if exists athlete_update on public.awards;
create policy athlete_update on public.awards for update to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text) and status = 'pending')
  with check (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text) and status = 'pending');
drop policy if exists athlete_delete on public.awards;
create policy athlete_delete on public.awards for delete to authenticated
  using (public.my_role() = 'athlete' and public.is_my_athlete(athlete_id::text) and status = 'pending');
revoke all on public.awards from anon;
grant select, insert, update, delete on public.awards to authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- Челендж: сенсей теж учасник (його записи — is_coach = true, без athlete_id); у заліку рядок «Сенсей»
alter table public.challenge_entries alter column athlete_id drop not null;
alter table public.challenge_entries add column if not exists is_coach boolean not null default false;
alter table public.challenge_entries drop constraint if exists challenge_entries_who_check;
alter table public.challenge_entries add constraint challenge_entries_who_check check (is_coach or athlete_id is not null);
create or replace function public.challenge_ranking(p_challenge bigint)
returns table(id uuid, full_name text, section text, group_name text, total integer, rk integer)
language sql stable security definer set search_path = public as $$
  with t as (
    select a.id, a.full_name, a.section, a.group_name, sum(e.amount)::int as total
    from challenge_entries e join athletes a on a.id = e.athlete_id
    where e.challenge_id = p_challenge and not e.is_coach
    group by a.id, a.full_name, a.section, a.group_name
    union all
    select null::uuid, 'Сенсей', null, 'сенсей', sum(e.amount)::int
    from challenge_entries e where e.challenge_id = p_challenge and e.is_coach
    having count(*) > 0
  )
  select t.id, t.full_name, t.section, t.group_name, t.total, (rank() over (order by t.total desc))::int
  from t where public.is_coach() or public.is_member()
  order by t.total desc, t.full_name;
$$;
notify pgrst, 'reload schema';

-- =====================================================================
-- Челендж: спортсмени самі вносять додаткові повторення (поза тренуваннями) і видаляють лише свої записи
drop policy if exists athlete_insert on public.challenge_entries;
create policy athlete_insert on public.challenge_entries for insert to authenticated with check (
  public.my_role() = 'athlete' and not is_coach and athlete_id is not null
  and public.is_my_athlete(athlete_id::text) and email = lower(auth.jwt() ->> 'email'));
drop policy if exists athlete_delete on public.challenge_entries;
create policy athlete_delete on public.challenge_entries for delete to authenticated using (
  public.my_role() = 'athlete' and not is_coach and public.is_my_athlete(athlete_id::text) and email = lower(auth.jwt() ->> 'email'));
notify pgrst, 'reload schema';

-- Рейтинг за нагородами: бачать усі учасники (лише підтверджені нагороди; без дат, міст і назв турнірів)
create or replace function public.team_awards()
returns table (id text, athlete_id text, level text, place text, wins integer, full_name text, section text, group_name text, belt text)
language sql stable security definer set search_path = public as $$
  select w.id::text, w.athlete_id::text, w.level, w.place, w.wins, a.full_name, a.section, a.group_name, a.belt
  from public.awards w join public.athletes a on a.id = w.athlete_id
  where public.is_member() and w.status = 'ok';
$$;
revoke execute on function public.team_awards() from anon, public;
grant execute on function public.team_awards() to authenticated;
notify pgrst, 'reload schema';

-- =====================================================================
-- Логотипи змагань (публічне сховище, завантажує лише тренер)
-- =====================================================================
alter table public.events add column if not exists logo text;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('event-logos', 'event-logos', true, 1048576, array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
drop policy if exists "coach event logos" on storage.objects;
create policy "coach event logos" on storage.objects for all to authenticated
  using (bucket_id = 'event-logos' and public.is_coach())
  with check (bucket_id = 'event-logos' and public.is_coach());
notify pgrst, 'reload schema';

-- Кілька днів події: dates — усі дні, date — перший, date_end — останній (тригер сам упорядковує)
alter table public.events add column if not exists dates date[];
alter table public.events add column if not exists date_end date;
create or replace function public.events_norm_dates() returns trigger language plpgsql set search_path = public as $$
begin
  -- Стара версія застосунку змінює лише date — тоді подія стає одноденною на нову дату
  if tg_op = 'UPDATE' and new.dates is not distinct from old.dates and new.date is distinct from old.date then
    new.dates := array[new.date];
  end if;
  new.dates := (select array_agg(d order by d) from (select distinct unnest(coalesce(new.dates, '{}'::date[]) || new.date) d) s where d is not null);
  new.date := new.dates[1];
  new.date_end := new.dates[array_length(new.dates, 1)];
  return new;
end $$;
drop trigger if exists events_norm_dates on public.events;
create trigger events_norm_dates before insert or update on public.events for each row execute function public.events_norm_dates();
update public.events set dates = array[date] where dates is null;

-- Розклад змагань і «Важлива інформація» (v4.17)
alter table public.events add column if not exists program jsonb not null default '{}'::jsonb;
