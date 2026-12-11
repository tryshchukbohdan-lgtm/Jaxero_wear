begin;

drop trigger if exists orders_notify_admin on public.orders;
drop function if exists public.notify_admin_of_new_order();
drop function if exists public.create_order_telegram_link(uuid, text);
drop function if exists public.claim_order_telegram_link(uuid, bigint, bigint);
drop function if exists public.get_customer_telegram_orders(bigint, bigint);

do $$
begin
  if to_regclass('public.order_telegram_links') is not null then
    execute 'revoke all on table public.order_telegram_links from public, anon, authenticated';
  end if;
end;
$$;

commit;
