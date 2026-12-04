-- Self-logged growth, for people with no task board (the hosted, personal
-- Grove). A goal is a branch; each step logged against it is a leaf. Team
-- members can use them too, next to their task branches.
--
-- Same tenancy rule as 0001: service-role only, scoped by company_id, RLS on
-- with no policies.

create table if not exists public.tree_goals (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  member_id uuid not null,
  name text not null check (char_length(name) between 1 and 40),
  color text not null,
  created_at timestamptz not null default now(),
  archived_at timestamptz
);
create index if not exists tree_goals_member_idx on public.tree_goals (company_id, member_id);

create table if not exists public.tree_steps (
  id uuid primary key default gen_random_uuid(),
  goal_id uuid not null references public.tree_goals (id) on delete cascade,
  company_id uuid not null,
  member_id uuid not null,
  note text check (note is null or char_length(note) <= 140),
  done_at timestamptz not null default now()
);
create index if not exists tree_steps_member_idx on public.tree_steps (company_id, member_id, done_at);

alter table public.tree_goals enable row level security;
alter table public.tree_steps enable row level security;
