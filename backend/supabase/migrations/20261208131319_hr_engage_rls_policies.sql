-- HR Engage access rules (RLS policies) for a React frontend.
-- Logged-in users only; anon gets nothing.

-- FIX: Supabase Auth already stores passwords. Leaving this column readable
-- from the browser would be a leak, and nothing ever fills it in.
alter table public.employees drop column password_hash;

-- Helper functions live in a private schema so they can't be called over the API.
create schema if not exists private;
grant usage on schema private to authenticated;

create or replace function private.my_employee_id()
returns integer language sql stable security definer set search_path = ''
as $$
  select employee_id from public.employees
  where auth_user_id = (select auth.uid()) and status = 'active'
$$;

create or replace function private.is_hr()
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.employees
    where auth_user_id = (select auth.uid()) and role = 'hr_admin' and status = 'active'
  )
$$;

-- true if the logged-in user is the direct manager of employee `emp`
create or replace function private.manages(emp integer)
returns boolean language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.employees e
    where e.employee_id = emp
      and e.manager_id = (select private.my_employee_id())
  )
$$;

-- "me, my manager, or HR" check used by personal tables
create or replace function private.can_see_employee(emp integer)
returns boolean language sql stable security definer set search_path = ''
as $$
  select emp = (select private.my_employee_id())
      or (select private.is_hr())
      or private.manages(emp)
$$;

grant execute on all functions in schema private to authenticated;
revoke execute on all functions in schema private from anon, public;

-- ========== CATALOG TABLES: everyone reads, HR writes ==========
do $$
declare t text;
begin
  foreach t in array array['departments','teams','levels','badges','reward',
                           'courses','wellness_challenges','employee_badges']
  loop
    execute format('create policy "logged-in users can read" on public.%I for select to authenticated using (true)', t);
    execute format('create policy "hr can insert" on public.%I for insert to authenticated with check ((select private.is_hr()))', t);
    execute format('create policy "hr can update" on public.%I for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()))', t);
    execute format('create policy "hr can delete" on public.%I for delete to authenticated using ((select private.is_hr()))', t);
  end loop;
end $$;

-- ========== EMPLOYEES: company directory readable, only HR edits ==========
-- (Employees can't edit their own row, otherwise they could make themselves hr_admin.)
create policy "logged-in users can read directory" on public.employees
  for select to authenticated using (true);
create policy "hr can insert" on public.employees
  for insert to authenticated with check ((select private.is_hr()));
create policy "hr can update" on public.employees
  for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()));
create policy "hr can delete" on public.employees
  for delete to authenticated using ((select private.is_hr()));

-- ========== NOTIFICATIONS: your own only ==========
create policy "see own notifications" on public.notifications
  for select to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr()));
create policy "mark own as read" on public.notifications
  for update to authenticated
  using (employee_id = (select private.my_employee_id()))
  with check (employee_id = (select private.my_employee_id()));
create policy "hr can insert" on public.notifications
  for insert to authenticated with check ((select private.is_hr()));
create policy "delete own or hr" on public.notifications
  for delete to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr()));

-- ========== POINTS: read me/manager/hr, ONLY HR writes ==========
-- (If employees could insert, they'd just give themselves a million points.)
create policy "see own, team, or all if hr" on public.point_transactions
  for select to authenticated using ((select private.can_see_employee(employee_id)));
create policy "hr can insert" on public.point_transactions
  for insert to authenticated with check ((select private.is_hr()));
create policy "hr can update" on public.point_transactions
  for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()));
create policy "hr can delete" on public.point_transactions
  for delete to authenticated using ((select private.is_hr()));

-- ========== COURSES + WELLNESS ENROLMENT: enrol/update yourself ==========
do $$
declare t text;
begin
  foreach t in array array['employee_courses','employee_wellness']
  loop
    execute format('create policy "see own, team, or all if hr" on public.%I for select to authenticated using ((select private.can_see_employee(employee_id)))', t);
    execute format('create policy "enrol yourself or hr" on public.%I for insert to authenticated with check (employee_id = (select private.my_employee_id()) or (select private.is_hr()))', t);
    execute format('create policy "update own progress or hr" on public.%I for update to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr())) with check (employee_id = (select private.my_employee_id()) or (select private.is_hr()))', t);
    execute format('create policy "hr can delete" on public.%I for delete to authenticated using ((select private.is_hr()))', t);
  end loop;
end $$;

-- ========== QUIZ ATTEMPTS: tied to your enrolment ==========
create policy "see own, team, or all if hr" on public.quiz_attempts
  for select to authenticated using (exists (
    select 1 from public.employee_courses ec
    where ec.employee_course_id = quiz_attempts.employee_course_id
      and (select private.can_see_employee(ec.employee_id))));
create policy "submit own attempt" on public.quiz_attempts
  for insert to authenticated with check (exists (
    select 1 from public.employee_courses ec
    where ec.employee_course_id = quiz_attempts.employee_course_id
      and ec.employee_id = (select private.my_employee_id())));
create policy "hr can update" on public.quiz_attempts
  for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()));
create policy "hr can delete" on public.quiz_attempts
  for delete to authenticated using ((select private.is_hr()));

-- ========== FORUM: everyone reads, you edit your own ==========
create policy "logged-in users can read" on public.forum
  for select to authenticated using (true);
create policy "post as yourself" on public.forum
  for insert to authenticated with check (employee_id = (select private.my_employee_id()));
create policy "edit own or hr" on public.forum
  for update to authenticated
  using (employee_id = (select private.my_employee_id()) or (select private.is_hr()))
  with check (employee_id = (select private.my_employee_id()) or (select private.is_hr()));
create policy "delete own or hr" on public.forum
  for delete to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr()));

-- ========== RECOGNITION (kudos wall): everyone reads, send as yourself ==========
create policy "logged-in users can read" on public.recognition
  for select to authenticated using (true);
create policy "send kudos as yourself" on public.recognition
  for insert to authenticated with check (sender_employee_id = (select private.my_employee_id()));
create policy "hr can update" on public.recognition
  for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()));
create policy "delete own sent or hr" on public.recognition
  for delete to authenticated using (sender_employee_id = (select private.my_employee_id()) or (select private.is_hr()));

-- ========== PAYSLIP: you + HR only (NOT your manager) ==========
create policy "see own or hr" on public.payslip
  for select to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr()));
create policy "hr can insert" on public.payslip
  for insert to authenticated with check ((select private.is_hr()));
create policy "hr can update" on public.payslip
  for update to authenticated using ((select private.is_hr())) with check ((select private.is_hr()));
create policy "hr can delete" on public.payslip
  for delete to authenticated using ((select private.is_hr()));

-- ========== LEAVE: apply yourself; you/manager/HR can see ==========
create policy "see own, team, or all if hr" on public.leave
  for select to authenticated using ((select private.can_see_employee(employee_id)));
create policy "apply for yourself" on public.leave
  for insert to authenticated with check (employee_id = (select private.my_employee_id()) or (select private.is_hr()));
create policy "manager or hr can update" on public.leave
  for update to authenticated
  using ((select private.is_hr()) or private.manages(employee_id))
  with check ((select private.is_hr()) or private.manages(employee_id));
create policy "delete own or hr" on public.leave
  for delete to authenticated using (employee_id = (select private.my_employee_id()) or (select private.is_hr()));
