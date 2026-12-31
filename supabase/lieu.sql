-- Lieu de naissance pour la licence. À passer une fois, après licence.sql.
alter table public.students add column if not exists lieu text not null default '' check(char_length(lieu)<=80);
drop function public.my_info(date,text);
create function public.my_info(p_naiss date,p_adr text,p_lieu text default null) returns void
language plpgsql security definer set search_path='' as $$
declare m public.students;
begin
  select * into m from public.students where user_id=auth.uid() for update;
  if not found then raise exception 'PAS_INSCRIT'; end if;
  if p_naiss is null or p_naiss<date '1910-01-01' or p_naiss>current_date-365 then raise exception 'NAISSANCE'; end if;
  if char_length(btrim(coalesce(p_adr,''))) not between 8 and 200 then raise exception 'ADRESSE'; end if;
  if char_length(btrim(coalesce(p_lieu,'--'))) not between 2 and 80 then raise exception 'LIEU'; end if;
  update public.students set naiss=p_naiss, adr=btrim(p_adr), lieu=btrim(coalesce(p_lieu,m.lieu)) where id=m.id;
  if m.naiss is null or m.adr='' or m.lieu='' then insert into public.events(txt) values(m.first||' a rempli ses infos pour la licence.'); end if;
end $$;
revoke execute on function public.my_info(date,text,text) from public,anon,authenticated;
grant execute on function public.my_info(date,text,text) to authenticated;
notify pgrst,'reload schema';
