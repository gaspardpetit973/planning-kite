-- Suivi de l'élève. À passer une fois sur une base créée avant cet ajout.
alter table public.students add column if not exists etat text not null default '' check(etat in('','rider','pause'));
create or replace function public.roll_call(p_slot bigint,p_student uuid,p_v text) returns void
language plpgsql security definer set search_path='' as $$
declare k int;
begin
  if not public.is_admin() then raise exception 'INTERDIT'; end if;
  if p_v is null or p_v not in('ok','abs') then raise exception 'VALEUR'; end if;
  update public.bookings set roll=p_v where slot_id=p_slot and student_id=p_student and roll='' returning qty into k;
  if found then update public.students set n=n+case when p_v='ok' then k else 0 end, abs=abs+(p_v='abs')::int, etat=case when p_v='ok' and etat='pause' then '' else etat end where id=p_student; end if;
end $$;
notify pgrst,'reload schema';
