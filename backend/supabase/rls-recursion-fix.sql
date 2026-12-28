-- GBO Monitoring: avoid recursive profiles RLS policy
-- Apply after manager-approval.sql and security-hardening.sql in staging.
-- SECURITY DEFINER helper is owned by a trusted database role; do not change ownership
-- to an untrusted role. It reads only the caller's manager status.

create or replace function public.current_user_is_manager()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles p
    where p.id = auth.uid()
      and p.role = 'manager'
  );
$$;

revoke all on function public.current_user_is_manager() from public, anon;
grant execute on function public.current_user_is_manager() to authenticated;

drop policy if exists "profile self or manager read" on public.profiles;
create policy "profile self or manager read"
on public.profiles
for select to authenticated
using (id = auth.uid() or public.current_user_is_manager());

drop policy if exists "manager read profiles" on public.profiles;
create policy "manager read profiles"
on public.profiles
for select to authenticated
using (public.current_user_is_manager());

-- Verify policy behavior in staging using manager and non-manager sessions.
-- Also verify function owner has intended RLS bypass/permissions and no sensitive
-- profile fields are added to the table without revisiting this policy.
