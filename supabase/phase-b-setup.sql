-- ============================================================================
--  دير القديس العظيم أباهور البهجوري — إعداد المرحلة ب في لصقة واحدة
--  Phase B setup — ONE PASTE. Run this once in the Supabase SQL editor.
-- ----------------------------------------------------------------------------
--  خطوات مرة واحدة فقط:
--  1) أنشئ مشروعًا جديدًا على supabase.com (الخطة المجانية تكفي للبداية).
--  2) من Project Settings > API انسخ: Project URL و anon public key.
--     لا ترسل service_role key لأي أحد ولا تضعها في أي ملف واجهة.
--  3) عدِّل القيمتين في نهاية هذا الملف (رقم هاتف المالك واسمه)، ثم الصق
--     الملف كله في SQL Editor واضغط Run.
--  4) من Authentication > Users افتح صف المالك (بريده p<رقم الهاتف>@users.abahor.invalid)
--     واضغط Reset password لتعيين كلمة مروره. بعدها يدخل برقم الهاتف وكلمة المرور.
--
--  Once-only steps:
--  1) Create a Supabase project.
--  2) Copy the Project URL and the anon public key (never the service_role key).
--  3) Edit the two owner values at the very bottom, paste this whole file into
--     the SQL editor, press Run.
--  4) Authentication > Users > the owner row > Reset password.
-- ============================================================================

