-- Run once in the Supabase SQL editor. Back up first: this drops admin_pin and old policies.
begin;
alter table shops add column if not exists owner_id uuid references auth.users default auth.uid();
alter table shops drop column if exists admin_pin;
alter table orders alter column file_url drop not null;

do $$ declare p record; begin
  for p in select schemaname s, tablename t, policyname n from pg_policies
    where (schemaname='public' and tablename in ('shops','orders'))
       or (schemaname='storage' and tablename='objects'
           and concat(qual, with_check) like '%print-jobs%')
  loop execute format('drop policy %I on %I.%I', p.n, p.s, p.t); end loop;
end $$;

alter table shops enable row level security;
alter table orders enable row level security;

create policy shop_read on shops for select using (true);
create policy shop_add on shops for insert to authenticated with check (owner_id = auth.uid());
create policy shop_edit on shops for update to authenticated
  using (owner_id = auth.uid()) with check (owner_id = auth.uid());

create policy order_read on orders for select to authenticated
  using (shop_slug in (select slug from shops where owner_id = auth.uid()));
create policy order_edit on orders for update to authenticated
  using (shop_slug in (select slug from shops where owner_id = auth.uid()));

update storage.buckets set public = false, file_size_limit = 20971520,
  allowed_mime_types = array['application/pdf','image/jpeg','image/png','image/webp','image/heic']
  where id = 'print-jobs';

create policy job_upload on storage.objects for insert to anon, authenticated
  with check (bucket_id = 'print-jobs'
    and (storage.foldername(name))[1] in (select slug from public.shops));
create policy job_read on storage.objects for select to authenticated
  using (bucket_id = 'print-jobs' and (storage.foldername(name))[1] in
    (select slug from public.shops where owner_id = auth.uid()));
create policy job_delete on storage.objects for delete to authenticated
  using (bucket_id = 'print-jobs' and (storage.foldername(name))[1] in
    (select slug from public.shops where owner_id = auth.uid()));

-- Price and token are decided here, not in the customer's browser.
create or replace function place_order(p_slug text, p_file_name text, p_file_path text,
  p_pages int, p_copies int, p_color text, p_sides text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare s shops; n int; total numeric;
begin
  select * into s from shops where slug = p_slug;
  if not found then raise exception 'Shop not found'; end if;
  if p_pages is null or p_copies is null or p_pages not between 1 and 2000
     or p_copies not between 1 and 100
     or p_color is null or p_color not in ('bw','color')
     or p_sides is null or p_sides not in ('single','double')
  then raise exception 'Check pages and copies'; end if;
  if p_file_path is null or not starts_with(p_file_path, p_slug || '/')
  then raise exception 'Invalid file'; end if;

  total := p_copies * case when p_sides = 'single'
    then p_pages * case when p_color = 'bw' then s.bw_single else s.color_single end
    else ceil(p_pages / 2.0) * case when p_color = 'bw' then s.bw_double else s.color_double end
  end;

  perform pg_advisory_xact_lock(hashtext(p_slug));
  select count(*) + 101 into n from orders where shop_slug = p_slug
    and (created_at at time zone 'Asia/Kolkata')::date = (now() at time zone 'Asia/Kolkata')::date;

  insert into orders (token, shop_slug, file_name, file_path, pages, copies,
                      color_mode, sides, total_amount, status)
  values (n, p_slug, left(p_file_name, 200), p_file_path, p_pages, p_copies,
          p_color, p_sides, total, 'pending');
  return jsonb_build_object('token', n, 'total', total);
end $$;
grant execute on function place_order to anon, authenticated;
create unique index if not exists one_shop_per_owner on shops (owner_id);
commit;

-- After creating your owner account, claim your existing shop:
-- update shops set owner_id = (select id from auth.users where email = 'you@example.com')
--   where slug = 'your-shop-id';
