-- Run after supabase.sql. Safe to run over the earlier manage.sql.
begin;
create table if not exists admins (user_id uuid primary key references auth.users on delete cascade);
alter table admins enable row level security;

-- Remove approval and suspend controls.
drop trigger if exists guard_active on shops;
drop trigger if exists require_active_shop on orders;
drop policy if exists admin_edit on shops;
drop function if exists guard_active();
drop function if exists require_active_shop();
drop function if exists is_admin();
alter table shops drop column if exists active;

-- Totals only: no file names or files. Counts orders marked paid or done, by order date (India time).
create or replace function admin_shops() returns jsonb language plpgsql security definer
set search_path = public as $$
declare today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  if not exists (select 1 from admins where user_id = auth.uid()) then
    raise exception 'Not allowed';
  end if;
  return (select coalesce(jsonb_agg(x order by x.name), '[]') from (
    select s.name,
      count(o.d) filter (where o.d = today) as jobs_today,
      coalesce(sum(o.pages) filter (where o.d = today), 0) as pages_today,
      coalesce(sum(o.amount) filter (where o.d = today), 0) as earned_today,
      count(o.d) as jobs_month,
      coalesce(sum(o.pages), 0) as pages_month,
      coalesce(sum(o.amount), 0) as earned_month
    from shops s left join (
      select shop_slug, pages * copies as pages, total_amount as amount,
             (created_at at time zone 'Asia/Kolkata')::date as d
      from orders
      where status in ('paid','printed')
        and (created_at at time zone 'Asia/Kolkata') >= date_trunc('month', now() at time zone 'Asia/Kolkata')
    ) o on o.shop_slug = s.slug
    group by s.slug, s.name) x);
end $$;
commit;

-- Make yourself the admin (sign up first):
-- insert into admins select id from auth.users where email = 'you@example.com' on conflict do nothing;
