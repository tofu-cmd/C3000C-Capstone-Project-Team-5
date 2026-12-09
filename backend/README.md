# Backend (Supabase)

The database lives in the Supabase project **hr-gamify** (`pvmcvcaketqqugbpqyco`).
There is no server to run: the React app talks to Supabase directly, and the
access rules in the database decide who can see what.

## Files

| File | What it is |
| --- | --- |
| `supabase/migrations/20261208044819_hr_engage_initial_schema.sql` | Creates all 18 tables from the ERD |
| `supabase/migrations/20261208131319_hr_engage_rls_policies.sql` | Access rules (Row Level Security) + drops `employees.password_hash` |
| `supabase/create_first_admin.sql` | Template to create the first HR admin by hand |
| `.env.example` | URL + publishable key for the React app |

Both migrations have **already been applied** to hr-gamify. Only run them yourself
if you're setting up a fresh Supabase project, and run them in filename order.

## Connecting from React

1. Copy `backend/.env.example` to `.env` in the project root.
2. Create the client once, e.g. `src/supabase.js`:

   ```js
   import { createClient } from '@supabase/supabase-js'

   export const supabase = createClient(
     import.meta.env.VITE_SUPABASE_URL,
     import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY,
   )
   ```

3. Log in, then query:

   ```js
   await supabase.auth.signInWithPassword({ email, password })
   const { data, error } = await supabase.from('badges').select('*')
   ```

**Nothing is readable unless you're logged in.** A logged-out query returns an empty list, not an error.

## Who can see what

| Data | Read | Write |
| --- | --- | --- |
| departments, teams, levels, badges, reward, courses, wellness_challenges, employee_badges | any logged-in user | HR only |
| employees (directory) | any logged-in user | HR only |
| notifications | yourself (HR: all) | mark your own as read; HR creates |
| point_transactions | yourself, your manager, HR | HR only |
| employee_courses, employee_wellness | yourself, your manager, HR | enrol / update yourself; HR |
| quiz_attempts | yourself, your manager, HR | submit your own |
| forum, recognition | any logged-in user | post as yourself |
| payslip | yourself, HR (**not** your manager) | HR only |
| leave | yourself, your manager, HR | apply yourself; manager/HR update |

"Manager" means the employee's `manager_id` points to you.

## Adding a user

1. HR creates the login: Supabase dashboard → Authentication → Users → Add user.
2. HR inserts the `employees` row with `auth_user_id` = that user's UID.

The very first HR admin has to be made with `supabase/create_first_admin.sql`,
because only HR admins are allowed to add employees.

## Changes from the ERD

- All names are lowercase (`Reward` → `reward`, `RewardName` → `reward_name`, `Forum [formerly participation]` → `forum`).
- Typos fixed: `transcation_type` → `transaction_type`, `employe_id` → `employee_id`.
- `employees.password_hash` removed — Supabase Auth stores passwords. Added `employees.auth_user_id`.
- `point_transactions.source_id` added so you can tell which quiz/challenge gave the points.
- `payslip.amount` is `numeric(12,2)` (INT can't hold cents).
- Checks added: progress 0–100, earned points > 0 / spent points < 0, end date ≥ start date, no self-kudos, no self-manager, no double enrolment.
- `forum.activity_id` has no foreign key — the ERD has no activities table.

## Known gaps

- Employees can set their own course/wellness progress, so it can be faked from the browser console.
- Only HR can insert points, so finishing a course doesn't award points automatically yet. This needs a database function/trigger.
- `leave` has no approval status column.
