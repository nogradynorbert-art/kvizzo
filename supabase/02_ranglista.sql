-- Kvizzo: nyilvános ranglista-profilok (minden regisztrált játékos egy sora)
create table if not exists public.profiles (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  username   text not null check (char_length(username) between 3 and 12),
  rating     integer not null default 1000,
  total_xp   integer not null default 0,
  pub        jsonb not null default '{}'::jsonb check (pg_column_size(pub) < 20000),
  updated_at timestamptz not null default now()
);
create unique index if not exists profiles_username_egyedi on public.profiles (lower(username));
create index if not exists profiles_rating_idx on public.profiles (rating desc);

alter table public.profiles enable row level security;

drop policy if exists "ranglista olvasasa" on public.profiles;
drop policy if exists "sajat profil letrehozasa" on public.profiles;
drop policy if exists "sajat profil modositasa" on public.profiles;
create policy "ranglista olvasasa"       on public.profiles for select to anon, authenticated using (true);
create policy "sajat profil letrehozasa" on public.profiles for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "sajat profil modositasa"  on public.profiles for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);

grant select on public.profiles to anon, authenticated;
grant insert, update on public.profiles to authenticated;
