create table if not exists public.store_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null check (category in ('kicks', 'hood', 'cardigan', 'jack', 'pant', 'shorts', 'tee', 'belt', 'hat', 'glove', 'acc')),
  kind text not null check (kind in ('orig', 'rep')),
  price integer not null check (price > 0),
  discount smallint not null default 0 check (discount between 0 and 90),
  sizes text[] not null default '{}',
  description text not null default '',
  image_url text,
  image_urls text[] not null default '{}',
  is_new boolean not null default false,
  hidden boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.products
  drop constraint if exists products_category_check;

alter table public.products
  add constraint products_category_check
  check (category in ('kicks', 'hood', 'cardigan', 'jack', 'pant', 'shorts', 'tee', 'belt', 'hat', 'glove', 'acc'));

update public.products set category = 'belt' where category = 'acc' and name ~* '(ремін|belt)';
update public.products set category = 'hat' where category = 'acc' and name ~* '(шапк|beanie|hat)';
update public.products set category = 'glove' where category = 'acc' and name ~* '(рукавич|glove)';

alter table public.products
  add column if not exists image_urls text[] not null default '{}';

update public.products
set image_urls = array[image_url]
where coalesce(cardinality(image_urls), 0) = 0 and image_url is not null;

create table if not exists public.store_settings (
  id text primary key check (id = 'main'),
  manager_telegram text not null default 'trboh9an',
  store_telegram text not null default 'https://t.me/+4taP5pQla_w2ZDY6',
  bank_transfer_recipient text not null default '',
  bank_transfer_iban text not null default '',
  bank_transfer_card text not null default '',
  site_theme text not null default 'dark',
  theme_effects jsonb not null default '{"snow":false,"santa":false,"pumpkin":false,"motion":true,"intensity":45}'::jsonb,
  bot_token text,
  admin_chat_id text,
  updated_at timestamptz not null default now()
);

alter table public.store_settings
  add column if not exists bank_transfer_recipient text not null default '',
  add column if not exists bank_transfer_iban text not null default '',
  add column if not exists bank_transfer_card text not null default '',
  add column if not exists site_theme text not null default 'dark',
  add column if not exists theme_effects jsonb not null default '{"snow":false,"santa":false,"pumpkin":false,"motion":true,"intensity":45}'::jsonb,
  add column if not exists bot_token text,
  add column if not exists admin_chat_id text;

alter table public.store_settings
  alter column theme_effects set default '{"snow":false,"santa":false,"pumpkin":false,"motion":true,"intensity":45}'::jsonb;

update public.store_settings
set theme_effects = jsonb_set(theme_effects, '{pumpkin}', to_jsonb(site_theme = 'halloween'), true)
where not (theme_effects ? 'pumpkin');

alter table public.store_settings
  drop constraint if exists store_settings_site_theme_check;

alter table public.store_settings
  add constraint store_settings_site_theme_check
  check (site_theme in ('dark', 'classic', 'light', 'new-year', 'christmas', 'winter-magic', 'cyber-night', 'promo-drop', 'halloween', 'valentines', 'easter', 'summer', 'autumn', 'ukrainian'));

alter table public.store_settings
  drop constraint if exists store_settings_theme_effects_check;

alter table public.store_settings
  add constraint store_settings_theme_effects_check check (
    jsonb_typeof(theme_effects) = 'object'
    and theme_effects ?& array['snow', 'santa', 'pumpkin', 'motion', 'intensity']
    and jsonb_typeof(theme_effects->'snow') = 'boolean'
    and jsonb_typeof(theme_effects->'santa') = 'boolean'
    and jsonb_typeof(theme_effects->'pumpkin') = 'boolean'
    and jsonb_typeof(theme_effects->'motion') = 'boolean'
    and jsonb_typeof(theme_effects->'intensity') = 'number'
    and (theme_effects->>'intensity')::numeric between 0 and 100
  );

do $$
begin
  if exists (
    select 1 from pg_publication
    where pubname = 'supabase_realtime' and not puballtables
  ) and not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'store_settings'
  ) then
    execute 'alter publication supabase_realtime add table public.store_settings';
  end if;
end;
$$;

create or replace function public.is_store_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.store_admins
    where user_id = (select auth.uid())
  );
$$;

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists products_set_updated_at on public.products;
create trigger products_set_updated_at
before update on public.products
for each row execute function public.set_updated_at();

