-- GBO Monitoring: production-backend starter schema for Supabase/PostgreSQL.
-- This schema is NOT connected to the static GitHub Pages frontend yet.
-- Apply in a fresh Supabase project after review; never expose service_role keys in browser code.

create extension if not exists pgcrypto;

create type public.gbo_role as enum ('admin', 'engineer', 'contractor', 'viewer');
create type public.asset_status as enum ('operational', 'inspection', 'maintenance', 'critical');
create type public.defect_severity as enum ('low', 'medium', 'high', 'critical');
create type public.defect_status as enum ('open', 'assigned', 'repairing', 'verification', 'closed');
create type public.work_status as enum ('new', 'planned', 'in_progress', 'awaiting_review', 'closed', 'cancelled');
create type public.inspection_result as enum ('pending', 'accepted', 'rejected', 'rework');

create table public.profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  role public.gbo_role not null default 'viewer',
  organization text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.assets (
  id uuid primary key default gen_random_uuid(),
  asset_code text not null unique,
  name text not null,
  asset_type text not null,
  status public.asset_status not null default 'inspection',
  address text not null default '',
  latitude double precision,
  longitude double precision,
  geometry_ref text,
  technical_data jsonb not null default '{}'::jsonb,
  commissioned_on date,
  last_inspection_at timestamptz,
  next_inspection_at timestamptz,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint valid_latitude check (latitude is null or latitude between -90 and 90),
  constraint valid_longitude check (longitude is null or longitude between -180 and 180)
);

create table public.inspections (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.assets(id) on delete restrict,
  inspector_id uuid not null references auth.users(id),
  checklist jsonb not null default '[]'::jsonb,
  measurements jsonb not null default '{}'::jsonb,
  result public.inspection_result not null default 'pending',
  quality_score numeric(5,2) check (quality_score is null or quality_score between 0 and 100),
  notes text not null default '',
  photo_refs text[] not null default '{}',
  inspected_at timestamptz not null default now(),
  reviewed_by uuid references auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.defects (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.assets(id) on delete restrict,
  inspection_id uuid references public.inspections(id) on delete set null,
  title text not null,
  description text not null default '',
  location_detail text not null default '',
  severity public.defect_severity not null default 'medium',
  status public.defect_status not null default 'open',
  assigned_to uuid references auth.users(id),
  due_date date,
  evidence_refs text[] not null default '{}',
  resolution_notes text not null default '',
  resolved_at timestamptz,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.work_orders (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.assets(id) on delete restrict,
  defect_id uuid references public.defects(id) on delete set null,
  title text not null,
  description text not null default '',
  work_type text not null default 'inspection',
  priority public.defect_severity not null default 'medium',
  status public.work_status not null default 'new',
  assigned_to uuid references auth.users(id),
  contractor_name text not null default '',
  due_date date,
  completion_notes text not null default '',
  evidence_refs text[] not null default '{}',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  closed_at timestamptz
);

-- Append-only audit trail: client users may read, but cannot update/delete history.
create table public.audit_events (
  id bigint generated always as identity primary key,
  actor_id uuid references auth.users(id),
  entity_type text not null,
  entity_id uuid,
  action text not null,
  before_data jsonb,
  after_data jsonb,
  created_at timestamptz not null default now()
);

create index assets_status_idx on public.assets(status);
create index inspections_asset_date_idx on public.inspections(asset_id, inspected_at desc);
create index defects_status_severity_idx on public.defects(status, severity);
create index defects_asset_idx on public.defects(asset_id);
create index work_orders_status_due_idx on public.work_orders(status, due_date);
create index work_orders_assignee_idx on public.work_orders(assigned_to);
create index audit_events_entity_idx on public.audit_events(entity_type, entity_id, created_at desc);

-- Helper functions use a fixed search_path to reduce search_path injection risk.
create or replace function public.current_gbo_role()
returns public.gbo_role
language sql stable security definer
set search_path = public, pg_temp
as $$
  select role from public.profiles where user_id = auth.uid()
$$;

create or replace function public.is_gbo_staff()
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select coalesce(public.current_gbo_role() in ('admin','engineer'), false)
$$;

alter table public.profiles enable row level security;
alter table public.assets enable row level security;
alter table public.inspections enable row level security;
alter table public.defects enable row level security;
alter table public.work_orders enable row level security;
alter table public.audit_events enable row level security;

-- Users may view profiles in the project; only admins can alter roles/profile records.
create policy "profiles read authenticated" on public.profiles
for select to authenticated using (true);
create policy "profiles admin write" on public.profiles
for all to authenticated
using (public.current_gbo_role() = 'admin')
with check (public.current_gbo_role() = 'admin');

create policy "assets read authenticated" on public.assets
for select to authenticated using (true);
create policy "assets staff manage" on public.assets
for all to authenticated using (public.is_gbo_staff())
with check (public.is_gbo_staff());

create policy "inspections read authenticated" on public.inspections
for select to authenticated using (true);
create policy "inspectors create inspection" on public.inspections
for insert to authenticated with check (inspector_id = auth.uid());
create policy "staff update inspection" on public.inspections
for update to authenticated using (public.is_gbo_staff())
with check (public.is_gbo_staff());

create policy "defects read authenticated" on public.defects
for select to authenticated using (true);
create policy "staff create defects" on public.defects
for insert to authenticated with check (public.is_gbo_staff() and created_by = auth.uid());
create policy "staff update defects" on public.defects
for update to authenticated using (public.is_gbo_staff())
with check (public.is_gbo_staff());

create policy "work orders read authenticated" on public.work_orders
for select to authenticated using (true);
create policy "staff create work orders" on public.work_orders
for insert to authenticated with check (public.is_gbo_staff() and created_by = auth.uid());
create policy "staff or assignee update work orders" on public.work_orders
for update to authenticated
using (public.is_gbo_staff() or assigned_to = auth.uid())
with check (public.is_gbo_staff() or assigned_to = auth.uid());

create policy "audit read admin" on public.audit_events
for select to authenticated using (public.current_gbo_role() = 'admin');
-- No authenticated INSERT/UPDATE/DELETE policy on audit_events by design.
-- Add server-side triggers / Edge Functions to append verified audit events.

-- IMPORTANT: create a trusted admin profile via a controlled server-side process.
-- Do not let a user self-assign the admin role from the frontend.
