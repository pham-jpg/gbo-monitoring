-- GBO Monitoring: manager approval and role assignment
-- Apply after schema.sql and audit-triggers.sql in a test Supabase project.
-- First manager must be provisioned by a trusted project owner/admin using SQL or service role.
-- Never expose service-role credentials to the browser.

create policy "manager read profiles"
on public.profiles
for select to authenticated
using (exists (
  select 1 from public.profiles manager_profile
  where manager_profile.id = auth.uid()
    and manager_profile.role = 'manager'
));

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

  update public.profiles
  set role = new_role,
      updated_at = now()
  where id = target_user_id
  returning * into updated_profile;

  if not found then
    raise exception 'Target profile not found';
  end if;

  insert into public.audit_events(actor_id, action, entity_type, entity_id, details)
  values (
    auth.uid(),
    'ROLE_CHANGED',
    'profiles',
    target_user_id,
    jsonb_build_object('new_role', new_role)
  );

  return updated_profile;
end;
$$;

revoke all on function public.manager_set_user_role(uuid, public.app_role) from public, anon;
grant execute on function public.manager_set_user_role(uuid, public.app_role) to authenticated;

-- Initial manager bootstrap (run once from Supabase SQL Editor as project owner):
-- update public.profiles set role = 'manager', updated_at = now()
-- where id = '<trusted-first-manager-auth-user-uuid>';
