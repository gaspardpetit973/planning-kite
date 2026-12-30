-- À passer une fois sur une base créée avant cet ajout.
-- le moniteur place quelqu'un lui-même : sans limite de 24 h ni de niveau ; la personne doit avoir un compte
create function public.add_to(p_slot bigint,p_student uuid,p_qty int) returns void
language plpgsql security definer set search_path='' as $$
declare s public.slots; m public.students; libre int;
begin
  if not public.is_admin() then raise exception 'INTERDIT'; end if;
  if p_qty is null or p_qty not between 1 and 12 then raise exception 'VALEUR'; end if;
  select * into s from public.slots where id=p_slot for update;
  if not found or s.cancel<>'' or s.starts_at+make_interval(hours=>s.dur)<now() then raise exception 'INDISPONIBLE'; end if;
  libre:=s.cap-(select coalesce(sum(qty),0) from public.bookings where slot_id=s.id);
  if p_qty>libre then raise exception 'AJOUT_PLEIN'; end if;
  select * into m from public.students where id=p_student and user_id is not null;
  if not found then raise exception 'SANS_COMPTE'; end if;
  if exists(select 1 from public.bookings where slot_id=s.id and student_id=m.id) then raise exception 'AJOUT_DEJA'; end if;
  insert into public.bookings(slot_id,student_id,qty) values(s.id,m.id,p_qty);
  insert into public.events(txt) values('Tu as ajouté '||m.first||' : '||public.lv_name(s.lv)||case when p_qty>1 then ' pour '||p_qty||' personnes' else '' end||', le '||public.when_txt(s.starts_at)||'.');
end $$;
revoke execute on function public.add_to(bigint,uuid,int) from public,anon,authenticated;
grant execute on function public.add_to(bigint,uuid,int) to authenticated;
notify pgrst,'reload schema';
