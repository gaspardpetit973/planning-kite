-- noms des cours : « niveau » à la place de « apprentissage »
create or replace function public.lv_name(k text) returns text language sql immutable set search_path='' as
$$ select case k when 'ki' then 'kite initiation' when 'k1' then 'kite niveau 1' when 'k2' then 'kite niveau 2'
  when 'wi' then 'wing initiation' when 'wa' then 'wing niveau 1' when 'kf' then 'kitefoil' when 'pf' then 'pumping foil' end $$;
