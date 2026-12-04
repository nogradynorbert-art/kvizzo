-- Kvizzo: barátrendszer és értesítések (üzenetláda)
-- Futtatás: Supabase → SQL Editor → az egészet bemásolni → Run. Többször is lefuttatható.

-- 1) Barátkérések (az elfogadott kérés = barátság)
create table if not exists public.friend_requests (
  id           bigint generated always as identity primary key,
  from_id      uuid not null references auth.users(id) on delete cascade,
  to_id        uuid not null references auth.users(id) on delete cascade,
  status       text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at   timestamptz not null default now(),
  responded_at timestamptz,
  check (from_id <> to_id)
);
-- két játékos között egyszerre csak egy függő vagy elfogadott kapcsolat lehet
create unique index if not exists friend_pair_egyedi on public.friend_requests
  (least(from_id, to_id), greatest(from_id, to_id)) where status in ('pending','accepted');
create index if not exists friend_req_to_idx on public.friend_requests (to_id, status);
create index if not exists friend_req_from_idx on public.friend_requests (from_id, status);

alter table public.friend_requests enable row level security;
drop policy if exists "sajat barat kapcsolatok olvasasa" on public.friend_requests;
create policy "sajat barat kapcsolatok olvasasa" on public.friend_requests for select to authenticated
  using ((select auth.uid()) in (from_id, to_id));
grant select on public.friend_requests to authenticated;

-- 2) Értesítések (üzenetláda)
create table if not exists public.notifications (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  kind       text not null check (kind in ('friend_req','friend_ok','info')),
  from_id    uuid references auth.users(id) on delete set null,
  from_name  text,
  title      text check (char_length(title) <= 80),
  body       text check (char_length(body) <= 400),
  ref        bigint,
  state      text,
  read_at    timestamptz,
  created_at timestamptz not null default now()
);
create index if not exists notif_user_idx on public.notifications (user_id, created_at desc);

alter table public.notifications enable row level security;
drop policy if exists "sajat ertesitesek olvasasa" on public.notifications;
drop policy if exists "sajat ertesitesek torlese" on public.notifications;
create policy "sajat ertesitesek olvasasa" on public.notifications for select to authenticated
  using ((select auth.uid()) = user_id);
create policy "sajat ertesitesek torlese" on public.notifications for delete to authenticated
  using ((select auth.uid()) = user_id);
grant select, delete on public.notifications to authenticated;

-- 3) Barátkérés küldése felhasználónév alapján
create or replace function public.send_friend_request(p_username text)
returns text language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid(); target uuid; myname text; rev bigint; rid bigint; cnt int;
begin
  if me is null then raise exception 'Ehhez be kell lépned.'; end if;
  select user_id into target from profiles where lower(username) = lower(trim(p_username));
  if target is null then raise exception 'Nincs ilyen nevű játékos.'; end if;
  if target = me then raise exception 'Magadat nem jelölheted barátnak.'; end if;
  select username into myname from profiles where user_id = me;
  if exists (select 1 from friend_requests where status = 'accepted'
             and least(from_id,to_id) = least(me,target) and greatest(from_id,to_id) = greatest(me,target)) then
    raise exception 'Már barátok vagytok.'; end if;
  if exists (select 1 from friend_requests where status = 'pending' and from_id = me and to_id = target) then
    raise exception 'Már elküldted a kérést, várj a válaszra.'; end if;
  -- ha ő már jelölt téged, akkor ez elfogadás
  select id into rev from friend_requests where status = 'pending' and from_id = target and to_id = me;
  if rev is not null then perform respond_friend_request(rev, true); return 'accepted'; end if;
  select count(*) into cnt from friend_requests where from_id = me and created_at > now() - interval '1 day';
  if cnt >= 30 then raise exception 'Mára elérted a barátkérések számának határát.'; end if;
  insert into friend_requests (from_id, to_id) values (me, target) returning id into rid;
  insert into notifications (user_id, kind, from_id, from_name, ref, state)
    values (target, 'friend_req', me, coalesce(myname, 'Játékos'), rid, 'pending');
  return 'sent';
end $$;

-- 4) Barátkérés elfogadása vagy elutasítása (csak a címzett teheti)
create or replace function public.respond_friend_request(p_id bigint, p_accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); r friend_requests; myname text;
begin
  select * into r from friend_requests where id = p_id;
  if r.id is null or r.to_id <> me then raise exception 'Nincs ilyen kérés.'; end if;
  if r.status <> 'pending' then return; end if;
  update friend_requests set status = case when p_accept then 'accepted' else 'declined' end, responded_at = now() where id = p_id;
  update notifications set state = case when p_accept then 'accepted' else 'declined' end, read_at = coalesce(read_at, now())
    where kind = 'friend_req' and ref = p_id and user_id = me;
  if p_accept then
    select username into myname from profiles where user_id = me;
    insert into notifications (user_id, kind, from_id, from_name, ref)
      values (r.from_id, 'friend_ok', me, coalesce(myname, 'Játékos'), p_id);
  end if;
end $$;

-- 5) Barát törlése
create or replace function public.remove_friend(p_user uuid)
returns void language sql security definer set search_path = public as $$
  delete from friend_requests where status = 'accepted'
    and least(from_id,to_id) = least(auth.uid(), p_user) and greatest(from_id,to_id) = greatest(auth.uid(), p_user);
$$;

-- 6) Barátlista (név, pontszám, utolsó online)
create or replace function public.my_friends()
returns table (user_id uuid, username text, rating int, last_seen timestamptz)
language sql stable security definer set search_path = public as $$
  select p.user_id, p.username, p.rating, p.last_seen
  from friend_requests f
  join profiles p on p.user_id = case when f.from_id = auth.uid() then f.to_id else f.from_id end
  where f.status = 'accepted' and auth.uid() in (f.from_id, f.to_id)
  order by p.username;
$$;

-- 7) Értesítések olvasottnak jelölése
create or replace function public.mark_notifications_read()
returns void language sql security definer set search_path = public as $$
  update notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and not (kind = 'friend_req' and state = 'pending');
$$;

revoke all on function public.send_friend_request(text), public.respond_friend_request(bigint, boolean),
  public.remove_friend(uuid), public.my_friends(), public.mark_notifications_read() from public, anon;
grant execute on function public.send_friend_request(text), public.respond_friend_request(bigint, boolean),
  public.remove_friend(uuid), public.my_friends(), public.mark_notifications_read() to authenticated;

-- 8) Azonnali értesítés (élő frissítés) bekapcsolása
do $$ begin
  alter publication supabase_realtime add table public.notifications;
exception when duplicate_object then null; when undefined_object then null; end $$;
