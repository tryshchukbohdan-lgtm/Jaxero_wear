alter table public.products
  add column if not exists cover_processed_url text,
  add column if not exists cover_original_url text,
  add column if not exists remove_bg_enabled boolean not null default true;