drop trigger if exists store_settings_set_updated_at on public.store_settings;
create trigger store_settings_set_updated_at
before update on public.store_settings
for each row execute function public.set_updated_at();

alter table public.store_admins enable row level security;
alter table public.products enable row level security;
alter table public.store_settings enable row level security;

revoke all on public.store_admins from anon, authenticated;
grant select on public.store_admins to authenticated;

revoke all on public.products from anon, authenticated;
grant select on public.products to anon, authenticated;
grant insert, update, delete on public.products to authenticated;

revoke all on public.store_settings from anon, authenticated;
grant select on public.store_settings to anon, authenticated;
grant insert, update on public.store_settings to authenticated;

revoke all on function public.is_store_admin() from public;
grant execute on function public.is_store_admin() to anon, authenticated;

drop policy if exists "admins can read own membership" on public.store_admins;
create policy "admins can read own membership"
on public.store_admins for select
to authenticated
using (user_id = (select auth.uid()));

drop policy if exists "public reads visible products and admins read all" on public.products;
create policy "public reads visible products and admins read all"
on public.products for select
to anon, authenticated
using (not hidden or (select public.is_store_admin()));

drop policy if exists "admins insert products" on public.products;
create policy "admins insert products"
on public.products for insert
to authenticated
with check ((select public.is_store_admin()));

drop policy if exists "admins update products" on public.products;
create policy "admins update products"
on public.products for update
to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

drop policy if exists "admins delete products" on public.products;
create policy "admins delete products"
on public.products for delete
to authenticated
using ((select public.is_store_admin()));

drop policy if exists "public reads store settings" on public.store_settings;
create policy "public reads store settings"
on public.store_settings for select
to anon, authenticated
using (true);

drop policy if exists "admins insert store settings" on public.store_settings;
create policy "admins insert store settings"
on public.store_settings for insert
to authenticated
with check ((select public.is_store_admin()));

drop policy if exists "admins update store settings" on public.store_settings;
create policy "admins update store settings"
on public.store_settings for update
to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

insert into public.store_settings (id, manager_telegram, store_telegram)
values ('main', 'trboh9an', 'https://t.me/+4taP5pQla_w2ZDY6')
on conflict (id) do update
set store_telegram = excluded.store_telegram
where public.store_settings.store_telegram in (
  'https://t.me/trboh9an',
  'https://t.me/+Qbi4S80QQuI2ZWNi'
);

insert into public.products (
  id, name, category, kind, price, discount, sizes, description, is_new, hidden
) values
  ('00000000-0000-4000-8000-000000000006', 'Raf Simons Antei', 'kicks', 'rep', 4200, 15, array['40','41','42','43','44','45'], 'Топ-репліка. Розмірну сітку та фото з різних ракурсів надішле менеджер.', true, false),
  ('00000000-0000-4000-8000-000000000005', 'Off-White Out Of Office', 'kicks', 'orig', 15800, 0, array['41','42','43','44'], 'Оригінал із Poizon. Перед відправкою надсилаємо фото й підтвердження перевірки.', false, false),
  ('00000000-0000-4000-8000-000000000004', 'Худі оверсайз, чорне', 'hood', 'rep', 1900, 20, array['S','M','L','XL'], 'Щільний футер з начосом, вільний крій.', false, false),
  ('00000000-0000-4000-8000-000000000003', 'Карго-штани, графіт', 'pant', 'rep', 1600, 0, array['S','M','L','XL'], 'Ріпстоп, великі кишені, манжети на шнурі.', false, false),
  ('00000000-0000-4000-8000-000000000002', 'Футболка boxy, чорна', 'tee', 'rep', 700, 10, array['S','M','L','XL'], 'Бавовна 260 г/м², укорочений крій.', false, false),
  ('00000000-0000-4000-8000-000000000001', 'Сумка через плече', 'acc', 'rep', 950, 0, '{}', 'Нейлон, водовідштовхувальна тканина, регульований ремінь.', false, false)
on conflict (id) do nothing;

insert into storage.buckets (id, name, public)
values ('product-images', 'product-images', true)
on conflict (id) do update set public = true;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'payment-receipts',
  'payment-receipts',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'application/pdf']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "store admins upload product images" on storage.objects;
create policy "store admins upload product images"
on storage.objects for insert
to authenticated
with check (bucket_id = 'product-images' and (select public.is_store_admin()));

