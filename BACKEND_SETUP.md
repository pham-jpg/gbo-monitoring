# GBO Monitoring — Backend readiness & secure deployment

## Current state
The published GitHub Pages site is a static frontend/demo. Its existing modules use browser-local storage and sample records. This SQL file is a reviewed starter schema for a separate Supabase/PostgreSQL backend; it does **not** connect the live site by itself.

## Included database foundations
- User profiles and roles (admin / engineer / contractor / viewer)
- Asset registry with validated coordinate ranges and technical JSON fields
- Inspection records, checklists, measurements, review/acceptance metadata
- Defect lifecycle and assignment
- Maintenance work orders and deadlines
- Audit-event table, with client-side update/delete deliberately blocked
- Indexes for common dashboard and work-queue filters
- Row Level Security enabled for every table

## Safe setup path
1. Create a Supabase project dedicated to GBO Monitoring.
2. Review and apply `supabase/schema.sql` in the SQL Editor on a fresh project.
3. Configure Auth providers and invite users; do not allow public role selection or self-assignment of admin.
4. Create the first admin profile using a trusted server-side procedure, not from browser JavaScript.
5. Configure private Storage buckets for inspection evidence/photos and enforce user/project access rules.
6. Implement server-side audit triggers or Edge Functions; the audit table is intentionally not writable by ordinary client sessions.
7. Add a frontend adapter using the Supabase anon/public key only. Never put the service-role key, database password, or other privileged secret in GitHub Pages or client code.
8. Replace each LocalStorage workflow with authenticated reads/writes. Add migration/import, loading/error states, and a recovery plan before switching users.
9. Test RLS with separate admin, engineer, contractor, and viewer accounts. Confirm a contractor cannot edit assets or inspections outside assigned work.
10. Back up the database and test restore; review privacy, retention, and applicable engineering rules before production use.

## Security / engineering caveats
- The starter policies are a baseline, not a complete production security audit. They currently model one shared project; multi-project tenancy needs a project_id column and policy scoping.
- The inspection insert policy lets an authenticated user create an inspection under their own inspector_id; business approval and assignment rules must be enforced server-side.
- Storage rules, audit triggers, rate limits, email verification, MFA, and production HTTP security headers still need configuration.
- Do not use demo rainfall / blockage sliders as certified hydraulic calculations. Engineering formulas and design decisions require validated inputs, standards, and independent review.
- GitHub Pages can host the frontend but cannot run a private server or securely store privileged credentials. Use Supabase Edge Functions or a separate backend service for privileged operations.

## Suggested acceptance tests
- A viewer can read records but cannot create or modify them.
- A contractor can update only assigned work orders, not asset master data or inspection approvals.
- Engineers can create inspections and defects, with acceptance/rejection reviewed by an authorized role.
- A closed work order records completion evidence and reviewer.
- Export/backup and restore preserve IDs, timestamps, and relationships.
- No secrets appear in frontend source, built files, browser network logs, or repository history.
