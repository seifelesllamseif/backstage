-- Skill Tree plugin. Branches are derived from existing data (done tasks and
-- their labels), so the only state stored here is what has no other home:
-- each member's opt-ins and their private habits.
--
-- Tenancy is app-level: server.ts reaches these tables only through the
-- service-role client and scopes every query by company_id. RLS is on with
-- no policies so the public anon key can't read or write them.

create table if not exists public.tree_members (
  member_id uuid primary key,
  company_id uuid not null,
  -- Show my tree in the team garden.
  in_garden boolean not null default false,
  -- Let anyone with the link see my tree (skills only, never habits).
  is_public boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists tree_members_company_idx on public.tree_members (company_id);

create table if not exists public.tree_habits (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  member_id uuid not null,
  name text not null check (char_length(name) between 1 and 40),
  color text not null,
  created_at timestamptz not null default now(),
  archived_at timestamptz
);
create index if not exists tree_habits_member_idx on public.tree_habits (company_id, member_id);

create table if not exists public.tree_habit_checks (
  habit_id uuid not null references public.tree_habits (id) on delete cascade,
  company_id uuid not null,
  member_id uuid not null,
  -- The member's local calendar day, as the app saw it.
  day date not null,
  primary key (habit_id, day)
);
create index if not exists tree_habit_checks_member_idx on public.tree_habit_checks (company_id, member_id, day);

alter table public.tree_members enable row level security;
alter table public.tree_habits enable row level security;
alter table public.tree_habit_checks enable row level security;
