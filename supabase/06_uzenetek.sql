-- Kvizzo: szöveges üzenetek és barátság-állapot lekérdezése (az 05-ös fájl után futtasd)

alter table public.notifications drop constraint if exists notifications_kind_check;
alter table public.notifications add constraint notifications_kind_check
  check (kind in ('friend_req','friend_ok','info','message'));

-- Üzenet küldése egy másik játékosnak (max. 300 karakter, naponta legfeljebb 100 üzenet)
create or replace function public.send_message(p_to uuid, p_text text)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid(); myname text; t text := trim(coalesce(p_text, '')); cnt int;
begin
  if me is null then raise exception 'Ehhez be kell lépned.'; end if;
  if p_to is null or p_to = me then raise exception 'Magadnak nem küldhetsz üzenetet.'; end if;
  if char_length(t) < 1 then raise exception 'Írj valamit az üzenetbe.'; end if;
  if char_length(t) > 300 then raise exception 'Az üzenet legfeljebb 300 karakter lehet.'; end if;
  if not exists (select 1 from profiles where user_id = p_to) then raise exception 'Nincs ilyen játékos.'; end if;
  select count(*) into cnt from notifications where from_id = me and kind = 'message' and created_at > now() - interval '1 day';
  if cnt >= 100 then raise exception 'Mára elérted az elküldhető üzenetek számát.'; end if;
  select username into myname from profiles where user_id = me;
  insert into notifications (user_id, kind, from_id, from_name, body)
    values (p_to, 'message', me, coalesce(myname, 'Játékos'), t);
end $$;

-- Barátság állapota egy másik játékossal: none / friends / sent / received
create or replace function public.friend_status(p_user uuid)
returns table (status text, req_id bigint)
language sql stable security definer set search_path = public as $$
  select case when f.status = 'accepted' then 'friends'
              when f.from_id = auth.uid() then 'sent' else 'received' end, f.id
  from friend_requests f
  where f.status in ('pending','accepted')
    and least(f.from_id,f.to_id) = least(auth.uid(), p_user) and greatest(f.from_id,f.to_id) = greatest(auth.uid(), p_user)
  limit 1;
$$;

revoke all on function public.send_message(uuid, text), public.friend_status(uuid) from public, anon;
grant execute on function public.send_message(uuid, text), public.friend_status(uuid) to authenticated;
