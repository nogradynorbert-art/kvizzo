-- Kvizzo: játékmentések tárolása fiókonként (egyszer kell lefuttatni a Supabase SQL Editorban)
create table if not exists public.saves (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  nickname   text,
  data       jsonb not null check (pg_column_size(data) < 1000000),
  updated_at timestamptz not null default now()
);

alter table public.saves enable row level security;

drop policy if exists "sajat mentes olvasasa" on public.saves;
drop policy if exists "sajat mentes letrehozasa" on public.saves;
drop policy if exists "sajat mentes modositasa" on public.saves;
create policy "sajat mentes olvasasa"    on public.saves for select to authenticated using ((select auth.uid()) = user_id);
create policy "sajat mentes letrehozasa" on public.saves for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "sajat mentes modositasa"  on public.saves for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

grant select, insert, update on public.saves to authenticated;

-- Fiók törlése a játékból: csak a saját fiókját törölheti bárki
create or replace function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
begin
  delete from auth.users where id = (select auth.uid());
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
