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
4. Configure Auth and a trusted administrator process to create profiles and assign roles.
5. Test RLS with role-specific accounts.
6. Only then integrate the frontend using the public anon key and authenticated sessions.

The schema intentionally does not seed demo PINs, users, or fake facility records.
