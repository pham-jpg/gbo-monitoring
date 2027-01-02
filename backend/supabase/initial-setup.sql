-- GBO Monitoring — consolidated initial Supabase setup
-- RUN ONLY ON THE NEW, EMPTY GBO Monitoring Supabase project.
-- Review before execution. Creates core tables, role policies, audit triggers,
-- manager role RPC, recursion-safe profile policy and organization-scoped contractor reads.
-- It does NOT create a manager account. Create the first Auth user, then bootstrap that
-- exact user's profile role from SQL Editor using the separate statement in README.
-- Never add a service_role/secret key to browser code.


-- ============================================================
-- SOURCE: schema.sql
-- ============================================================

-- GBO Monitoring: initial Supabase/PostgreSQL backend foundation
-- Apply only to a NEW Supabase project after reviewing this schema.
-- Authentication is handled by Supabase Auth; never store PINs/passwords in browser code.
-- Roles are assigned by a trusted administrator (service role / secure admin workflow).

create extension if not exists pgcrypto;

create type public.app_role as enum ('pending', 'inspector', 'contractor', 'manager');
create type public.defect_severity as enum ('low', 'medium', 'high', 'critical');
create type public.defect_status as enum ('open', 'assigned', 'in_progress', 'resolved', 'accepted');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'New user',
  role public.app_role not null default 'pending',
  organization text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);


-- Provision a least-privilege profile for every new Auth account.
-- The client cannot choose a role; managers must promote users through a trusted workflow.
create or replace function public.provision_auth_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $
declare
  name_value text;
begin
  name_value := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
    'New user'
  );

  insert into public.profiles (id, display_name, role)
  values (new.id, name_value, 'pending')
  on conflict (id) do nothing;

  return new;
end;
$;

revoke all on function public.provision_auth_profile() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
  after insert on auth.users
  for each row execute function public.provision_auth_profile();

create table public.facilities (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  facility_type text not null,
  address text,
  latitude double precision,
  longitude double precision,
  status text not null default 'planned'
    check (status in ('planned','in_progress','delayed','accepted','maintenance')),
  progress_percent numeric(5,2) not null default 0
    check (progress_percent between 0 and 100),
  contractor_org text,
  created_by uuid not null references public.profiles(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((latitude is null and longitude is null) or
         (latitude between -90 and 90 and longitude between -180 and 180))
);

create table public.inspections (
  id uuid primary key default gen_random_uuid(),
  facility_id uuid not null references public.facilities(id) on delete cascade,
  inspector_id uuid not null references public.profiles(id),
  inspection_date timestamptz not null default now(),
  stage text not null,
  checklist jsonb not null default '[]'::jsonb,
  test_results jsonb not null default '{}'::jsonb,
  notes text,
  quality_score numeric(5,2) check (quality_score between 0 and 100),
  acceptance_state text not null default 'pending'
    check (acceptance_state in ('pending','accepted','rejected','rework')),
  created_at timestamptz not null default now()
);

create table public.defects (
  id uuid primary key default gen_random_uuid(),
  facility_id uuid not null references public.facilities(id) on delete cascade,
  inspection_id uuid references public.inspections(id) on delete set null,
  title text not null,
  description text not null,
  severity public.defect_severity not null default 'medium',
  status public.defect_status not null default 'open',
  assigned_to uuid references public.profiles(id),
  photo_urls text[] not null default '{}',
  location_note text,
  reported_by uuid not null references public.profiles(id),
  due_date date,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.audit_events (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  occurred_at timestamptz not null default now()
);

create index facilities_status_idx on public.facilities(status);
create index inspections_facility_date_idx on public.inspections(facility_id, inspection_date desc);
create index defects_facility_status_idx on public.defects(facility_id, status);
create index defects_severity_idx on public.defects(severity);
create index audit_events_time_idx on public.audit_events(occurred_at desc);

-- Explicit privileges: RLS policies are not a substitute for SQL grants.
revoke all on public.profiles, public.facilities, public.inspections, public.defects, public.audit_events from anon, authenticated;
grant select on public.profiles to authenticated;
grant select, insert, update on public.facilities to authenticated;
grant select, insert, update on public.inspections to authenticated;
grant select, insert, update on public.defects to authenticated;
grant select on public.audit_events to authenticated;
grant usage, select on all sequences in schema public to authenticated;

alter table public.profiles enable row level security;
alter table public.facilities enable row level security;
alter table public.inspections enable row level security;
alter table public.defects enable row level security;
alter table public.audit_events enable row level security;

-- A signed-in user can read their own profile; role changes must be performed
-- through a trusted admin workflow and must not be exposed as a client update.
create policy "profile self read" on public.profiles
  for select to authenticated using (id = auth.uid());

-- Authenticated users can read project assets. Write policies below limit access.
create policy "authenticated read facilities" on public.facilities
  for select to authenticated using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','contractor','manager')));

create policy "manager create facilities" on public.facilities
  for insert to authenticated
  with check (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ));

create policy "manager update facilities" on public.facilities
  for update to authenticated
  using (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ))
  with check (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ));

create policy "authenticated read inspections" on public.inspections
  for select to authenticated using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','contractor','manager')));

create policy "inspector create inspections" on public.inspections
  for insert to authenticated
  with check (inspector_id = auth.uid() and exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager')
  ));

create policy "inspector or manager update inspections" on public.inspections
  for update to authenticated
  using (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager')
  ))
  with check (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager')
  ));

