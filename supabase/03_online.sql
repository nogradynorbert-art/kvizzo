-- Kvizzo: utolsó online időpont a profilokhoz
alter table public.profiles add column if not exists last_seen timestamptz default now();
