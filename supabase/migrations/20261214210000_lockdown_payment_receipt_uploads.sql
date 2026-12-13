begin;

drop policy if exists "customers upload order payment receipts" on storage.objects;
drop function if exists public.can_upload_store_payment_receipt(uuid);
drop function if exists public.submit_store_payment_notice(uuid, text);
drop function if exists public.submit_store_payment_notice(uuid, text, text);

revoke all on function public.claim_store_payment_receipt_upload(uuid, text) from public, anon, authenticated;
revoke all on function public.release_store_payment_receipt_upload(uuid, text, uuid) from public, anon, authenticated;
revoke all on function public.submit_store_payment_notice(uuid, text, text, uuid) from public, anon, authenticated;
grant execute on function public.claim_store_payment_receipt_upload(uuid, text) to service_role;
grant execute on function public.release_store_payment_receipt_upload(uuid, text, uuid) to service_role;
grant execute on function public.submit_store_payment_notice(uuid, text, text, uuid) to service_role;

commit;
