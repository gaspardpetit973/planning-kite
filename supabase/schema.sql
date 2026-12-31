-- Planni~gliss' : base de réservation. À coller une fois dans Supabase > SQL Editor > Run.
-- Aucune donnée personnelle ni clé secrète dans ce fichier.
begin;

create table public.admins(user_id uuid primary key references auth.users(id) on delete cascade);

create table public.students(
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references auth.users(id) on delete set null,   -- vide = élève ajouté par le moniteur
  first text not null check(char_length(btrim(first)) between 1 and 40),
  last  text not null check(char_length(btrim(last)) between 1 and 40),
  tel   text not null default '' check(char_length(tel)<=20),
  mail  text not null default '' check(char_length(mail)<=120),
  lv    jsonb not null default '{}',                                  -- {"kite":"ki","kf":""} ; "" = à valider
  n     int not null default 0 check(n>=0),
  paid  int not null default 0 check(paid>=0),
  abs   int not null default 0 check(abs>=0),
  lic   boolean not null default false,
  adh   boolean not null default false,
  welcome boolean not null default false,                              -- message de bienvenue préparé
  etat text not null default '' check(etat in('','rider','pause')),   -- '' = nouveau ou en apprentissage selon les cours faits ; pause = ne revient plus
  naiss date,                                                         -- pour la licence, rempli par le client ; lu par lui et le moniteur seulement
  adr text not null default '' check(char_length(adr)<=200),
  lieu text not null default '' check(char_length(lieu)<=80),         -- lieu de naissance
  created_at timestamptz not null default now());

create table public.slots(
  id bigint generated always as identity primary key,
  starts_at timestamptz not null,
  dur int not null check(dur between 1 and 4),
  lv text not null check(lv in('ki','k1','k2','wi','wa','kf','pf')),
  cap int not null check(cap between 1 and 12),
  place text not null default '' check(char_length(place)<=40),
  cancel text not null default '' check(char_length(cancel)<=80),
  created_at timestamptz not null default now());
create index on public.slots(starts_at);

