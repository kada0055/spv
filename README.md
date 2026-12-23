# spv

## Supabase setup

1. In **Authentication → Users**, verify the teacher/admin account exists with UUID `3d9a5566-fe64-4c4d-b091-4ffb3e92ef82`.
2. In Supabase, open **SQL Editor** and run [`supabase-setup.sql`](./supabase-setup.sql).
   The script configures the poll and the shared schedule data for all six classes. Run the updated script again when applying schedule schema changes.
3. Open [`skumtomte.html`](./skumtomte.html) and use that account to sign in under **Lärarläge**.
4. If this browser already has votes saved locally, sign in and use **Importera lokala röster** to transfer missing votes to Supabase.

The Supabase publishable key in the page is intended to be public. Row-level security lets anyone read and submit votes, but only UUIDs added to `skumtomte_admins` can change settings, reset votes, or manage class schedules. Do not put a `service_role` or secret key in the page.