-- Creates the first HR admin.
-- Only HR admins can add employees, so the very first one has to be made by hand.
-- Run this in the Supabase dashboard -> SQL Editor.
-- Replace the email, name and password below. Never commit a real password.

do $$
declare
  uid uuid := gen_random_uuid();
  admin_email text := 'admin@example.com';      -- CHANGE ME
  admin_name  text := 'Admin';                  -- CHANGE ME
  admin_pass  text := 'change-me-to-something-long';  -- CHANGE ME
  dept integer;
begin
  insert into auth.users (instance_id, id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, email_change, email_change_token_new, recovery_token)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated',
    lower(admin_email), extensions.crypt(admin_pass, extensions.gen_salt('bf')),
    now(), '{"provider":"email","providers":["email"]}', '{}', now(), now(), '', '', '', '');

  insert into auth.identities (id, user_id, provider_id, identity_data, provider,
    last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid, uid::text,
    jsonb_build_object('sub', uid::text, 'email', lower(admin_email), 'email_verified', true),
    'email', now(), now(), now());

  insert into public.departments (name) values ('HR')
  on conflict (name) do update set name = excluded.name
  returning department_id into dept;

  insert into public.employees (auth_user_id, full_name, email, role, department_id, join_date)
  values (uid, admin_name, lower(admin_email), 'hr_admin', dept, current_date);
end $$;
