alter table public.products
  add column if not exists brand text;

alter table public.products
  add column if not exists season text not null default 'all-season';

alter table public.products
  add column if not exists stock_quantity integer not null default 1
  check (stock_quantity between 0 and 9999);

alter table public.products
  add column if not exists available boolean not null default true;
alter table public.products
  add column if not exists is_popular boolean not null default false;

alter table public.products
  drop constraint if exists products_category_check;

alter table public.products
  add constraint products_category_check
  check (category in (
    'kicks', 'outerwear', 'hood', 'cardigan', 'jack', 'coat',
    'trench', 'puffer', 'vest', 'windbreaker', 'pant', 'shorts',
    'tee', 'belt', 'hat', 'glove', 'acc', 'drops'
  ));

update public.products
set available = (stock_quantity > 0)
where stock_quantity = 0 and available = true;
