# Резервні копії бази

## Що працює автоматично
- **Щоночі о ~03:15 (Київ)** у Supabase запускається задача `ft-daily-backup` (pg_cron).
  Вона зберігає повну копію всіх таблиць `public` + список акаунтів (без паролів)
  у приховану таблицю `backup.snapshots`. Ззовні (через додаток чи API) її не видно.
- Зберігаються: щоденні копії за **14 днів** + недільні копії за **12 тижнів**.
- **Кожні 2 дні** GitHub (`.github/workflows/keepalive.yml`) звертається до Supabase,
  щоб безкоштовний проєкт не «заснув». 1-го числа робиться маленький коміт,
  щоб GitHub не вимкнув розклад.

## Як переглянути копії
Supabase → SQL Editor:
```sql
select id, created_at, tables_count, rows_count from backup.snapshots order by id desc;
```

## Як відновити одну таблицю (приклад: attendance з копії №5)
```sql
begin;
delete from public.attendance;
insert into public.attendance
  select * from jsonb_populate_recordset(null::public.attendance,
    (select data->'attendance' from backup.snapshots where id = 5));
commit;
```
Найпростіше — попросити Claude зробити це через Supabase-конектор.

## Як зробити копію вручну
```sql
select backup.take_snapshot();
```
