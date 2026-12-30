-- Donne l'accès moniteur au tout premier compte créé. Refuse s'il y a zéro ou plusieurs comptes.
do $$
declare u uuid;
begin
  if (select count(*) from auth.users)<>1 then
    raise exception 'Il doit y avoir un seul compte (il y en a %). Rien n''a été changé.',(select count(*) from auth.users);
  end if;
  select id into u from auth.users;
  insert into public.admins(user_id) values(u) on conflict do nothing;
  delete from public.students where user_id=u;
end $$;
select u.email as moniteur from public.admins a join auth.users u on u.id=a.user_id;
