-- ===========================================================================
-- grants.sql — table/function privileges for the monastery platform
-- ---------------------------------------------------------------------------
-- Row Level Security decides which ROWS a role may see. It does not give the
-- role the right to touch the table at all. Without the GRANTs below, every
-- request from the app fails with:
--     42501  permission denied for table profiles
-- even though the schema and all 34 RLS policies exist.
--
-- Paste this file in the Supabase SQL editor once, after schema.sql. It is
-- idempotent: running it again changes nothing.
-- ===========================================================================

-- the API roles must be able to resolve objects in the public schema
grant usage on schema public to anon, authenticated;

-- signed-in users: full DML on every table; RLS still filters rows
grant select, insert, update, delete on all tables in schema public to authenticated;

-- the public (signed-out) site reads only the two public content tables.
-- Both policies are `using (true)`, so these rows are meant to be public.
grant select on public.occasions to anon;
grant select on public.verses to anon;

-- identity columns and helper functions
grant usage, select on all sequences in schema public to authenticated;
grant execute on all functions in schema public to anon, authenticated;

-- keep the same privileges for anything added later
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
alter default privileges in schema public grant usage, select on sequences to authenticated;
alter default privileges in schema public grant execute on functions to anon, authenticated;

-- proof of the fix: this must return 15 (or more) rows, not an error
select table_name, privilege_type
from information_schema.role_table_grants
where grantee = 'authenticated' and table_schema = 'public'
order by table_name, privilege_type;