-- ============================================================================
-- دير القديس العظيم أباهور البهجوري — Supabase schema (Phase B)
-- Monastery of Saint Abahor El-Bahgouri — database, roles, row level security
-- ----------------------------------------------------------------------------
-- Run order:  1) this file   2) seed_owner.sql (once, by the owner)
--
-- Design notes
--  * One account per person, keyed by phone. Supabase auth needs an email, so
--    the front end derives a deterministic synthetic address:
--        p<digits>@users.abahor.invalid        e.g. p01012345678@users.abahor.invalid
--    No SMS provider, no SMS cost, duplicates impossible. The real phone lives
--    in profiles.phone (unique).
--  * Roles are NEVER taken from the client. Every policy below reads the
--    caller's row from profiles. Hiding a button in the UI is not security.
--  * The owner and the priest are protected by triggers, not only by policies:
--    no client can delete them, change their role, or change their credentials.
--  * activity_log is append-only: no UPDATE/DELETE policy exists at all, and a
--    trigger blocks edits from any role.
-- ============================================================================

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------- enums -----
do $$ begin
  create type user_role as enum (
    'owner', 'priest', 'global_supervisor', 'stage_supervisor',
    'servant', 'parent', 'student'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type account_status as enum ('active', 'inactive', 'suspended');
exception when duplicate_object then null; end $$;

do $$ begin
  create type attendance_state as enum ('present', 'late', 'absent', 'excused');
exception when duplicate_object then null; end $$;

do $$ begin
  create type meeting_kind as enum ('sunday_school', 'servants');
exception when duplicate_object then null; end $$;

-- -------------------------------------------------------------- profiles ----
create table if not exists public.profiles (
  id            uuid primary key references auth.users (id) on delete restrict,
  full_name     text not null check (length(trim(full_name)) >= 3),
  phone         text not null unique check (phone ~ '^01[0125][0-9]{8}$'),
  role          user_role not null default 'student',
  status        account_status not null default 'active',
  -- students
  study_stage   text check (study_stage in ('primary','prep','secondary','university','graduate')),
  grade         text,
  -- servants
  service_stage text check (service_stage in ('primary','prep','secondary','university','graduates','other')),
  stage_id      uuid,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists public.stages (
  id          uuid primary key default gen_random_uuid(),
  name_ar     text not null,
  name_en     text not null,
  sort_order  int  not null default 0,
  supervisor_id uuid references public.profiles (id) on delete set null,
  created_at  timestamptz not null default now()
);

create table if not exists public.classes (
  id        uuid primary key default gen_random_uuid(),
  stage_id  uuid not null references public.stages (id) on delete cascade,
  name_ar   text not null,
  name_en   text not null,
  servant_id uuid references public.profiles (id) on delete set null
);

-- global supervisors: per-person granular permissions granted by the owner
create table if not exists public.supervisor_permissions (
  profile_id        uuid primary key references public.profiles (id) on delete cascade,
  can_view          boolean not null default true,
  can_add           boolean not null default false,
  can_edit          boolean not null default false,
  can_delete        boolean not null default false,
  can_manage_accounts    boolean not null default false,
  can_manage_supervisors boolean not null default false,
  can_view_reports       boolean not null default false,
  can_view_activity_log  boolean not null default false,
  granted_by uuid references public.profiles (id),
  granted_at timestamptz not null default now()
);

-- parents <-> children
create table if not exists public.parent_links (
  parent_id  uuid not null references public.profiles (id) on delete cascade,
  student_id uuid not null references public.profiles (id) on delete cascade,
  primary key (parent_id, student_id)
);

-- ------------------------------------------------------------- attendance ---
create table if not exists public.meetings (
  id         uuid primary key default gen_random_uuid(),
  kind       meeting_kind not null,
  title      text not null,
  stage_id   uuid references public.stages (id) on delete set null,
  class_id   uuid references public.classes (id) on delete set null,
  held_at    timestamptz not null,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

create table if not exists public.attendance (
  id         uuid primary key default gen_random_uuid(),
  meeting_id uuid not null references public.meetings (id) on delete cascade,
  person_id  uuid not null references public.profiles (id) on delete cascade,
  state      attendance_state not null,
  note       text,
  recorded_by uuid references public.profiles (id),
  recorded_at timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  unique (meeting_id, person_id)
);

-- --------------------------------------------------------------- content ----
create table if not exists public.posts (
  id         uuid primary key default gen_random_uuid(),
  category   text not null default 'news' check (category in ('news','announcement','stage','activity')),
  title_ar   text not null, title_en text,
  body_ar    text not null, body_en text,
  stage_id   uuid references public.stages (id) on delete set null,
  pinned     boolean not null default false,
  published  boolean not null default false,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

create table if not exists public.occasions (
  id        uuid primary key default gen_random_uuid(),
  title_ar  text not null, title_en text,
  starts_at timestamptz not null,
  ends_at   timestamptz,
  all_day   boolean not null default false,
  place     text
);

create table if not exists public.verses (
  id        uuid primary key default gen_random_uuid(),
  day       date not null unique,
  text_ar   text not null, text_en text,
  reference text not null
);

create table if not exists public.notifications (
  id         uuid primary key default gen_random_uuid(),
  user_id    uuid references public.profiles (id) on delete cascade,
  stage_id   uuid references public.stages (id) on delete cascade,
  audience   text not null default 'user' check (audience in ('user','stage','all')),
  type       text not null default 'system',
  title      text not null,
  body       text,
  read_at    timestamptz,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

-- Confession reminders store a schedule ONLY. No confession content, ever.
create table if not exists public.confession_reminders (
  user_id    uuid primary key references public.profiles (id) on delete cascade,
  enabled    boolean not null default false,
  frequency  text not null default 'weekly' check (frequency in ('weekly','biweekly','monthly','custom')),
  weekday    int check (weekday between 0 and 6),
  at_time    time,
  channel    text not null default 'in_app' check (channel in ('in_app','whatsapp')),
  updated_at timestamptz not null default now()
);

create table if not exists public.library_items (
  id         uuid primary key default gen_random_uuid(),
  category   text not null check (category in ('book','sermon','meditation','pdf','teaching','video','stage')),
  title_ar   text not null, title_en text,
  stage_id   uuid references public.stages (id) on delete set null,
  file_path  text, external_url text,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

create table if not exists public.competitions (
  id         uuid primary key default gen_random_uuid(),
  title_ar   text not null, title_en text,
  category   text not null default 'bible' check (category in ('bible','spiritual','teaching')),
  stage_id   uuid references public.stages (id) on delete set null,
  age_group  text,
  starts_at  timestamptz,
  created_by uuid references public.profiles (id),
  created_at timestamptz not null default now()
);

create table if not exists public.competition_entries (
  competition_id uuid not null references public.competitions (id) on delete cascade,
  student_id     uuid not null references public.profiles (id) on delete cascade,
  score          int,
  registered_at  timestamptz not null default now(),
  primary key (competition_id, student_id)
);

-- ------------------------------------------------------------ activity log --
create table if not exists public.activity_log (
  id         bigserial primary key,
  actor_id   uuid references public.profiles (id),
  actor_name text,
  action     text not null,
  section    text not null,
  target_id  text,
  details    text,
  created_at timestamptz not null default now()
);

-- ============================================================================
-- Helper functions (security definer so policies can read roles safely)
-- ============================================================================
create or replace function public.current_role_of() returns user_role
language sql stable security definer set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;

create or replace function public.is_owner() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'owner' from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.is_priest() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select role = 'priest' from public.profiles where id = auth.uid()), false);
$$;

create or replace function public.has_permission(perm text) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare r user_role; granted boolean;
begin
  select role into r from public.profiles where id = auth.uid();
  if r in ('owner','priest') then return true; end if;
  if r <> 'global_supervisor' then return false; end if;
  select case perm
           when 'view'              then sp.can_view
           when 'add'               then sp.can_add
           when 'edit'              then sp.can_edit
           when 'delete'            then sp.can_delete
           when 'manage_accounts'   then sp.can_manage_accounts
           when 'manage_supervisors'then sp.can_manage_supervisors
           when 'view_reports'      then sp.can_view_reports
           when 'view_activity_log' then sp.can_view_activity_log
         end
    into granted
    from public.supervisor_permissions sp where sp.profile_id = auth.uid();
  return coalesce(granted, false);
end $$;

create or replace function public.my_stage() returns uuid
language sql stable security definer set search_path = public as $$
  select stage_id from public.profiles where id = auth.uid();
$$;

-- ============================================================================
-- Protection triggers: owner and priest can never be deleted, demoted,
-- suspended, or have their credentials/role changed by anyone else.
-- ============================================================================
create or replace function public.protect_privileged_profiles() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.role in ('owner','priest') then
      raise exception 'This account is protected and cannot be deleted';
    end if;
    return old;
  end if;

  -- A plain account may edit its own name and phone, never its own role or
  -- status. Without this, any signed-in user could promote themselves to owner
  -- through the profiles_self_update policy.
  if not (public.is_owner() or public.is_priest() or public.has_permission('manage_accounts')) then
    if new.role is distinct from old.role then
      raise exception 'You cannot change a role';
    end if;
    if new.status is distinct from old.status then
      raise exception 'You cannot change an account status';
    end if;
  end if;

  if old.role = 'owner' then
    -- only the owner themself may change their own non-privileged fields
    if new.role <> 'owner' then
      raise exception 'The website owner cannot be demoted';
    end if;
    if new.status <> old.status and not public.is_owner() then
      raise exception 'The website owner account cannot be suspended';
    end if;
  end if;

  if old.role = 'priest' and new.role <> 'priest' then
    raise exception 'The priest account cannot be demoted';
  end if;

  if old.role in ('owner','priest') and old.id <> auth.uid() then
    if new.role <> old.role or new.status <> old.status then
      raise exception 'Protected account: role and status cannot be changed by another account';
    end if;
  end if;

  new.updated_at := now();
  return new;
end $$;

drop trigger if exists trg_protect_profiles on public.profiles;
create trigger trg_protect_profiles
before update or delete on public.profiles
for each row execute function public.protect_privileged_profiles();

-- activity_log is append-only
create or replace function public.block_log_mutation() returns trigger
language plpgsql as $$
begin
  raise exception 'The activity log is append-only';
end $$;

drop trigger if exists trg_block_log_update on public.activity_log;
create trigger trg_block_log_update
before update or delete on public.activity_log
for each row execute function public.block_log_mutation();

-- ============================================================================
-- Row level security
-- ============================================================================
alter table public.profiles               enable row level security;
alter table public.stages                 enable row level security;
alter table public.classes                enable row level security;
alter table public.supervisor_permissions enable row level security;
alter table public.parent_links           enable row level security;
alter table public.meetings               enable row level security;
alter table public.attendance             enable row level security;
alter table public.posts                  enable row level security;
alter table public.occasions              enable row level security;
alter table public.verses                 enable row level security;
alter table public.notifications          enable row level security;
alter table public.confession_reminders   enable row level security;
alter table public.library_items          enable row level security;
alter table public.competitions           enable row level security;
alter table public.competition_entries    enable row level security;
alter table public.activity_log           enable row level security;

-- profiles ------------------------------------------------------------------
drop policy if exists profiles_self_read on public.profiles;
create policy profiles_self_read on public.profiles
  for select using (
    id = auth.uid()
    or public.is_owner() or public.is_priest()
    or (public.has_permission('view') and role not in ('owner'))
    or (public.current_role_of() = 'stage_supervisor' and stage_id = public.my_stage())
    or (public.current_role_of() = 'parent' and id in (
          select student_id from public.parent_links where parent_id = auth.uid()))
  );

drop policy if exists profiles_self_update on public.profiles;
create policy profiles_self_update on public.profiles
  for update using (id = auth.uid() or public.is_owner() or public.is_priest()
                    or public.has_permission('manage_accounts'))
  with check (id = auth.uid() or public.is_owner() or public.is_priest()
              or public.has_permission('manage_accounts'));

drop policy if exists profiles_admin_insert on public.profiles;
create policy profiles_admin_insert on public.profiles
  for insert with check (id = auth.uid() or public.is_owner() or public.is_priest()
                         or public.has_permission('manage_accounts'));

drop policy if exists profiles_admin_delete on public.profiles;
create policy profiles_admin_delete on public.profiles
  for delete using (
    role not in ('owner','priest')
    and (public.is_owner() or public.is_priest() or public.has_permission('delete'))
  );

-- supervisor permissions: owner only (priest may read) ----------------------
drop policy if exists sup_perm_read on public.supervisor_permissions;
create policy sup_perm_read on public.supervisor_permissions
  for select using (profile_id = auth.uid() or public.is_owner() or public.is_priest());

drop policy if exists sup_perm_write on public.supervisor_permissions;
create policy sup_perm_write on public.supervisor_permissions
  for all using (public.is_owner()) with check (public.is_owner());

-- stages / classes ----------------------------------------------------------
drop policy if exists stages_read on public.stages;
create policy stages_read on public.stages for select using (auth.uid() is not null);
drop policy if exists stages_write on public.stages;
create policy stages_write on public.stages for all
  using (public.is_owner() or public.is_priest() or public.has_permission('edit'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('edit'));

drop policy if exists classes_read on public.classes;
create policy classes_read on public.classes for select using (auth.uid() is not null);
drop policy if exists classes_write on public.classes;
create policy classes_write on public.classes for all
  using (public.is_owner() or public.is_priest() or public.has_permission('edit'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('edit'));

-- parent links --------------------------------------------------------------
drop policy if exists parent_links_read on public.parent_links;
create policy parent_links_read on public.parent_links
  for select using (parent_id = auth.uid() or student_id = auth.uid()
                    or public.is_owner() or public.is_priest()
                    or public.current_role_of() = 'stage_supervisor');
drop policy if exists parent_links_write on public.parent_links;
create policy parent_links_write on public.parent_links for all
  using (public.is_owner() or public.is_priest() or public.has_permission('manage_accounts'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('manage_accounts'));

-- meetings ------------------------------------------------------------------
drop policy if exists meetings_read on public.meetings;
create policy meetings_read on public.meetings for select using (auth.uid() is not null);
drop policy if exists meetings_write on public.meetings;
create policy meetings_write on public.meetings for all
  using (public.is_owner() or public.is_priest()
         or public.current_role_of() in ('global_supervisor','stage_supervisor','servant'))
  with check (public.is_owner() or public.is_priest()
         or public.current_role_of() in ('global_supervisor','stage_supervisor','servant'));

-- attendance: two independent registers, both keyed by meetings.kind ---------
drop policy if exists attendance_read on public.attendance;
create policy attendance_read on public.attendance for select using (
  public.is_owner() or public.is_priest() or public.has_permission('view')
  or person_id = auth.uid()
  or person_id in (select student_id from public.parent_links where parent_id = auth.uid())
  or (public.current_role_of() = 'stage_supervisor')
);

drop policy if exists attendance_write on public.attendance;
create policy attendance_write on public.attendance for all using (
  public.is_owner() or public.is_priest()
  or public.current_role_of() in ('global_supervisor','stage_supervisor','servant')
) with check (
  public.is_owner() or public.is_priest()
  or public.current_role_of() in ('global_supervisor','stage_supervisor','servant')
);

-- content -------------------------------------------------------------------
drop policy if exists posts_read on public.posts;
create policy posts_read on public.posts for select using (
  (published and auth.uid() is not null) or public.is_owner() or public.is_priest()
  or public.has_permission('edit')
);
drop policy if exists posts_write on public.posts;
create policy posts_write on public.posts for all
  using (public.is_owner() or public.is_priest() or public.has_permission('add'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('add'));

drop policy if exists occasions_read on public.occasions;
create policy occasions_read on public.occasions for select using (true);
drop policy if exists occasions_write on public.occasions;
create policy occasions_write on public.occasions for all
  using (public.is_owner() or public.is_priest() or public.has_permission('edit'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('edit'));

drop policy if exists verses_read on public.verses;
create policy verses_read on public.verses for select using (true);
drop policy if exists verses_write on public.verses;
create policy verses_write on public.verses for all
  using (public.is_owner() or public.is_priest() or public.has_permission('edit'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('edit'));

-- notifications: own rows, or created by staff for their audience ------------
drop policy if exists notifications_read on public.notifications;
create policy notifications_read on public.notifications for select using (
  user_id = auth.uid() or audience = 'all'
  or (audience = 'stage' and stage_id = public.my_stage())
  or public.is_owner() or public.is_priest() or public.has_permission('view')
);
drop policy if exists notifications_update on public.notifications;
create policy notifications_update on public.notifications for update
  using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists notifications_insert on public.notifications;
create policy notifications_insert on public.notifications for insert with check (
  public.is_owner() or public.is_priest() or public.has_permission('add')
  or public.current_role_of() = 'stage_supervisor'
);

-- confession reminders: strictly the owner of the row. No staff access.
drop policy if exists confession_self on public.confession_reminders;
create policy confession_self on public.confession_reminders for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- library / competitions ----------------------------------------------------
drop policy if exists library_read on public.library_items;
create policy library_read on public.library_items for select using (auth.uid() is not null);
drop policy if exists library_write on public.library_items;
create policy library_write on public.library_items for all
  using (public.is_owner() or public.is_priest() or public.has_permission('add'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('add'));

drop policy if exists competitions_read on public.competitions;
create policy competitions_read on public.competitions for select using (auth.uid() is not null);
drop policy if exists competitions_write on public.competitions;
create policy competitions_write on public.competitions for all
  using (public.is_owner() or public.is_priest() or public.has_permission('add'))
  with check (public.is_owner() or public.is_priest() or public.has_permission('add'));

drop policy if exists entries_read on public.competition_entries;
create policy entries_read on public.competition_entries for select using (
  student_id = auth.uid() or public.is_owner() or public.is_priest()
  or public.has_permission('view')
);
drop policy if exists entries_write on public.competition_entries;
create policy entries_write on public.competition_entries for all
  using (student_id = auth.uid() or public.is_owner() or public.is_priest()
         or public.has_permission('edit'))
  with check (student_id = auth.uid() or public.is_owner() or public.is_priest()
         or public.has_permission('edit'));

-- activity log: read for owner, priest, and supervisors the owner authorises.
-- No update/delete policy exists; a trigger blocks mutation as well.
drop policy if exists activity_read on public.activity_log;
create policy activity_read on public.activity_log for select using (
  public.is_owner() or public.is_priest() or public.has_permission('view_activity_log')
);
drop policy if exists activity_insert on public.activity_log;
create policy activity_insert on public.activity_log for insert with check (auth.uid() is not null);

-- ============================================================================
-- Audit helper: call after any administrative write.
-- ============================================================================
create or replace function public.log_activity(p_action text, p_section text,
                                               p_target text default null, p_details text default null)
returns void language sql security definer set search_path = public as $$
  insert into public.activity_log (actor_id, actor_name, action, section, target_id, details)
  values (auth.uid(), (select full_name from public.profiles where id = auth.uid()),
          p_action, p_section, p_target, p_details);
$$;

-- Dashboard view used by the priest dashboard
create or replace view public.v_dashboard_stats as
select
  (select count(*) from public.profiles)                                        as users,
  (select count(*) from public.profiles where role = 'servant')                 as servants,
  (select count(*) from public.profiles where role = 'student')                 as students,
  (select count(*) from public.profiles where role = 'parent')                  as parents,
  (select count(*) from public.stages)                                          as stages,
  (select count(*) from public.attendance a join public.meetings m on m.id = a.meeting_id
     where m.held_at::date = current_date and a.state = 'present')              as present_today,
  (select count(*) from public.attendance a join public.meetings m on m.id = a.meeting_id
     where m.held_at::date = current_date and a.state = 'absent')               as absent_today,
  (select count(*) from public.attendance a join public.meetings m on m.id = a.meeting_id
     where m.held_at::date = current_date and a.state = 'late')                 as late_today;


-- ============================================================================
-- PART 2 — owner bootstrap (edit the two values below before running)
-- ============================================================================

-- ============================================================================
-- seed_owner.sql — create the website owner ONCE, securely.
-- ----------------------------------------------------------------------------
-- Run this in the Supabase SQL editor while signed in as the project owner
-- (service role), never from the public registration form. The public form can
-- only create student / servant accounts; nobody can choose "owner" there.
--
-- Replace the two values below before running. Use the same synthetic email
-- scheme the front end uses, so the owner can sign in with their phone:
--     phone 01012345678  ->  p01012345678@users.abahor.invalid
-- ============================================================================

do $$
declare
  v_phone text := '01000000000';          -- <<< the owner's phone
  v_name  text := 'Website Owner';        -- <<< the owner's full name
  v_email text;
  v_uid   uuid;
begin
  v_email := 'p' || regexp_replace(v_phone, '\D', '', 'g') || '@users.abahor.invalid';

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
