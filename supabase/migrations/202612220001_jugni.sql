create table public.jugni_libraries (
  owner uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  revision bigint not null default 1 check (revision > 0),
  library jsonb not null check (jsonb_typeof(library) = 'object')
);

alter table public.jugni_libraries enable row level security;
revoke all on public.jugni_libraries from anon, authenticated, public;
grant select, insert, update on public.jugni_libraries to authenticated;
create policy own_library on public.jugni_libraries
  for all to authenticated using ((select auth.uid()) = owner)
  with check ((select auth.uid()) = owner);
