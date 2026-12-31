-- Оплата на рахунок ФОП: реквізити, сума для кожного спортсмена, дані для батьків.
-- Таблиці читає і змінює лише сенсей. Батьки отримують дані тільки про своїх дітей через pay_info().
create table if not exists public.pay_requisites (
  id         boolean primary key default true check (id),
  name       text not null default '',
  iban       text not null default '' check (iban = '' or iban ~ '^UA[0-9]{27}$'),
  code       text not null default '' check (code = '' or code ~ '^[0-9]{8,10}$'),
  purpose    text not null default 'За тренування, {місяць}, {дитина}',
  updated_at timestamptz not null default now()
);
create table if not exists public.pay_fees (
  athlete_id uuid primary key references public.athletes(id) on delete cascade,
  amount     numeric not null check (amount > 0 and amount < 100000),
  updated_at timestamptz not null default now()
);
alter table public.pay_requisites enable row level security;
alter table public.pay_fees enable row level security;
drop policy if exists coach_all on public.pay_requisites;
create policy coach_all on public.pay_requisites for all to authenticated using (public.is_coach()) with check (public.is_coach());
drop policy if exists coach_all on public.pay_fees;
create policy coach_all on public.pay_fees for all to authenticated using (public.is_coach()) with check (public.is_coach());
revoke all on public.pay_requisites, public.pay_fees from anon;
grant select, insert, update, delete on public.pay_requisites, public.pay_fees to authenticated;

create or replace function public.pay_info()
returns json language sql stable security definer set search_path = public as $$
  select case when public.my_role() is distinct from 'parent' then null else (
    select json_build_object('name', r.name, 'iban', r.iban, 'code', r.code, 'purpose', r.purpose,
      'kids', (select coalesce(json_agg(json_build_object('id', a.id, 'name', a.full_name, 'amount', f.amount,
          'paid', (select coalesce(json_agg(to_char(p.month, 'YYYY-MM')), '[]'::json) from public.payments p
                    where p.athlete_id = a.id and p.month >= date_trunc('month', now() at time zone 'Europe/Kyiv')::date)) order by a.full_name), '[]'::json)
        from public.athletes a left join public.pay_fees f on f.athlete_id = a.id
        where public.is_my_athlete(a.id::text) and a.archived_at is null and a.active is distinct from false))
    from public.pay_requisites r where r.iban <> '' and r.code <> '' and r.name <> '') end;
$$;
revoke all on function public.pay_info() from public, anon;
grant execute on function public.pay_info() to authenticated;
notify pgrst, 'reload schema';