create table public.bookings(
  slot_id bigint not null references public.slots(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  qty int not null default 1 check(qty between 1 and 12),              -- nombre de personnes pour cette réservation
  roll text not null default '' check(roll in('','ok','abs')),
  sent boolean not null default false,
  created_at timestamptz not null default now(),
  primary key(slot_id,student_id));
create index on public.bookings(student_id);

create table public.events(
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  txt text not null);

-- ---------- qui a le droit de quoi ----------
create function public.is_admin() returns boolean language sql stable security definer set search_path='' as
$$ select exists(select 1 from public.admins where user_id=(select auth.uid())) $$;
create function public.my_student() returns uuid language sql stable security definer set search_path='' as
$$ select id from public.students where user_id=(select auth.uid()) $$;

alter table public.admins   enable row level security;
alter table public.students enable row level security;
alter table public.slots    enable row level security;
alter table public.bookings enable row level security;
alter table public.events   enable row level security;

revoke all on public.admins,public.students,public.slots,public.bookings,public.events from anon,authenticated;
grant select on public.admins to authenticated;
grant select,insert,update,delete on public.students,public.slots,public.bookings to authenticated;
grant select,delete on public.events to authenticated;

create policy moi        on public.admins   for select to authenticated using(user_id=(select auth.uid()));
create policy moniteur   on public.students for all    to authenticated using((select public.is_admin())) with check((select public.is_admin()));
create policy ma_fiche   on public.students for select to authenticated using(user_id=(select auth.uid()));
create policy moniteur   on public.slots    for all    to authenticated using((select public.is_admin())) with check((select public.is_admin()));
create policy voir       on public.slots    for select to authenticated using(true);
create policy moniteur   on public.bookings for all    to authenticated using((select public.is_admin())) with check((select public.is_admin()));
create policy mes_cours  on public.bookings for select to authenticated using(student_id=(select public.my_student()));
create policy moniteur   on public.events   for all    to authenticated using((select public.is_admin())) with check((select public.is_admin()));

-- ---------- actions des clients (la base vérifie tout, pas l'appli) ----------
create function public.lv_name(k text) returns text language sql immutable set search_path='' as
$$ select case k when 'ki' then 'kite initiation' when 'k1' then 'kite apprentissage 1' when 'k2' then 'kite apprentissage 2'
  when 'wi' then 'wing initiation' when 'wa' then 'wing apprentissage' when 'kf' then 'kitefoil' when 'pf' then 'pumping foil' end $$;
create function public.when_txt(t timestamptz) returns text language sql stable set search_path='' as
$$ select to_char(t at time zone 'America/Cayenne','DD/MM à HH24"h"') $$;

-- créer sa fiche : le niveau de départ est imposé
create function public.register(p_first text,p_last text,p_tel text,p_acts text[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); r uuid; l jsonb;
begin
  if u is null then raise exception 'NON_CONNECTE'; end if;
  if exists(select 1 from public.students where user_id=u) then raise exception 'DEJA_INSCRIT'; end if;
  if char_length(btrim(coalesce(p_tel,'')))<6 then raise exception 'TELEPHONE'; end if;
  select jsonb_object_agg(a,case a when 'kite' then 'ki' when 'wing' then 'wi' when 'pf' then 'pf' else '' end) into l
    from unnest(p_acts) a where a in('kite','wing','kf','pf');
  if l is null then raise exception 'ACTIVITE'; end if;
  insert into public.students(user_id,first,last,tel,mail,lv)
    values(u,btrim(p_first),btrim(p_last),btrim(p_tel),coalesce((select email from auth.users where id=u),''),l) returning id into r;
  insert into public.events(txt) values(btrim(p_first)||' a créé son compte.');
  return r;
end $$;

-- infos pour la licence : le client ne change que sa date de naissance et son adresse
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

-- réserver : la ligne du créneau est bloquée, donc jamais deux personnes sur la dernière place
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

create function public.leave(p_slot bigint) returns void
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

-- la semaine vue par un client : le nombre de places prises, jamais les noms
create function public.week() returns table(id bigint,starts_at timestamptz,dur int,lv text,cap int,place text,cancel text,taken int,mine boolean,mine_qty int)
language sql stable security definer set search_path='' as $$
  select s.id,s.starts_at,s.dur,s.lv,s.cap,s.place,s.cancel,
    (select coalesce(sum(b.qty),0)::int from public.bookings b where b.slot_id=s.id),
    exists(select 1 from public.bookings b where b.slot_id=s.id and b.student_id=public.my_student()),
    coalesce((select b.qty from public.bookings b where b.slot_id=s.id and b.student_id=public.my_student()),0)
  from public.slots s
  where auth.uid() is not null and s.starts_at>now()-interval '1 day' and s.starts_at<now()+interval '10 days'
  order by s.starts_at $$;

-- présence : notée une seule fois ; une réservation pour 2 personnes compte 2 cours
create function public.roll_call(p_slot bigint,p_student uuid,p_v text) returns void
language plpgsql security definer set search_path='' as $$
declare k int;
begin
  if not public.is_admin() then raise exception 'INTERDIT'; end if;
  if p_v is null or p_v not in('ok','abs') then raise exception 'VALEUR'; end if;
  update public.bookings set roll=p_v where slot_id=p_slot and student_id=p_student and roll='' returning qty into k;
  if found then update public.students set n=n+case when p_v='ok' then k else 0 end, abs=abs+(p_v='abs')::int, etat=case when p_v='ok' and etat='pause' then '' else etat end where id=p_student; end if;
end $$;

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

revoke execute on function public.is_admin(),public.my_student(),public.lv_name(text),public.when_txt(timestamptz),
  public.register(text,text,text,text[]),public.book(bigint,int),public.leave(bigint),public.week(),public.roll_call(bigint,uuid,text),public.add_to(bigint,uuid,int),public.my_info(date,text,text) from public,anon,authenticated;
grant execute on function public.is_admin(),public.my_student(),public.register(text,text,text,text[]),public.book(bigint,int),
  public.leave(bigint),public.week(),public.roll_call(bigint,uuid,text),public.add_to(bigint,uuid,int),public.my_info(date,text,text) to authenticated;
commit;
