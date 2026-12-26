-- ============================================================================
-- seed_owner.sql — create the website owner ONCE, securely.
-- ----------------------------------------------------------------------------
-- Run this in the Supabase SQL editor while signed in as the project owner
-- (service role), never from the public registration form. The public form can
-- only create student / servant accounts; nobody can choose "owner" there.
--
-- Replace the two values below before running. Use the same synthetic email
-- scheme the front end uses, so the owner can sign in with their phone:
--     phone 01012345678  ->  p01012345678@abahor-monastery.org
--
-- If an owner row already exists under the older @abahor-monastery.org scheme,
-- run supabase/migrate-login-domain.sql instead of re-seeding: it moves the
-- address without touching the password, profile or role.
-- ============================================================================

do $$
declare
  v_phone text := '01000000000';          -- <<< the owner's phone
  v_name  text := 'Website Owner';        -- <<< the owner's full name
  v_email text;
  v_uid   uuid;
begin
  v_email := 'p' || regexp_replace(v_phone, '\D', '', 'g') || '@abahor-monastery.org';

  if exists (select 1 from auth.users where email = v_email) then
    raise notice 'Owner already exists for %', v_email;
    return;
  end if;

  insert into auth.users (email, email_confirmed_at, raw_app_meta_data, raw_user_meta_data)
  values (v_email, now(), '{"provider":"email","providers":["email"]}'::jsonb,
          jsonb_build_object('full_name', v_name))
  returning id into v_uid;

  insert into public.profiles (id, full_name, phone, role, status)
  values (v_uid, v_name, v_phone, 'owner', 'active');

  insert into public.activity_log (actor_id, actor_name, action, section, details)
  values (v_uid, v_name, 'add', 'ownership', 'Owner account created by the secure seed procedure');
end $$;

-- Set the owner's password from the Supabase dashboard afterwards:
--   Authentication > Users > the owner row > Reset password
-- The owner then signs in with the phone number and that password.
