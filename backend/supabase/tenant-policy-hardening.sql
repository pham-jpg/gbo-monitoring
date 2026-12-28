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
