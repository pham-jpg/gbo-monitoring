-- GBO Monitoring: Supabase RLS and audit hardening patch
-- Apply after schema.sql, audit-triggers.sql and manager-approval.sql in a test project.
-- Review policies against your actual contractor/organization model before production.

-- Fix SECURITY DEFINER RPC: fully qualify objects because search_path is empty.
create or replace function public.manager_set_user_role(
  target_user_id uuid,
  new_role public.app_role
)
returns public.profiles
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor_role public.app_role;
  updated_profile public.profiles;
begin
  select p.role into actor_role
  from public.profiles p
  where p.id = auth.uid();

  if actor_role is distinct from 'manager' then
    raise exception 'Only a manager can approve users or change roles';
  end if;
  if target_user_id = auth.uid() then
    raise exception 'Managers cannot change their own role through this function';
  end if;
  if new_role = 'pending' then
    raise exception 'Use inspector, contractor, or manager for approved accounts';
  end if;

  update public.profiles p
  set role = new_role, updated_at = now()
  where p.id = target_user_id
  returning p.* into updated_profile;

  if not found then raise exception 'Target profile not found'; end if;

  insert into public.audit_events(actor_id, action, entity_type, entity_id, details)
  values (auth.uid(), 'ROLE_CHANGED', 'profiles', target_user_id,
          jsonb_build_object('new_role', new_role));

  return updated_profile;
end;
$$;

revoke all on function public.manager_set_user_role(uuid, public.app_role) from public, anon;
grant execute on function public.manager_set_user_role(uuid, public.app_role) to authenticated;

-- Profile reads: a user sees their own row; managers may list all profiles.
drop policy if exists "profile self read" on public.profiles;
drop policy if exists "manager read profiles" on public.profiles;
create policy "profile self or manager read" on public.profiles
for select to authenticated
using (
  id = auth.uid()
  or exists (select 1 from public.profiles mp where mp.id = auth.uid() and mp.role = 'manager')
);

-- Contractors may read only facilities assigned to their organization.
-- Inspector/manager can read all. Pending users get no access.
drop policy if exists "authenticated read facilities" on public.facilities;
create policy "role and organization read facilities" on public.facilities
for select to authenticated
using (
  exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.role in ('inspector','manager')
  )
  or exists (
    select 1 from public.profiles p
    where p.id = auth.uid()
      and p.role = 'contractor'
      and p.organization is not null
      and p.organization = facilities.contractor_org
  )
);

-- Contractor may see defects only on assigned organization facilities.
drop policy if exists "authenticated read defects" on public.defects;
create policy "role and organization read defects"
on public.defects for select to authenticated
using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager'))
  or exists (
    select 1 from public.profiles p
    join public.facilities f on f.id = defects.facility_id
    where p.id = auth.uid() and p.role = 'contractor'
      and p.organization is not null and p.organization = f.contractor_org
  )
);

-- Prevent users from changing identity/audit ownership or escalating access by UPDATE.
-- Use a column-restricted grant model plus policies; remove broad UPDATE grants.
revoke update on public.profiles from authenticated;
revoke insert, update, delete on public.audit_events from anon, authenticated;

-- Contractors may report defects, but may not alter inspector/manager assignment/status.
-- Full column grants are deliberately conservative; managers/inspectors use trusted workflows
-- for state changes until field-level mutation policies are designed and tested.
revoke update on public.defects from authenticated;
revoke update on public.inspections from authenticated;

-- Explicitly restrict delete on operational tables from browser clients.
revoke delete on public.facilities, public.inspections, public.defects, public.profiles from anon, authenticated;

-- Verify policies with test users for pending, inspector, contractor A/B, manager.
-- Test that contractor A cannot select contractor B facilities/defects, cannot update
-- acceptance/status/assignment fields, and cannot grant roles.
