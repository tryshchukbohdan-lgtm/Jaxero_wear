create table if not exists public.store_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null check (category in ('kicks', 'hood', 'jack', 'pant', 'tee', 'acc')),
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
  add column if not exists image_urls text[] not null default '{}';

update public.products
set image_urls = array[image_url]
where coalesce(cardinality(image_urls), 0) = 0 and image_url is not null;

create table if not exists public.store_settings (
  id text primary key check (id = 'main'),
  manager_telegram text not null default 'trboh9an',
  store_telegram text not null default 'https://t.me/+4taP5pQla_w2ZDY6',
  updated_at timestamptz not null default now()
);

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
  status text not null default 'new' check (status in ('new', 'confirmed', 'cancelled', 'completed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.orders
  add column if not exists region text not null default ''
  check (char_length(region) between 0 and 120);

create table if not exists public.order_telegram_links (
  order_id uuid primary key references public.orders(id) on delete cascade,
  link_token uuid not null unique,
  token_expires_at timestamptz not null,
  telegram_user_id bigint,
  telegram_chat_id bigint,
  linked_at timestamptz,
  created_at timestamptz not null default now(),
  check ((telegram_user_id is null) = (telegram_chat_id is null)),
  check ((telegram_user_id is null) = (linked_at is null))
);

alter table public.order_telegram_links enable row level security;
revoke all on public.order_telegram_links from public, anon, authenticated;
create index if not exists order_telegram_links_by_account
  on public.order_telegram_links (telegram_user_id, telegram_chat_id)
  where telegram_user_id is not null;

drop function if exists public.submit_store_order(text, text, text, text, text, text, jsonb, boolean);

create or replace function public.submit_store_order(
  p_customer_name text,
  p_phone text,
  p_region text,
  p_city text,
  p_delivery text,
  p_note text,
  p_items jsonb,
  p_consent boolean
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

  insert into public.orders (
    customer_name, phone, region, city, delivery_details, note, consented_at, items, subtotal
  ) values (
    btrim(p_customer_name), btrim(p_phone), btrim(p_region), btrim(p_city), btrim(p_delivery),
    btrim(coalesce(p_note, '')), now(), v_items, v_subtotal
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

revoke all on function public.submit_store_order(text, text, text, text, text, text, jsonb, boolean) from public;
grant execute on function public.submit_store_order(text, text, text, text, text, text, jsonb, boolean) to anon, authenticated;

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

create or replace function public.create_order_telegram_link(p_order_id uuid, p_phone text)
returns table (start_token uuid, expires_at timestamptz)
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
    return;
  end if;

  return query
  insert into public.order_telegram_links as current_link (
    order_id, link_token, token_expires_at
  )
  select o.id, gen_random_uuid(), now() + interval '24 hours'
  from public.orders as o
  where o.id = p_order_id
    and case
      when regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g') ~ '^0[0-9]{9}$'
        then '380' || substr(regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g'), 2)
      else regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g')
    end = v_phone
  on conflict (order_id) do update
  set link_token = gen_random_uuid(),
      token_expires_at = now() + interval '24 hours'
  where current_link.telegram_user_id is null
  returning current_link.link_token, current_link.token_expires_at;
end;
$$;

create or replace function public.claim_order_telegram_link(
  p_token uuid,
  p_telegram_user_id bigint,
  p_telegram_chat_id bigint
)
returns table (order_id uuid)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_link public.order_telegram_links%rowtype;
begin
  if p_telegram_user_id is null or p_telegram_user_id <= 0
    or p_telegram_chat_id is null or p_telegram_chat_id <= 0 then
    return;
  end if;

  select * into v_link
  from public.order_telegram_links
  where link_token = p_token
  for update;
  if not found then
    return;
  end if;

  if v_link.telegram_user_id is not null then
    if v_link.telegram_user_id = p_telegram_user_id
      and v_link.telegram_chat_id = p_telegram_chat_id then
      return query select v_link.order_id;
    end if;
    return;
  end if;
  if v_link.token_expires_at <= now() then
    return;
  end if;

  update public.order_telegram_links
  set telegram_user_id = p_telegram_user_id,
      telegram_chat_id = p_telegram_chat_id,
      linked_at = now()
  where order_telegram_links.order_id = v_link.order_id
    and order_telegram_links.telegram_user_id is null;

  if found then
    return query select v_link.order_id;
  end if;
end;
$$;

create or replace function public.get_customer_telegram_orders(
  p_telegram_user_id bigint,
  p_telegram_chat_id bigint
)
returns table (id uuid, created_at timestamptz, status text, items jsonb, subtotal bigint)
language sql
stable
security definer
set search_path = ''
as $$
  select o.id, o.created_at, o.status, o.items, o.subtotal
  from public.orders as o
  join public.order_telegram_links as l on l.order_id = o.id
  where l.telegram_user_id = p_telegram_user_id
    and l.telegram_chat_id = p_telegram_chat_id
  order by o.created_at desc
  limit 10;
$$;

revoke all on function public.create_order_telegram_link(uuid, text) from public;
revoke all on function public.create_order_telegram_link(uuid, text) from anon, authenticated;
grant execute on function public.create_order_telegram_link(uuid, text) to anon, authenticated;

revoke all on function public.claim_order_telegram_link(uuid, bigint, bigint) from public, anon, authenticated;
grant execute on function public.claim_order_telegram_link(uuid, bigint, bigint) to service_role;

revoke all on function public.get_customer_telegram_orders(bigint, bigint) from public, anon, authenticated;
grant execute on function public.get_customer_telegram_orders(bigint, bigint) to service_role;

drop policy if exists "admins update orders" on public.orders;
create policy "admins update orders"
on public.orders for update
to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

create extension if not exists pg_net with schema extensions;

create or replace function public.notify_admin_of_new_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_project_url text;
  v_webhook_secret text;
begin
  select decrypted_secret into v_project_url
  from vault.decrypted_secrets
  where name = 'order_webhook_url';

  select decrypted_secret into v_webhook_secret
  from vault.decrypted_secrets
  where name = 'order_webhook_secret';

  if v_project_url is null or v_webhook_secret is null then
    raise warning 'Order Telegram notification is not configured in Supabase Vault';
    return new;
  end if;

  perform net.http_post(
    url := rtrim(v_project_url, '/') || '/functions/v1/notify-order',
    body := jsonb_build_object(
      'type', 'INSERT',
      'table', 'orders',
      'schema', 'public',
      'record', to_jsonb(new),
      'old_record', null
    ),
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-order-webhook-secret', v_webhook_secret
    ),
    timeout_milliseconds := 5000
  );
  return new;
end;
$$;

drop trigger if exists orders_notify_admin on public.orders;
create trigger orders_notify_admin
after insert on public.orders
for each row execute function public.notify_admin_of_new_order();
