# Backend foundation (Supabase)

This folder contains a first-pass PostgreSQL schema for evolving the GBO monitoring demo into a multi-user application with persistent records.

## Included
- Auth-linked user profiles and roles (inspector, contractor, manager)
- Facilities / infrastructure assets with status, progress, and map coordinates
- Inspection records with checklist and test-result JSON
- Defect lifecycle, severity, assignment, photo references, and due dates
- Audit-event table
- Initial Row Level Security policies

## Important security notes
- This is a schema foundation, not a production-ready backend.
- Do not put Supabase service-role keys, database credentials, or real user secrets in frontend HTML/JavaScript.
- The current static demo's browser-side PIN gate is not real authentication. Replace it with Supabase Auth or another server-backed identity provider before using real project data.
- Role provisioning and audit-event creation must be implemented in a trusted server-side workflow. Do not let users set their own role from the client.
- Review and test every RLS policy with separate inspector, contractor, and manager accounts before real deployment.
- File uploads should use private storage buckets and access-controlled signed URLs; the schema stores references only.
- Back up data and configure monitoring before production use.

## Setup
1. Create a Supabase project.
2. Open its SQL Editor and review schema.sql.
3. Apply the schema to a fresh project.
4. New Auth users are automatically provisioned with a `pending` profile by the database trigger in `schema.sql`; users cannot select their own role.
5. Configure a trusted manager/admin workflow to approve users and assign `inspector`, `contractor`, or `manager`. Do not expose role updates to browser clients.
6. Test RLS with separate pending, inspector, contractor, and manager accounts.
7. Only then integrate the frontend using the public anon key and authenticated sessions.

The schema intentionally does not seed demo PINs, users, or fake facility records.

## Browser integration starter
- `client.js` provides Supabase Auth sign-in/sign-out, profile lookup, facility reads, inspection creation, and defect reporting.
- `admin.html` is a standalone account/access console preview. It includes sign-up/sign-in, profile status, and a manager-only approval table calling the secured RPC.
- The console is not linked from the live `index.html` and does not replace the existing demo login.
- The adapter currently contains placeholders. Replace the URL and public anon/publishable key with values from Supabase Project Settings before opening the console.
- Supabase Auth email confirmation may require the user to confirm email and then sign in separately.
- The public key is safe to expose only when RLS is correctly enabled and policies are tested. Never expose a service-role key.
- Keep a separate staging deployment and test login, session expiry, forbidden role changes, read/write access, and sign-out before merging into main.

## Audit trigger migration
- After `schema.sql`, review and apply `audit-triggers.sql` to add DB-side row change logging for facilities, inspections, and defects.
- Audit rows are written by a `SECURITY DEFINER` trigger function; clients have no direct insert/update/delete grants on `audit_events`.
- The current trigger stores before/after row JSON. Review data minimization and retention requirements before production; consider excluding photo URLs or other sensitive columns if the schema grows.
- Verify `auth.uid()` is populated for normal authenticated requests and define how trusted admin/service operations are attributed.
- This migration is a starting point and must be tested in a disposable Supabase project before production.

## Auth profile bootstrap
- Supabase Auth sign-up may require email confirmation depending on project settings. Do not assume a session exists immediately after sign-up.
- The schema now creates the matching `profiles` row automatically through a reviewed database trigger and assigns the `pending` role. Never accept a client-supplied role during sign-up.
- Every new profile starts with the least-privileged `pending` role. A trusted manager/admin workflow must approve the account and assign a working role before access to operational records is granted.
- Manager creation and role assignment should be performed by a trusted administrator process. Test login, profile provisioning, email verification, and role access before integrating the static frontend.

## Manager approval workflow
1. Apply `manager-approval.sql` after the base schema and audit triggers.
2. Create the first trusted manager account through Supabase Auth.
3. In the Supabase SQL Editor (project-owner context), set that account's profile role to `manager` using its Auth UUID. This bootstrap is intentionally not exposed to the client.
4. Sign in as the manager and use the standalone `admin.html` console to list accounts.
5. Assign an approved role in the console; it calls `setUserRole(userId, role)` and the database RPC checks the caller's manager role and disallows self-promotion.
6. Verify a pending user cannot read facilities/inspections/defects, and verify non-managers cannot list profiles or invoke role assignment.

The approval helpers and console are integration groundwork only; the current `index.html` still has its demo role/PIN UI and is not yet wired to Supabase. Do not treat the browser PIN dialog as production access control.
