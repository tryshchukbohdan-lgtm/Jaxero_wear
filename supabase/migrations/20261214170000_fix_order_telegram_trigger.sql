begin;

create extension if not exists pg_net;

create or replace function public.notify_admin_of_new_order()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_settings public.store_settings%rowtype;
  v_items text := '';
  v_item jsonb;
  v_message text;
  v_payment text;
begin
  select * into v_settings
  from public.store_settings
  where id = 'main';

  if v_settings.bot_token is null or btrim(v_settings.bot_token) = ''
     or v_settings.admin_chat_id is null or btrim(v_settings.admin_chat_id) = '' then
    return new;
  end if;

  for v_item in select * from jsonb_array_elements(coalesce(new.items, '[]'::jsonb))
  loop
    v_items := v_items ||
      case when v_items = '' then '' else e'\n' end ||
      coalesce(v_item->>'name', 'Товар') ||
      ' — ' || coalesce(v_item->>'quantity', '1') ||
      ' x ' || coalesce(v_item->>'unit_price', '0') || ' грн';
  end loop;

  v_payment := case
    when new.payment_method = 'cod'
      then 'Накладений платіж (передоплата 150 грн)'
    else 'Переказ на картку / IBAN Банку Альянс'
  end;

  v_message :=
    '🆕 Нове замовлення #' || substr(new.id::text, 1, 8) || E'\n\n' ||
    'Клієнт: ' || new.customer_name || E'\n' ||
    'Телефон: ' || new.phone || E'\n' ||
    'Місто: ' || new.city || E'\n' ||
    'Доставка: ' || new.delivery_details || E'\n\n' ||
    'Оплата: ' || v_payment || E'\n\n' ||
    'Товари:' || E'\n' || v_items || E'\n\n' ||
    'Разом: ' || new.subtotal::text || ' грн';

  begin
    perform net.http_post(
      url := 'https://api.telegram.org/bot' || v_settings.bot_token || '/sendMessage',
      headers := jsonb_build_object('Content-Type', 'application/json'),
      body := jsonb_build_object(
        'chat_id', v_settings.admin_chat_id,
        'text', v_message,
        'parse_mode', 'HTML',
        'disable_web_page_preview', true
      ),
      timeout_milliseconds := 5000
    );
  exception when others then
    raise notice 'Failed to send Telegram order notification: %', SQLERRM;
  end;

  return new;
end;
$$;

drop trigger if exists orders_notify_admin on public.orders;
create trigger orders_notify_admin
after insert on public.orders
for each row
execute function public.notify_admin_of_new_order();

grant execute on function public.notify_admin_of_new_order() to service_role;

commit;
