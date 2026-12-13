-- Enable Telegram bot notifications for new orders
-- Run this in Supabase SQL Editor after updating schema.sql

begin;

-- 1. Enable pg_net extension for HTTP calls from database (required for trigger)
create extension if not exists pg_net;

-- 2. Add bot configuration fields to store_settings
alter table public.store_settings
  add column if not exists bot_token text,
  add column if not exists admin_chat_id text;

-- 3. Create function to send Telegram notification via Edge Function
create or replace function public.notify_admin_of_new_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settings public.store_settings%rowtype;
  v_payload jsonb;
begin
  -- Get bot settings
  select * into v_settings from public.store_settings where id = 'main';

  -- Exit if bot not configured
  if v_settings.bot_token is null or v_settings.bot_token = ''
     or v_settings.admin_chat_id is null or v_settings.admin_chat_id = '' then
    return new;
  end if;

  -- Prepare notification message
  v_payload := jsonb_build_object(
    'order_id', new.id,
    'customer_name', new.customer_name,
    'phone', new.phone,
    'city', new.city,
    'delivery_details', new.delivery_details,
    'items', new.items,
    'subtotal', new.subtotal,
    'payment_method', new.payment_method,
    'created_at', new.created_at
  );

  -- Call Edge Function via pg_net (async, non-blocking)
  -- Requires pg_net extension (enabled above)
  begin
    perform net.http_post(
      url := 'https://gbpqfgjmughkhfrrtuwk.supabase.co/functions/v1/send-order-notification',
      headers := jsonb_build_object(
        'Authorization', 'Bearer ' || current_setting('app.supabase.service_role_key', true),
        'Content-Type', 'application/json'
      ),
      body := v_payload,
      timeout_milliseconds := 5000
    );
  exception when others then
    -- Log error but don't fail the order creation
    raise notice 'Failed to send Telegram notification: %', SQLERRM;
  end;

  return new;
end;
$$;

-- 4. Create trigger on orders table
drop trigger if exists orders_notify_admin on public.orders;
create trigger orders_notify_admin
  after insert on public.orders
  for each row
  execute function public.notify_admin_of_new_order();

-- 5. Grant execute permission to service_role for Edge Function calls
grant execute on function public.notify_admin_of_new_order() to service_role;

commit;