# Backend foundation (Supabase)

This folder contains a first-pass PostgreSQL schema for evolving GBO Monitoring into a multi-user application.

## Included
- Auth-linked profiles and pending/inspector/contractor/manager roles
- Facilities, inspections, defects, and audit events
- Row Level Security policies and manager role approval RPC
- Standalone account/access console preview (`admin.html`)

## Setup in a disposable Supabase staging project
1. Create a Supabase project and open SQL Editor.
2. Review and apply `schema.sql`.
3. Review and apply `audit-triggers.sql`.
4. Review and apply `manager-approval.sql`.
5. Review and apply `security-hardening.sql`; it replaces selected policies and removes broad update grants.
6. Review and apply `rls-recursion-fix.sql` after the hardening patch to avoid a recursive profiles-policy lookup.
7. Apply `tenant-policy-hardening.sql` after the recursion fix; review the organization model and test matrix before enabling users.
8. Create a trusted manager account in Supabase Auth. As project owner, set its profile role to manager in SQL Editor using its Auth UUID.
9. Replace the placeholder Supabase URL and public anon/publishable key in `client.js`. Never expose service_role credentials.
10. Serve `admin.html` over a local/web HTTP server (not file://), sign in and test profile status/manager queue.
11. Test with pending, inspector, contractor organization A, contractor organization B, and manager accounts.

## Security / limitations
- The original `index.html` still uses a demo browser PIN/role gate and is not connected to Supabase. It is not production authentication.
- `admin.html` is a standalone auth and manager-approval preview; it does not yet replace the main site's login or dashboard.
- The base schema and migrations are not production-ready until SQL execution and RLS tests pass on a real staging project. Apply `tenant-policy-hardening.sql` last to narrow contractor inspection visibility and defect reporting to matching facility organizations.
- Contractors are scoped by matching their profile organization to facility contractor_org. This is a simple tenant model; verify actual organization naming and assignments.
- The hardening patch intentionally revokes direct UPDATE on inspections and defects until safe field-level workflows are implemented. Use a reviewed server-side workflow or carefully designed grants for status/acceptance changes.
- Managers can assign roles through `manager_set_user_role`; the database RPC checks manager status and blocks self-promotion.
- Keep storage buckets private, validate uploads, configure backups/monitoring, and review audit data retention.
- No Supabase credentials, production data, or PIN secrets are included in this repository.

## Client adapter
`client.js` provides Supabase Auth, profile/facility reads, inspection/defect creation, manager profile listing and role assignment. Configure its placeholder values before use.
