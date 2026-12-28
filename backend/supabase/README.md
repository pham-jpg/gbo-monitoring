# Backend foundation (Supabase)

This folder contains a first-pass PostgreSQL schema for evolving GBO Monitoring into a multi-user application.

## Included
- Auth-linked profiles and pending/inspector/contractor/manager roles
- Facilities, inspections, defects, and audit events
- Row Level Security policies and manager role approval RPC
- Standalone account/access console preview (`admin.html`)
- Authenticated shared-data dashboard preview (`shared-dashboard.html`)
- Dashboard data adapter (`gbo-data-adapter.js`) for shared facility/inspection/defect reads and permitted inserts

## Setup in a disposable Supabase staging project
1. Create a Supabase project and open SQL Editor.
2. Review and apply `schema.sql`.
3. Review and apply `audit-triggers.sql`.
4. Review and apply `manager-approval.sql`.
5. Review and apply `security-hardening.sql`; it replaces selected policies and removes broad update grants.
6. Review and apply `rls-recursion-fix.sql` after the hardening patch to avoid a recursive profiles-policy lookup.
7. Apply `tenant-policy-hardening.sql` after the recursion fix; review the organization model and test matrix before enabling users.
8. Create a trusted manager account in Supabase Auth. As project owner, set its profile role to manager in SQL Editor using its Auth UUID.
9. Set the project URL and public anon/publishable key in `config.js`. This is public browser config; never expose service_role credentials.
10. Serve `admin.html` and `shared-dashboard.html` over a local/web HTTP server (not `file://`).
11. Sign in on the shared dashboard and verify facilities, inspections, and defects are returned according to RLS.
12. Test with pending, inspector, contractor organization A, contractor organization B, and manager accounts.

## Adapter API
Import from `gbo-data-adapter.js` in a JavaScript module:
- `backendStatus()`: configured state and mode message
- `loadDashboardData()`: authenticated profile, RLS-filtered facilities, inspections, defects
- `addFacility(facility)`: inserts a facility for inspector/manager roles
- `addInspection(inspection)`: inserts an inspection for the signed-in user
- `addDefect(defect)`: reports a defect for the signed-in user
- `getFacilityDetails(id)`: loads one facility and its inspection/defect history

The adapter deliberately does not enable arbitrary status/acceptance updates: hardened SQL revokes direct browser UPDATE on inspections and defects. Add a reviewed RPC/server-side workflow before exposing those operations in the dashboard.

## Security / limitations
- The original `index.html` still uses a demo browser PIN/role gate and is not connected to Supabase. It is not production authentication.
- `admin.html` is a standalone auth and manager-approval preview; `shared-dashboard.html` is an authenticated read-only data preview. Neither replaces the main site's demo login or its localStorage dashboard yet.
- The base schema and migrations are not production-ready until SQL execution and RLS tests pass on a real staging project.
- Contractors are scoped by matching their profile organization to facility contractor_org. Verify actual organization naming and assignments.
- Managers can assign roles through `manager_set_user_role`; the database RPC checks manager status and blocks self-promotion.
- Keep storage buckets private, validate uploads, configure backups/monitoring, and review audit data retention.
- No Supabase credentials, production data, or PIN secrets are included in this repository.
