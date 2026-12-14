begin;

create table if not exists public.site_stats (
  id smallint primary key default 1 check (id = 1),
  total_views bigint not null default 0 check (total_views >= 0)
);

insert into public.site_stats (id)
values (1)
on conflict (id) do nothing;

alter table public.site_stats enable row level security;

revoke all on public.site_stats from anon, authenticated, public;
grant select on public.site_stats to authenticated;

drop policy if exists "store admins read site stats" on public.site_stats;
create policy "store admins read site stats"
on public.site_stats for select
to authenticated
using ((select public.is_store_admin()));

create or replace function public.increment_site_view()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.site_stats
  set total_views = total_views + 1
  where id = 1;
end;
$$;

revoke all on function public.increment_site_view() from public, anon, authenticated;
grant execute on function public.increment_site_view() to anon, authenticated;

commit;
