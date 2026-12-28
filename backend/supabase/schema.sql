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
