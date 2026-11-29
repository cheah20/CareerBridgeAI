-- Agent tables: runs, steps, checkpoints, events, missions, evidence, approvals, notifications.
-- Writes go through FastAPI with the secret key; users only read their own rows,
-- recruiters read rows about applications to their company, admins read everything.

create type public.agent_kind as enum ('career_coach', 'recruitment', 'assessment');
create type public.run_status as enum (
  'running', 'paused_for_user', 'paused_for_approval', 'scheduled', 'done', 'recovered', 'failed'
);
create type public.step_status as enum ('ok', 'retry', 'failed', 'waiting');
create type public.evidence_level as enum ('hypothetical', 'self_reported', 'documented', 'verified');
create type public.approval_status as enum ('pending', 'approved', 'rejected');
create type public.mission_step_status as enum ('todo', 'done', 'skipped');

-- skill name -> evidence level, next to the existing skills list
alter table public.seeker_profiles
  add column skill_evidence jsonb not null default '{}'::jsonb;

create table public.user_agent_settings (
  user_id            uuid primary key references public.profiles (id) on delete cascade,
  coach_on           boolean not null default false,
  job_alerts         boolean not null default false,
  daily_alert_limit  smallint not null default 3 check (daily_alert_limit between 0 and 20),
  updated_at         timestamptz not null default now()
);

create table public.domain_events (
  id            uuid primary key default gen_random_uuid(),
  type          text not null,
  entity_id     uuid,
  user_id       uuid references public.profiles (id) on delete cascade,
  payload       jsonb not null default '{}'::jsonb,
  occurred_at   timestamptz not null default now(),
  processed_at  timestamptz
);

create table public.agent_runs (
  id              uuid primary key default gen_random_uuid(),
  agent           public.agent_kind not null,
  owner_id        uuid references public.profiles (id) on delete cascade,
  goal            text not null default '',
  event_id        uuid references public.domain_events (id) on delete set null,
  application_id  uuid references public.applications (id) on delete cascade,
  status          public.run_status not null default 'running',
  steps_used      smallint not null default 0,
  tokens_used     integer not null default 0,
  started_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  finished_at     timestamptz
);

create table public.agent_steps (
  id              bigint generated always as identity primary key,
  run_id          uuid not null references public.agent_runs (id) on delete cascade,
  n               smallint not null,
  tool            text not null,
  input_summary   text not null default '',
  result_summary  text not null default '',
  status          public.step_status not null,
  tries           smallint not null default 1,
  ms              integer not null default 0,
  tokens          integer not null default 0,
  why_next        text not null default '',
  created_at      timestamptz not null default now(),
  unique (run_id, n)
);

-- saved state of a paused run, so it can resume
create table public.agent_checkpoints (
  run_id        uuid primary key references public.agent_runs (id) on delete cascade,
  state         jsonb not null,
  waiting_for   text,
  resume_after  timestamptz,
  saved_at      timestamptz not null default now()
);

-- the same event never triggers the same action twice
create table public.agent_actions (
  event_id    uuid not null references public.domain_events (id) on delete cascade,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  action      text not null,
  run_id      uuid references public.agent_runs (id) on delete set null,
  created_at  timestamptz not null default now(),
  primary key (event_id, user_id, action)
);

create table public.missions (
  id             uuid primary key default gen_random_uuid(),
  owner_id       uuid not null references public.profiles (id) on delete cascade,
  run_id         uuid references public.agent_runs (id) on delete set null,
  goal           text not null,
  target_role    text not null,
  deadline       date,
  current_match  numeric(5, 2) check (current_match between 0 and 100),
  status         text not null default 'active' check (status in ('active', 'done', 'cancelled')),
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create table public.mission_steps (
  id              uuid primary key default gen_random_uuid(),
  mission_id      uuid not null references public.missions (id) on delete cascade,
  n               smallint not null,
  task            text not null,
  due             date,
  status          public.mission_step_status not null default 'todo',
  evidence        text,
  evidence_level  public.evidence_level,
  done_at         timestamptz,
  unique (mission_id, n)
);

create table public.candidate_evidence (
  id              uuid primary key default gen_random_uuid(),
  application_id  uuid not null references public.applications (id) on delete cascade,
  run_id          uuid references public.agent_runs (id) on delete set null,
  skill           text not null,
  question        text not null,
  reply           text,
  link            text,
  file_path       text,
  evidence_level  public.evidence_level,
  consent         boolean not null default false,
  declined        boolean not null default false,
  created_at      timestamptz not null default now()
);

create table public.agent_approvals (
  id          uuid primary key default gen_random_uuid(),
  run_id      uuid not null references public.agent_runs (id) on delete cascade,
  action      text not null,
  level       smallint not null default 3 check (level = 3),
  affects     text not null,
  reason      text not null,
  status      public.approval_status not null default 'pending',
  decided_by  uuid references public.profiles (id) on delete set null,
  decided_at  timestamptz,
  created_at  timestamptz not null default now()
);

create table public.notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.profiles (id) on delete cascade,
  kind        text not null,
  title       text not null,
  body        text not null default '',
  link        text,
  read_at     timestamptz,
  created_at  timestamptz not null default now()
);

