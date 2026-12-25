alter table public.products
  drop constraint if exists products_category_check;

alter table public.products
  add column if not exists sort_order integer not null default 0;

alter table public.store_settings
  add column if not exists catalog_default_sort text not null default 'new',
  add column if not exists show_empty_categories boolean not null default false;

alter table public.store_settings
  drop constraint if exists store_settings_catalog_default_sort_check;

alter table public.store_settings
  add constraint store_settings_catalog_default_sort_check
  check (catalog_default_sort in ('new', 'asc', 'desc', 'sale', 'popular', 'manual'));

create table if not exists public.product_categories (
  id text primary key default gen_random_uuid()::text,
  name text not null,
  slug text not null unique,
  parent_id text references public.product_categories(id) on delete restrict,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  show_in_filters boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint product_categories_name_not_empty check (length(btrim(name)) > 0),
  constraint product_categories_slug_not_empty check (length(btrim(slug)) > 0),
  constraint product_categories_not_own_parent check (parent_id is null or parent_id <> id)
);

create index if not exists product_categories_parent_sort_idx
  on public.product_categories(parent_id, sort_order, name);

insert into public.product_categories (id, name, slug, parent_id, sort_order)
values
  ('outerwear', 'Верхній одяг', 'outerwear', null, 10),
  ('jack', 'Куртки', 'jackets', 'outerwear', 11),
  ('coat', 'Пальта', 'coats', 'outerwear', 12),
  ('trench', 'Тренчі', 'trench-coats', 'outerwear', 13),
  ('puffer', 'Пуховики', 'puffer-jackets', 'outerwear', 14),
  ('vest', 'Жилети', 'vests', 'outerwear', 15),
  ('windbreaker', 'Вітрівки', 'windbreakers', 'outerwear', 16),
  ('hood', 'Худі та зіп-худі', 'hoodies', 'outerwear', 17),
  ('cardigan', 'Кардігани', 'cardigans', 'outerwear', 18),
  ('kicks', 'Взуття', 'footwear', null, 20),
  ('acc', 'Аксесуари', 'accessories', null, 30),
  ('belt', 'Ремені', 'belts', 'acc', 31),
  ('hat', 'Шапки', 'hats', 'acc', 32),
  ('glove', 'Рукавички', 'gloves', 'acc', 33),
  ('pant', 'Штани', 'pants', null, 40),
  ('shorts', 'Шорти', 'shorts', null, 41),
  ('tee', 'Футболки та тішки', 't-shirts', null, 42),
  ('drops', 'Дропи', 'drops', null, 50)
on conflict do nothing;

create or replace function public.set_product_category_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists product_categories_set_updated_at on public.product_categories;
create trigger product_categories_set_updated_at
before update on public.product_categories
for each row execute function public.set_product_category_updated_at();

alter table public.product_categories enable row level security;

revoke all on public.product_categories from anon, authenticated;
grant select on public.product_categories to anon, authenticated;
grant insert, update on public.product_categories to authenticated;

drop policy if exists "public reads active product categories" on public.product_categories;
drop policy if exists "public reads product categories for hierarchy" on public.product_categories;
create policy "public reads product categories for hierarchy"
on public.product_categories for select
to anon, authenticated
using (true);

drop policy if exists "store admins insert product categories" on public.product_categories;
create policy "store admins insert product categories"
on public.product_categories for insert
to authenticated
with check ((select public.is_store_admin()));

drop policy if exists "store admins update product categories" on public.product_categories;
create policy "store admins update product categories"
on public.product_categories for update
to authenticated
using ((select public.is_store_admin()))
with check ((select public.is_store_admin()));

create or replace function public.reorder_product_categories(category_ids text[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  requested_count integer := coalesce(cardinality(category_ids), 0);
  existing_count integer;
  requested_parent_id text;
begin
  if not coalesce(public.is_store_admin(), false) then
    raise exception 'Store administrator access is required';
  end if;

  if requested_count = 0 or requested_count > 200 then
    raise exception 'Invalid category order';
  end if;

  select count(*) into existing_count
  from public.product_categories
  where id = any(category_ids);

  if existing_count <> requested_count then
    raise exception 'Category order contains unknown or duplicate IDs';
  end if;

  select parent_id into requested_parent_id
  from public.product_categories
  where id = category_ids[1];

  if exists (
    select 1
    from public.product_categories
    where id = any(category_ids)
      and parent_id is distinct from requested_parent_id
  ) then
    raise exception 'Categories must share the same parent';
  end if;

  with ordered_categories as (
    select category_id, ordinal_position
    from unnest(category_ids) with ordinality as items(category_id, ordinal_position)
  )
  update public.product_categories as categories
  set sort_order = (ordered_categories.ordinal_position * 10)::integer
  from ordered_categories
  where categories.id = ordered_categories.category_id;
end;
$$;

revoke all on function public.reorder_product_categories(text[]) from public, anon;
grant execute on function public.reorder_product_categories(text[]) to authenticated;

do $$
begin
  if exists (
    select 1 from pg_publication
    where pubname = 'supabase_realtime' and not puballtables
  ) and not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'product_categories'
  ) then
    execute 'alter publication supabase_realtime add table public.product_categories';
  end if;
end;
$$;
