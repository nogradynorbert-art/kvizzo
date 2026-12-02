-- Kvizzo: hibás kérdések jelentése
-- Futtasd le egyszer a Supabase SQL Editorban (New query → beillesztés → Run).
create table if not exists public.reports (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  user_id uuid default auth.uid(),
  qid text check (char_length(qid) <= 40),
  question text check (char_length(question) <= 400),
  reason text check (char_length(reason) <= 60),
  note text check (char_length(note) <= 300)
);
alter table public.reports enable row level security;
-- bárki küldhet jelentést, de olvasni csak te tudod (a Supabase felületén, Table Editor → reports)
drop policy if exists "jelentes kuldese" on public.reports;
create policy "jelentes kuldese" on public.reports for insert to anon, authenticated with check (true);