create index on public.domain_events (occurred_at) where processed_at is null;
create index on public.agent_runs (owner_id);
create index on public.agent_runs (application_id);
create index on public.agent_runs (status);
create index on public.missions (owner_id);
create index on public.candidate_evidence (application_id);
create index on public.agent_approvals (run_id) where status = 'pending';
create index on public.notifications (user_id) where read_at is null;

create trigger set_updated_at before update on public.user_agent_settings
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.agent_runs
  for each row execute function public.set_updated_at();
create trigger set_updated_at before update on public.missions
  for each row execute function public.set_updated_at();

-- who may read a run: its owner, recruiters of the job's company, admins
create function private.can_read_run(run uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.agent_runs r
    left join public.applications a on a.id = r.application_id
    left join public.jobs j on j.id = a.job_id
    where r.id = run
      and (r.owner_id = (select auth.uid())
           or private.is_admin()
           or (j.company_id is not null and private.is_company_member(j.company_id)))
  );
$$;
revoke execute on function private.can_read_run(uuid) from public, anon;
grant execute on function private.can_read_run(uuid) to authenticated;

alter table public.user_agent_settings enable row level security;
alter table public.domain_events enable row level security;
alter table public.agent_runs enable row level security;
alter table public.agent_steps enable row level security;
alter table public.agent_checkpoints enable row level security;
alter table public.agent_actions enable row level security;
alter table public.missions enable row level security;
alter table public.mission_steps enable row level security;
alter table public.candidate_evidence enable row level security;
alter table public.agent_approvals enable row level security;
alter table public.notifications enable row level security;

-- settings: users turn their own agent and alerts on or off
create policy "Users read own agent settings" on public.user_agent_settings
  for select to authenticated using (user_id = (select auth.uid()));
create policy "Users add own agent settings" on public.user_agent_settings
  for insert to authenticated with check (user_id = (select auth.uid()));
create policy "Users change own agent settings" on public.user_agent_settings
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- events and action keys: admins only
create policy "Admins read events" on public.domain_events
  for select to authenticated using ((select private.is_admin()));
create policy "Admins read action keys" on public.agent_actions
  for select to authenticated using ((select private.is_admin()));

-- runs and their steps
create policy "Read allowed runs" on public.agent_runs
  for select to authenticated using (private.can_read_run(id));
create policy "Read steps of allowed runs" on public.agent_steps
  for select to authenticated using (private.can_read_run(run_id));
-- checkpoints hold model history: no policy, so only the backend reads them

-- missions
create policy "Owners and admins read missions" on public.missions
  for select to authenticated using (owner_id = (select auth.uid()) or (select private.is_admin()));
create policy "Read steps of visible missions" on public.mission_steps
  for select to authenticated using (exists (select 1 from public.missions m where m.id = mission_id));

-- evidence: the applicant, recruiters of the job's company, admins
create policy "Read evidence of visible applications" on public.candidate_evidence
  for select to authenticated using (exists (select 1 from public.applications a where a.id = application_id));

-- approvals: whoever can read the run
create policy "Read approvals of allowed runs" on public.agent_approvals
  for select to authenticated using (private.can_read_run(run_id));

-- notifications: own only; users may mark them read
create policy "Users read own notifications" on public.notifications
  for select to authenticated using (user_id = (select auth.uid()));
create policy "Users mark own notifications read" on public.notifications
  for update to authenticated
  using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- Table privileges (new tables are not exposed automatically in this project)
grant all on public.user_agent_settings, public.domain_events, public.agent_runs, public.agent_steps,
  public.agent_checkpoints, public.agent_actions, public.missions, public.mission_steps,
  public.candidate_evidence, public.agent_approvals, public.notifications to service_role;
grant usage, select on all sequences in schema public to service_role;

-- reads are filtered by the policies above; checkpoints get no grant at all
grant select on public.user_agent_settings, public.domain_events, public.agent_runs, public.agent_steps,
  public.agent_actions, public.missions, public.mission_steps, public.candidate_evidence,
  public.agent_approvals, public.notifications to authenticated;

-- direct edits limited to safe columns
grant insert (user_id, coach_on, job_alerts, daily_alert_limit) on public.user_agent_settings to authenticated;
grant update (coach_on, job_alerts, daily_alert_limit) on public.user_agent_settings to authenticated;
grant update (read_at) on public.notifications to authenticated;
