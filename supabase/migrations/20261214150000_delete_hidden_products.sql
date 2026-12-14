begin;

delete from public.products
where hidden = true;

commit;
