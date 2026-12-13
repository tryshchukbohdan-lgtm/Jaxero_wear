begin;

alter table public.orders
  add column if not exists payment_receipt_upload_started_at timestamptz,
  add column if not exists payment_receipt_upload_token uuid;

drop policy if exists "customers upload order payment receipts" on storage.objects;
drop function if exists public.can_upload_store_payment_receipt(uuid);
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

commit;
