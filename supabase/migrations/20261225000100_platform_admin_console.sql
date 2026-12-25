-- Platform administration console.
-- Only one mailbox can hold the platform administrator role. Restaurant owners
-- stay pending until that administrator approves them. Suspension is temporary
-- (profiles.is_blocked) and deletion removes a restaurant only when it has no orders.
begin;

-- 1) The single administrator email. Replace the placeholder before applying.
create or replace function public.platform_admin_email()
returns text language sql immutable set search_path = public
as $$ select 'set-admin-email@invalid.local'::text $$;

-- 2) Admin check now requires both the admin role and the configured mailbox.
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public, auth
as $$
  select exists (
    select 1
    from public.profiles p
    join auth.users u on u.id = p.id
    where p.id = auth.uid()
      and p.role = 'admin'
      and lower(u.email) = lower(public.platform_admin_email())
  );
$$;

-- 3) Only the configured mailbox may ever hold the admin role.
create or replace function public.enforce_single_platform_admin()
returns trigger language plpgsql security definer set search_path = public, auth, pg_temp
as $$
declare v_email text;
begin
  if new.role = 'admin' then
    select lower(email) into v_email from auth.users where id = new.id;
    if v_email is distinct from lower(public.platform_admin_email()) then
      raise exception 'صلاحية المدير محصورة بحساب الإدارة المعتمد فقط';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists enforce_single_platform_admin on public.profiles;
create trigger enforce_single_platform_admin
  before insert or update of role on public.profiles
  for each row execute function public.enforce_single_platform_admin();
revoke all on function public.enforce_single_platform_admin() from public, anon, authenticated;

-- 4) Signup: the administrator mailbox is created as an approved admin;
--    restaurant and courier accounts stay pending until reviewed.
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  requested_role text := coalesce(new.raw_user_meta_data->>'requested_role', 'customer');
  is_platform_admin boolean := lower(coalesce(new.email, '')) = lower(public.platform_admin_email());
begin
  if requested_role not in ('customer', 'courier', 'restaurant_owner') then requested_role := 'customer'; end if;
  if is_platform_admin then
    insert into public.profiles(id, full_name, phone, role, approval_status, approved_at)
    values (new.id, coalesce(new.raw_user_meta_data->>'full_name', ''), nullif(new.raw_user_meta_data->>'phone', ''),
            'admin', 'approved', now());
    return new;
  end if;
  insert into public.profiles(id, full_name, phone, role, approval_status, approval_requested_at, approved_at)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name', ''), nullif(new.raw_user_meta_data->>'phone', ''),
          requested_role::public.app_role,
          case when requested_role = 'customer' then 'approved' else 'pending' end,
          case when requested_role = 'customer' then null else now() end,
          case when requested_role = 'customer' then now() else null end);
  return new;
end $$;
revoke all on function public.handle_new_user() from public, anon, authenticated;
grant execute on function public.handle_new_user() to service_role;

-- 5) Allow the migration owner to promote the configured mailbox; API users are still guarded.
create or replace function public.protect_profile_privileges() returns trigger language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if (new.role is distinct from old.role or new.approval_status is distinct from old.approval_status or new.approved_at is distinct from old.approved_at)
     and not public.is_admin()
     and current_user not in ('postgres', 'supabase_admin', 'service_role') then
    raise exception 'تغيير الدور أو الاعتماد متاح للمدير فقط';
  end if;
  return new;
end $$;

-- 6) Promote the configured mailbox if its account already exists.
update public.profiles p
set role = 'admin', approval_status = 'approved', approved_at = coalesce(p.approved_at, now())
from auth.users u
where u.id = p.id and lower(u.email) = lower(public.platform_admin_email());

-- 7) Temporary suspension and reactivation (reuses the existing is_blocked sync that
--    closes or reopens the restaurant automatically).
create or replace function public.admin_set_account_suspended(p_user_id uuid, p_suspended boolean)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'متاح للمدير فقط'; end if;
  if p_user_id = auth.uid() then raise exception 'لا يمكن إيقاف حساب الإدارة الحالي'; end if;
  update public.profiles set is_blocked = p_suspended where id = p_user_id and role <> 'admin';
  if not found then raise exception 'الحساب غير موجود أو لا يمكن إيقافه'; end if;
end $$;
revoke all on function public.admin_set_account_suspended(uuid, boolean) from public, anon;
grant execute on function public.admin_set_account_suspended(uuid, boolean) to authenticated;

-- 8) Delete a restaurant. Restaurants with orders must be suspended instead, to keep order history.
create or replace function public.admin_delete_restaurant(p_restaurant_id uuid)
returns void language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if auth.uid() is null or not public.is_admin() then raise exception 'متاح للمدير فقط'; end if;
  if exists (select 1 from public.orders where restaurant_id = p_restaurant_id) then
    raise exception 'لا يمكن حذف مطعم له طلبات سابقة؛ أوقفه مؤقتًا بدلاً من حذفه';
  end if;
  delete from public.restaurants where id = p_restaurant_id;
  if not found then raise exception 'المطعم غير موجود'; end if;
end $$;
revoke all on function public.admin_delete_restaurant(uuid) from public, anon;
grant execute on function public.admin_delete_restaurant(uuid) to authenticated;

notify pgrst, 'reload schema';
commit;
