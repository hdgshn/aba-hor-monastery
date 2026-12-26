-- ===========================================================================
-- migrate-login-domain.sql — move existing accounts to the new login domain
-- ---------------------------------------------------------------------------
-- The app derives a synthetic login address from the phone number:
--      p<phone>@abahor-monastery.org
-- The first build used @users.abahor.invalid, which Supabase rejects as a
-- reserved TLD (400 email_address_invalid). Any account created with the old
-- scheme — in particular the owner created by seed_owner.sql — must be moved
-- to the new one, otherwise its owner row is never found and the owner cannot
-- sign in at all.
--
-- What this file touches: ONLY the login address. No password, no profile, no
-- role, no row id. Safe to run twice: the second run finds nothing to change
-- and reports 0.
--
-- Run it in the Supabase SQL editor after grants.sql.
-- ===========================================================================

do $$
declare
  old_domain text := '@users.abahor.invalid';
  new_domain text := '@abahor-monastery.org';
  n_users int := 0;
  n_identity_data int := 0;
  n_provider_id int := 0;
begin
  -- 1) the account's own login address
  update auth.users
     set email = replace(email, old_domain, new_domain)
   where email like '%' || old_domain;
  get diagnostics n_users = row_count;

  -- 2) the email identity: GoTrue keeps the address inside identity_data,
  --    and auth.identities.email is generated from that field, so it follows.
  update auth.identities
     set identity_data = jsonb_set(
           identity_data,
           '{email}',
           to_jsonb(replace(identity_data ->> 'email', old_domain, new_domain))
         )
   where provider = 'email'
     and identity_data ->> 'email' like '%' || old_domain;
  get diagnostics n_identity_data = row_count;

  -- 3) provider_id. Depending on the GoTrue version it either holds the login
  --    address or the user id; the WHERE clause only matches the address form,
  --    so on versions that store the id this step simply does nothing.
  update auth.identities
     set provider_id = replace(provider_id, old_domain, new_domain)
   where provider = 'email'
     and provider_id like '%' || old_domain;
  get diagnostics n_provider_id = row_count;

  raise notice 'login domain rewritten: % auth.users, % identity_data, % provider_id',
    n_users, n_identity_data, n_provider_id;
end $$;

-- What the run should print: the NOTICE above with the number of rows it moved,
-- then this list of accounts. Every email must now end in @abahor-monastery.org
-- and the owner row must be there with email_confirmed_at filled in.
select u.id, u.email, u.email_confirmed_at, p.role, p.full_name
  from auth.users u
  left join public.profiles p on p.id = u.id
 order by u.created_at;

select user_id, provider, provider_id, identity_data ->> 'email' as identity_email
  from auth.identities
 where provider = 'email'
 order by user_id;