drop policy if exists "store admins update product images" on storage.objects;
create policy "store admins update product images"
on storage.objects for update
to authenticated
using (bucket_id = 'product-images' and (select public.is_store_admin()))
with check (bucket_id = 'product-images' and (select public.is_store_admin()));

drop policy if exists "store admins delete product images" on storage.objects;
create policy "store admins delete product images"
on storage.objects for delete
to authenticated
using (bucket_id = 'product-images' and (select public.is_store_admin()));

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  customer_name text not null check (char_length(customer_name) between 2 and 100),
  phone text not null check (char_length(phone) between 7 and 24),
  region text not null default '' check (char_length(region) between 0 and 120),
  city text not null check (char_length(city) between 2 and 120),
  delivery_details text not null check (char_length(delivery_details) between 2 and 180),
  note text not null default '' check (char_length(note) <= 1000),
  consented_at timestamptz not null default now(),
  items jsonb not null check (jsonb_typeof(items) = 'array'),
  subtotal bigint not null check (subtotal >= 0),
  payment_method text not null default 'bank_transfer'
    check (payment_method in ('bank_transfer', 'cod')),
  payment_notice_at timestamptz,
  payment_receipt_path text,
  payment_receipt_upload_started_at timestamptz,
  payment_receipt_upload_token uuid,
  status text not null default 'new' check (status in ('new', 'confirmed', 'cancelled', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.orders
  add column if not exists region text not null default ''
  check (char_length(region) between 0 and 120);

alter table public.orders
  add column if not exists payment_method text not null default 'bank_transfer'
    check (payment_method in ('bank_transfer', 'cod')),
  add column if not exists payment_notice_at timestamptz,
  add column if not exists payment_receipt_path text,
  add column if not exists payment_receipt_upload_started_at timestamptz,
  add column if not exists payment_receipt_upload_token uuid;

drop function if exists public.submit_store_order(text, text, text, text, text, text, jsonb, boolean);

create or replace function public.submit_store_order(
  p_customer_name text,
  p_phone text,
  p_region text,
  p_city text,
  p_delivery text,
  p_note text,
  p_items jsonb,
  p_consent boolean,
  p_payment_method text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_item jsonb;
  v_product public.products%rowtype;
  v_product_id uuid;
  v_size text;
  v_quantity integer;
  v_unit_price bigint;
  v_items jsonb := '[]'::jsonb;
  v_subtotal bigint := 0;
  v_order_id uuid;
begin
  if p_customer_name is null or char_length(btrim(p_customer_name)) not between 2 and 100 then
    raise exception using errcode = '22023', message = 'Invalid customer name';
  end if;
  if p_phone is null or p_phone !~ '^[+0-9() -]+$'
    or char_length(regexp_replace(p_phone, '[^0-9]', '', 'g')) not between 9 and 15 then
    raise exception using errcode = '22023', message = 'Invalid phone number';
  end if;
  if p_region is null or char_length(btrim(p_region)) not between 2 and 120 then
    raise exception using errcode = '22023', message = 'Invalid region';
  end if;
  if p_city is null or char_length(btrim(p_city)) not between 2 and 120 then
    raise exception using errcode = '22023', message = 'Invalid city';
  end if;
  if p_delivery is null or char_length(btrim(p_delivery)) not between 2 and 180 then
    raise exception using errcode = '22023', message = 'Invalid delivery details';
  end if;
  if char_length(coalesce(p_note, '')) > 1000 then
    raise exception using errcode = '22023', message = 'Order note is too long';
  end if;
  if p_consent is distinct from true then
    raise exception using errcode = '22023', message = 'Personal data consent is required';
  end if;
  if p_payment_method is null or p_payment_method not in ('bank_transfer', 'cod') then
    raise exception using errcode = '22023', message = 'Invalid payment method';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception using errcode = '22023', message = 'Invalid order items';
  end if;
  if jsonb_array_length(p_items) < 1 or jsonb_array_length(p_items) > 20 then
    raise exception using errcode = '22023', message = 'Invalid number of order items';
  end if;

  for v_item in
    select value from jsonb_array_elements(p_items) as item_rows(value)
  loop
    if jsonb_typeof(v_item) <> 'object'
      or coalesce(v_item->>'product_id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception using errcode = '22023', message = 'Invalid product in order';
    end if;
    if coalesce(v_item->>'quantity', '') !~ '^(1[0-9]|20|[1-9])$' then
      raise exception using errcode = '22023', message = 'Invalid product quantity';
    end if;

    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::integer;
    v_size := nullif(btrim(v_item->>'size'), '');

    select * into v_product
    from public.products
    where id = v_product_id and not hidden
    for share;
    if not found then
      raise exception using errcode = '22023', message = 'A product is no longer available';
    end if;
    if coalesce(array_length(v_product.sizes, 1), 0) > 0 then
      if v_size is null or not (v_size = any(v_product.sizes)) then
        raise exception using errcode = '22023', message = 'Invalid product size';
      end if;
    elsif v_size is not null then
      raise exception using errcode = '22023', message = 'This product has no size options';
    end if;

    v_unit_price := round(v_product.price::numeric * (100 - v_product.discount) / 100)::bigint;
    v_subtotal := v_subtotal + v_unit_price * v_quantity;
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'product_id', v_product.id,
      'name', v_product.name,
      'kind', v_product.kind,
      'size', v_size,
      'quantity', v_quantity,
      'unit_price', v_unit_price,
      'discount', v_product.discount
    ));
  end loop;

  if p_payment_method = 'cod' and v_subtotal < 150 then
    raise exception using errcode = '22023', message = 'Cash-on-delivery orders require a subtotal of at least 150 UAH';
  end if;

  insert into public.orders (
    customer_name, phone, region, city, delivery_details, note, consented_at, items, subtotal, payment_method
  ) values (
    btrim(p_customer_name), btrim(p_phone), btrim(p_region), btrim(p_city), btrim(p_delivery),
    btrim(coalesce(p_note, '')), now(), v_items, v_subtotal, p_payment_method
  )
  returning id into v_order_id;

  return v_order_id;
end;
$$;

drop trigger if exists orders_set_updated_at on public.orders;
create trigger orders_set_updated_at
before update on public.orders
for each row execute function public.set_updated_at();

alter table public.orders enable row level security;
revoke all on public.orders from anon, authenticated;
grant select, update (status) on public.orders to authenticated;

revoke all on function public.submit_store_order(text, text, text, text, text, text, jsonb, boolean, text) from public;
grant execute on function public.submit_store_order(text, text, text, text, text, text, jsonb, boolean, text) to anon, authenticated;

drop policy if exists "admins read orders" on public.orders;
create policy "admins read orders"
on public.orders for select
to authenticated
using ((select public.is_store_admin()));

drop policy if exists "customers read orders by verified phone" on public.orders;

create or replace function public.lookup_store_order(p_order_id uuid, p_phone text)
returns table (id uuid, created_at timestamptz, status text, items jsonb, subtotal bigint)
language sql
stable
security definer
set search_path = ''
as $$
  with input_phone as (
    select regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g') as digits
  ),
  normalized_input as (
    select case
      when digits ~ '^0[0-9]{9}$' then '380' || substr(digits, 2)
      else digits
    end as digits
    from input_phone
  ),
  candidate as (
    select
      o.id,
      o.created_at,
      o.status,
      o.items,
      o.subtotal,
      regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g') as digits
    from public.orders as o
    where o.id = p_order_id
  ),
  normalized_candidate as (
    select
      c.id,
      c.created_at,
      c.status,
      c.items,
      c.subtotal,
      case
        when c.digits ~ '^0[0-9]{9}$' then '380' || substr(c.digits, 2)
        else c.digits
      end as digits
    from candidate as c
  )
  select c.id, c.created_at, c.status, c.items, c.subtotal
  from normalized_candidate as c
  cross join normalized_input as i
  where c.digits = i.digits
    and i.digits ~ '^[1-9][0-9]{7,14}$';
$$;

revoke all on function public.lookup_store_order(uuid, text) from public;
revoke all on function public.lookup_store_order(uuid, text) from anon, authenticated;
grant execute on function public.lookup_store_order(uuid, text) to anon, authenticated;

drop function if exists public.submit_store_payment_notice(uuid, text);
drop function if exists public.submit_store_payment_notice(uuid, text, text);

create or replace function public.claim_store_payment_receipt_upload(
  p_order_id uuid,
  p_phone text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_upload_token uuid;
begin
  if v_phone ~ '^0[0-9]{9}$' then
    v_phone := '380' || substr(v_phone, 2);
  end if;
  if v_phone !~ '^[1-9][0-9]{7,14}$' then
    raise exception using errcode = '22023', message = 'Invalid phone number';
  end if;

  update public.orders
  set payment_receipt_upload_started_at = now(),
      payment_receipt_upload_token = gen_random_uuid()
  where id = p_order_id
    and payment_method in ('bank_transfer', 'cod')
    and status <> 'cancelled'
    and payment_receipt_path is null
    and (
      payment_receipt_upload_started_at is null
      or payment_receipt_upload_started_at <= now() - interval '10 minutes'
    )
    and case
      when regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g') ~ '^0[0-9]{9}$'
        then '380' || substr(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 2)
      else regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g')
    end = v_phone
  returning payment_receipt_upload_token into v_upload_token;

  return v_upload_token;
end;
$$;

create or replace function public.release_store_payment_receipt_upload(
  p_order_id uuid,
  p_phone text,
  p_upload_token uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
begin
  if v_phone ~ '^0[0-9]{9}$' then
    v_phone := '380' || substr(v_phone, 2);
  end if;
  if v_phone !~ '^[1-9][0-9]{7,14}$' then
    return false;
  end if;

  update public.orders
  set payment_receipt_upload_started_at = null,
      payment_receipt_upload_token = null
  where id = p_order_id
    and payment_receipt_path is null
    and payment_receipt_upload_token = p_upload_token
    and case
      when regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g') ~ '^0[0-9]{9}$'
        then '380' || substr(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 2)
      else regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g')
    end = v_phone;

  return found;
end;
$$;

create or replace function public.submit_store_payment_notice(
  p_order_id uuid,
  p_phone text,
  p_receipt_path text,
  p_upload_token uuid
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
begin
  if v_phone ~ '^0[0-9]{9}$' then
    v_phone := '380' || substr(v_phone, 2);
  end if;
  if v_phone !~ '^[1-9][0-9]{7,14}$' then
    raise exception using errcode = '22023', message = 'Invalid phone number';
  end if;
  if p_order_id is null
    or p_upload_token is null
    or p_receipt_path is null
    or split_part(p_receipt_path, '/', 1) <> p_order_id::text
    or split_part(p_receipt_path, '/', 3) <> ''
    or split_part(p_receipt_path, '/', 2) !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp|pdf)$' then
    raise exception using errcode = '22023', message = 'Invalid payment receipt path';
  end if;
  if not exists (
    select 1 from storage.objects
    where bucket_id = 'payment-receipts' and name = p_receipt_path
  ) then
    raise exception using errcode = '22023', message = 'Payment receipt was not uploaded';
  end if;

  update public.orders
  set payment_notice_at = coalesce(payment_notice_at, now()),
      payment_receipt_path = p_receipt_path,
      payment_receipt_upload_started_at = null,
      payment_receipt_upload_token = null
  where id = p_order_id
    and payment_method in ('bank_transfer', 'cod')
    and status <> 'cancelled'
    and payment_receipt_path is null
    and payment_receipt_upload_token = p_upload_token
    and payment_receipt_upload_started_at > now() - interval '10 minutes'
    and case
      when regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g') ~ '^0[0-9]{9}$'
        then '380' || substr(regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g'), 2)
      else regexp_replace(coalesce(phone, ''), '[^0-9]', '', 'g')
    end = v_phone;

  if not found then
    raise exception using errcode = '22023', message = 'Order was not found or upload expired';
  end if;
  return true;
end;
$$;

revoke all on function public.claim_store_payment_receipt_upload(uuid, text) from public, anon, authenticated;
revoke all on function public.release_store_payment_receipt_upload(uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.submit_store_payment_notice(uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.claim_store_payment_receipt_upload(uuid, text) to service_role;
grant execute on function public.release_store_payment_receipt_upload(uuid, text, uuid) to service_role;
grant execute on function public.submit_store_payment_notice(uuid, text, text, uuid) to service_role;

drop policy if exists "customers upload order payment receipts" on storage.objects;
drop function if exists public.can_upload_store_payment_receipt(uuid);

drop policy if exists "store admins read payment receipts" on storage.objects;
create policy "store admins read payment receipts"
on storage.objects for select
to authenticated
using (bucket_id = 'payment-receipts' and (select public.is_store_admin()));

drop policy if exists "admins update orders" on public.orders;
create policy "admins update orders"
on public.orders for update
to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));
