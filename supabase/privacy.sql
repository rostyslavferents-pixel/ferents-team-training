-- Згода батьків на обробку персональних даних (вікно «Оновлені умови обробки даних» у додатку)
create table if not exists public.privacy_consents (
  email text not null,
  version text not null,
  accepted_at timestamptz not null default now(),
  texts jsonb,
  primary key (email, version)
);
alter table public.privacy_consents enable row level security;
revoke all on public.privacy_consents from anon;
grant select on public.privacy_consents to authenticated;
create policy "own or coach read" on public.privacy_consents for select to authenticated
  using (lower(email) = lower(auth.jwt() ->> 'email') or public.is_coach());

create or replace function public.accept_privacy(p_version text, p_texts jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare e text := lower(auth.jwt() ->> 'email');
begin
  if e is null or e = '' then raise exception 'not_signed_in'; end if;
  if length(p_version) > 40 or length(coalesce(p_texts::text,'')) > 8000 then raise exception 'bad_input'; end if;
  insert into public.privacy_consents(email, version, texts) values (e, p_version, p_texts)
  on conflict (email, version) do nothing;
end $$;
revoke execute on function public.accept_privacy(text, jsonb) from public, anon;
grant execute on function public.accept_privacy(text, jsonb) to authenticated;
