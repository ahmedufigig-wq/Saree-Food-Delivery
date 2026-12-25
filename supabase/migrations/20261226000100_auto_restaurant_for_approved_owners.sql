-- When the administrator approves a restaurant account, the owner gets a working restaurant
-- automatically (name from the account, default city and fee). Existing approved owners are backfilled.
begin;

create or replace function public.ensure_owner_restaurant(p_owner_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  v_profile public.profiles%rowtype;
  v_restaurant_id uuid;
  v_city uuid;
begin
  select * into v_profile from public.profiles where id = p_owner_id;
  if not found or v_profile.role <> 'restaurant_owner' or v_profile.approval_status <> 'approved' or v_profile.is_blocked then
    return;
  end if;

  if exists (select 1 from public.restaurant_members where user_id = p_owner_id) then
    update public.restaurants r set is_active = true
    from public.restaurant_members rm
    where rm.restaurant_id = r.id and rm.user_id = p_owner_id and r.is_active = false;
    return;
  end if;

  select id into v_city from public.cities where name = 'رداع' limit 1;
  insert into public.restaurants(name, phone, city_id, is_active)
  values (coalesce(nullif(trim(v_profile.full_name), ''), 'مطعم جديد'), v_profile.phone, v_city, true)
  returning id into v_restaurant_id;

  insert into public.restaurant_members(restaurant_id, user_id, member_role)
  values (v_restaurant_id, p_owner_id, 'manager');
end $$;
revoke all on function public.ensure_owner_restaurant(uuid) from public, anon, authenticated;

create or replace function public.trg_ensure_owner_restaurant()
returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  perform public.ensure_owner_restaurant(new.id);
  return new;
end $$;
revoke all on function public.trg_ensure_owner_restaurant() from public, anon, authenticated;

drop trigger if exists ensure_owner_restaurant_on_approval on public.profiles;
create trigger ensure_owner_restaurant_on_approval
  after update of approval_status, is_blocked on public.profiles
  for each row when (new.role = 'restaurant_owner')
  execute function public.trg_ensure_owner_restaurant();

-- Backfill: approved owners that have no restaurant yet.
do $$
declare r record;
begin
  for r in select id from public.profiles where role = 'restaurant_owner' and approval_status = 'approved' and is_blocked = false loop
    perform public.ensure_owner_restaurant(r.id);
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