create policy "authenticated read defects" on public.defects
  for select to authenticated using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','contractor','manager')));

create policy "authenticated report defects" on public.defects
  for insert to authenticated
  with check (reported_by = auth.uid());

create policy "assignee or manager update defects" on public.defects
  for update to authenticated
  using (assigned_to = auth.uid() or exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ))
  with check (assigned_to = auth.uid() or exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ));

create policy "manager read audit log" on public.audit_events
  for select to authenticated using (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'manager'
  ));

-- No client INSERT/UPDATE/DELETE policy is intentionally granted on audit_events.
-- Add server-side triggers / Edge Functions for immutable audit recording before launch.



-- ============================================================
-- SOURCE: audit-triggers.sql
-- ============================================================

-- GBO Monitoring — append-only audit trail triggers
-- Apply after schema.sql in Supabase SQL Editor.
-- Records row-level changes on facilities, inspections, and defects.
-- The client has no direct INSERT/UPDATE/DELETE grant on audit_events.

create or replace function public.capture_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  entity_id_value uuid;
  action_value text;
  details_value jsonb;
begin
  if TG_OP = 'DELETE' then
    entity_id_value := OLD.id;
    action_value := 'DELETE';
    details_value := jsonb_build_object('before', to_jsonb(OLD));
  elsif TG_OP = 'INSERT' then
    entity_id_value := NEW.id;
    action_value := 'INSERT';
    details_value := jsonb_build_object('after', to_jsonb(NEW));
  else
    entity_id_value := NEW.id;
    action_value := 'UPDATE';
    details_value := jsonb_build_object('before', to_jsonb(OLD), 'after', to_jsonb(NEW));
  end if;

  insert into public.audit_events(actor_id, action, entity_type, entity_id, details)
  values (auth.uid(), action_value, TG_TABLE_NAME, entity_id_value, details_value);

  if TG_OP = 'DELETE' then return OLD; end if;
  return NEW;
end;
$$;

revoke all on function public.capture_audit_event() from public, anon, authenticated;

drop trigger if exists audit_facilities_changes on public.facilities;
create trigger audit_facilities_changes
after insert or update or delete on public.facilities
for each row execute function public.capture_audit_event();

drop trigger if exists audit_inspections_changes on public.inspections;
create trigger audit_inspections_changes
after insert or update or delete on public.inspections
for each row execute function public.capture_audit_event();

drop trigger if exists audit_defects_changes on public.defects;
create trigger audit_defects_changes
after insert or update or delete on public.defects
for each row execute function public.capture_audit_event();

-- Review retention and redact sensitive fields before production.
-- Test UPDATE/DELETE behavior and auth.uid() for admin/service operations.



-- ============================================================
-- SOURCE: manager-approval.sql
-- ============================================================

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



-- ============================================================
-- SOURCE: security-hardening.sql
-- ============================================================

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



-- ============================================================
-- SOURCE: rls-recursion-fix.sql
-- ============================================================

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



-- ============================================================
-- SOURCE: tenant-policy-hardening.sql
-- ============================================================

-- GBO Monitoring: final tenant-scoped read/report policy patch
-- Apply after schema.sql, audit-triggers.sql, manager-approval.sql,
-- security-hardening.sql and rls-recursion-fix.sql in a NEW staging project.
-- Review organization labels and role workflows with the project owner before production.

-- Inspectors and managers can read project inspections. Contractors can read only
-- inspections attached to facilities assigned to their own organization.
drop policy if exists "authenticated read inspections" on public.inspections;
drop policy if exists "role and organization read inspections" on public.inspections;
create policy "role and organization read inspections"
on public.inspections for select to authenticated
using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager'))
  or exists (
    select 1 from public.profiles p
    join public.facilities f on f.id = inspections.facility_id
    where p.id = auth.uid() and p.role = 'contractor'
      and p.organization is not null and p.organization = f.contractor_org
  )
);

-- A contractor can report a defect only against a facility in its tenant.
-- Inspectors/managers can report against any facility they are authorized to inspect.
drop policy if exists "authenticated report defects" on public.defects;
create policy "role and tenant report defects"
on public.defects for insert to authenticated
with check (
  reported_by = auth.uid()
  and (
    exists (select 1 from public.profiles p where p.id = auth.uid() and p.role in ('inspector','manager'))
    or exists (
      select 1 from public.profiles p
      join public.facilities f on f.id = defects.facility_id
      where p.id = auth.uid() and p.role = 'contractor'
        and p.organization is not null and p.organization = f.contractor_org
    )
  )
);

-- Contractors cannot directly alter inspection outcomes, defect severity/status,
-- assignments, or audit history. Use vetted server-side workflows for transitions.
revoke update on public.inspections, public.defects from authenticated;
revoke insert, update, delete on public.audit_events from anon, authenticated;

-- Basic index to support tenant filtering. Existing facility indexes remain.
create index if not exists facilities_contractor_org_idx on public.facilities(contractor_org);

-- Staging test matrix:
-- * pending: no facility, inspection, or defect access
-- * inspector: can read assigned project records and submit inspections/defects
-- * contractor A: only A facilities/inspections/defects; may report defects on A
-- * contractor B: same for B, and cannot access A records
-- * manager: read/approve users and manage facilities through reviewed workflows
-- * all roles: cannot change own role or mutate audit_events from browser
