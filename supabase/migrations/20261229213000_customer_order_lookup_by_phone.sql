alter table public.orders
  add column if not exists tracking_number text;

create table if not exists public.order_lookup_attempts (
  key text primary key,
  window_started_at timestamptz not null default now(),
  attempt_count integer not null default 0 check (attempt_count >= 0)
);

revoke all on public.order_lookup_attempts from anon, authenticated, public;

drop policy if exists "customers read orders by verified phone" on public.orders;

drop function if exists public.lookup_store_order(uuid, text);

create or replace function public.lookup_store_order(p_order_id uuid, p_phone text)
returns table (
  id uuid,
  created_at timestamptz,
  status text,
  items jsonb,
  subtotal bigint,
  tracking_number text
)
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g');
  v_headers jsonb;
  v_ip text;
  v_key text;
  v_attempt_count integer;
begin
  if v_phone ~ '^0[0-9]{9}$' then
    v_phone := '380' || substr(v_phone, 2);
  elsif v_phone ~ '^380[0-9]{9}$' then
    null;
  else
    raise exception using errcode = '22023', message = 'Invalid phone number';
  end if;

  begin
    v_headers := nullif(current_setting('request.headers', true), '')::jsonb;
  exception when others then
    v_headers := '{}'::jsonb;
  end;
  v_ip := btrim(split_part(coalesce(v_headers->>'x-forwarded-for', ''), ',', 1));
  v_key := md5(coalesce(nullif(v_ip, ''), 'unknown') || ':' || v_phone);

  insert into public.order_lookup_attempts as attempts(key, window_started_at, attempt_count)
  values (v_key, now(), 1)
  on conflict (key) do update
  set window_started_at = case
      when attempts.window_started_at <= now() - interval '15 minutes' then now()
      else attempts.window_started_at
    end,
    attempt_count = case
      when attempts.window_started_at <= now() - interval '15 minutes' then 1
      else attempts.attempt_count + 1
    end
  returning attempt_count into v_attempt_count;

  if v_attempt_count > 10 then
    raise exception using errcode = '429P01', message = 'Too many order lookup attempts';
  end if;

  return query
  select
    o.id,
    o.created_at,
    o.status,
    o.items,
    o.subtotal,
    o.tracking_number
  from public.orders as o
  where case
      when regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g') ~ '^0[0-9]{9}$'
        then '380' || substr(regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g'), 2)
      else regexp_replace(coalesce(o.phone, ''), '[^0-9]', '', 'g')
    end = v_phone
    and (p_order_id is null or o.id = p_order_id)
  order by o.created_at desc;
end;
$$;

revoke all on function public.lookup_store_order(uuid, text) from public;
revoke all on function public.lookup_store_order(uuid, text) from anon, authenticated;
grant execute on function public.lookup_store_order(uuid, text) to anon, authenticated;
