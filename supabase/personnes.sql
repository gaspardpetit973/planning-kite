-- Nombre de personnes par réservation. À passer une fois sur une base créée avant cet ajout.
begin;
alter table public.bookings add column if not exists qty int not null default 1 check(qty between 1 and 12);
drop function public.book(bigint);
drop function public.week();
create function public.book(p_slot bigint,p_qty int default 1) returns void
language plpgsql security definer set search_path='' as $$
declare m public.students; s public.slots; libre int;
begin
  if p_qty is null or p_qty not between 1 and 12 then raise exception 'VALEUR'; end if;
  select * into m from public.students where user_id=auth.uid() for update;
  if not found then raise exception 'PAS_INSCRIT'; end if;
  select * into s from public.slots where id=p_slot for update;
  if not found or s.cancel<>'' then raise exception 'INDISPONIBLE'; end if;
  if now()>s.starts_at-interval '24 hours' then raise exception 'TROP_TARD'; end if;
  if not exists(select 1 from jsonb_each_text(m.lv) e where e.value=s.lv) then raise exception 'NIVEAU'; end if;
  if exists(select 1 from public.bookings where slot_id=s.id and student_id=m.id) then raise exception 'DEJA_RESERVE'; end if;
  libre:=s.cap-(select coalesce(sum(qty),0) from public.bookings where slot_id=s.id);
  if libre<=0 then raise exception 'COMPLET'; end if;
  if p_qty>libre then raise exception 'PAS_ASSEZ'; end if;
  if exists(select 1 from public.bookings b join public.slots o on o.id=b.slot_id where b.student_id=m.id and o.cancel=''
     and o.starts_at<s.starts_at+make_interval(hours=>s.dur) and s.starts_at<o.starts_at+make_interval(hours=>o.dur)) then raise exception 'MEME_HEURE'; end if;
  insert into public.bookings(slot_id,student_id,qty) values(s.id,m.id,p_qty);
  insert into public.events(txt) values(m.first||' a pris '||public.lv_name(s.lv)||case when p_qty>1 then ' pour '||p_qty||' personnes' else '' end||', le '||public.when_txt(s.starts_at)||'.');
end $$;
create or replace function public.leave(p_slot bigint) returns void
language plpgsql security definer set search_path='' as $$
declare m public.students; s public.slots; k int;
begin
  select * into m from public.students where user_id=auth.uid();
  if not found then raise exception 'PAS_INSCRIT'; end if;
  select * into s from public.slots where id=p_slot for update;
  if not found then raise exception 'INDISPONIBLE'; end if;
  if now()>s.starts_at-interval '24 hours' then raise exception 'TROP_TARD'; end if;
  delete from public.bookings where slot_id=s.id and student_id=m.id returning qty into k;
  if found then insert into public.events(txt) values(m.first||' a annulé '||public.lv_name(s.lv)||', le '||public.when_txt(s.starts_at)||case when k>1 then '. Les '||k||' places sont libres.' else '. La place est libre.' end); end if;
end $$;
create function public.week() returns table(id bigint,starts_at timestamptz,dur int,lv text,cap int,place text,cancel text,taken int,mine boolean,mine_qty int)
language sql stable security definer set search_path='' as $$
  select s.id,s.starts_at,s.dur,s.lv,s.cap,s.place,s.cancel,
    (select coalesce(sum(b.qty),0)::int from public.bookings b where b.slot_id=s.id),
    exists(select 1 from public.bookings b where b.slot_id=s.id and b.student_id=public.my_student()),
    coalesce((select b.qty from public.bookings b where b.slot_id=s.id and b.student_id=public.my_student()),0)
  from public.slots s
  where auth.uid() is not null and s.starts_at>now()-interval '1 day' and s.starts_at<now()+interval '10 days'
  order by s.starts_at $$;
create or replace function public.roll_call(p_slot bigint,p_student uuid,p_v text) returns void
language plpgsql security definer set search_path='' as $$
declare k int;
begin
  if not public.is_admin() then raise exception 'INTERDIT'; end if;
  if p_v is null or p_v not in('ok','abs') then raise exception 'VALEUR'; end if;
  update public.bookings set roll=p_v where slot_id=p_slot and student_id=p_student and roll='' returning qty into k;
  if found then update public.students set n=n+case when p_v='ok' then k else 0 end, abs=abs+(p_v='abs')::int where id=p_student; end if;
end $$;
revoke execute on function public.book(bigint,int),public.week() from public,anon,authenticated;
grant execute on function public.book(bigint,int),public.week() to authenticated;
notify pgrst,'reload schema';
commit;
