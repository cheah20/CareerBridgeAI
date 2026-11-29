-- separate private preparation from seeker output
create or replace function private.can_read_run(run uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.is_active() and exists (
    select 1 from public.agent_runs r
    where r.id = run and (
      private.is_admin()
      or (r.agent = 'career_coach' and r.application_id is null and r.owner_id = auth.uid())
      or (r.agent in ('recruitment', 'assessment') and exists (
        select 1 from public.applications a
        join public.jobs j on j.id = a.job_id
        join public.company_members m on m.company_id = j.company_id
        join public.profiles p on p.id = m.user_id
        where a.id = r.application_id and m.user_id = auth.uid()
          and p.role = 'recruiter' and p.account_status = 'active'
      ))
    )
  );
$$;

drop policy "Recruiters read submitted resumes" on public.resumes;
drop policy "Seekers read own resumes" on public.resumes;
create policy "Seekers read own resumes" on public.resumes for select to authenticated
  using (owner_id = auth.uid() and exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'job_seeker'
  ));
drop policy "Read evidence of visible applications" on public.candidate_evidence;
create policy "Recruiters and admins read preparation evidence" on public.candidate_evidence
for select to authenticated using (
  private.is_admin() or exists (
    select 1 from public.applications a
    join public.jobs j on j.id = a.job_id
    join public.company_members m on m.company_id = j.company_id
    join public.profiles p on p.id = m.user_id
    where a.id = application_id and m.user_id = auth.uid()
      and p.role = 'recruiter' and p.account_status = 'active'
  )
);

alter type public.run_status add value if not exists 'preparing';

-- old files remain completed; new reservations start pending
alter table public.resumes add column upload_state text not null default 'completed'
  check (upload_state in ('pending', 'completed'));
alter table public.resumes alter column upload_state set default 'pending';
alter table public.resumes add column upload_slot smallint;
with slots as (
  select id, row_number() over (partition by owner_id order by created_at, id) as n
  from public.resumes
)
update public.resumes r set upload_slot = s.n from slots s where s.id = r.id;
alter table public.resumes alter column upload_slot set not null;
alter table public.resumes add constraint resume_slot_range check (upload_slot between 1 and 5);
alter table public.resumes add constraint resume_owner_slot unique (owner_id, upload_slot);
alter table public.resumes add constraint resume_identity_owner unique (id, owner_id);

-- profile lock serializes inserts; unique slots also fence old snapshots
create or replace function public.enforce_resume_limit()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = new.owner_id
    and role = 'job_seeker' and account_status = 'active' for update;
  if not found then raise exception 'inactive_seeker' using errcode = '42501'; end if;
  select s into new.upload_slot from generate_series(1, 5) s
    where not exists (select 1 from public.resumes r
      where r.owner_id = new.owner_id and r.upload_slot = s)
    order by s limit 1;
  if new.upload_slot is null then
    raise exception 'resume_limit' using errcode = '23514';
  end if;
  new.storage_path := new.owner_id::text || '/' || new.id::text;
  new.upload_state := 'pending';
  return new;
end;
$$;
revoke execute on function public.enforce_resume_limit() from public, anon, authenticated;
grant execute on function public.enforce_resume_limit() to service_role;

create function private.guard_resume_identity()
returns trigger language plpgsql set search_path = '' as $$
begin
  if (new.id, new.owner_id, new.storage_path, new.upload_slot)
    is distinct from (old.id, old.owner_id, old.storage_path, old.upload_slot)
    or (old.upload_state = 'completed' and new.upload_state <> 'completed') then
    raise exception 'resume_identity_immutable' using errcode = '23514';
  end if;
  return new;
end;
$$;
create trigger guard_resume_identity before update on public.resumes
for each row execute function private.guard_resume_identity();
revoke execute on function private.guard_resume_identity() from public, anon, authenticated;
grant execute on function private.guard_resume_identity() to service_role;

-- pending files cannot be downloaded even through the owner folder policy
create policy "Completed resume files only" on storage.objects as restrictive
for select to authenticated using (bucket_id <> 'resumes' or exists (
  select 1 from public.resumes r where r.owner_id = auth.uid()
    and r.storage_path = name and r.upload_state = 'completed'
));

create table public.resume_analyses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  resume_id uuid not null,
  version integer not null default 1 check (version > 0),
  source_version integer not null default 1 check (source_version > 0),
  target_role text not null,
  level text not null,
  state text not null default 'pending' check (state in ('pending', 'completed', 'failed')),
  result jsonb not null default '{}' check (jsonb_typeof(result) = 'object' and octet_length(result::text) <= 262144),
  corrected_profile jsonb not null default '{}' check (jsonb_typeof(corrected_profile) = 'object'),
  advice jsonb not null default '{}' check (jsonb_typeof(advice) = 'object'),
  feedback jsonb not null default '{}' check (jsonb_typeof(feedback) = 'object'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (resume_id, owner_id) references public.resumes(id, owner_id) on delete cascade,
  unique (id, owner_id),
  unique (resume_id, target_role, level, source_version)
);
create function private.require_completed_resume()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.resumes where id = new.resume_id and owner_id = new.owner_id
    and upload_state = 'completed' for share;
  if not found then raise exception 'resume_not_completed' using errcode = '23514'; end if;
  return new;
end;
$$;
create trigger require_completed_resume before insert or update on public.resume_analyses
for each row execute function private.require_completed_resume();
revoke execute on function private.require_completed_resume() from public, anon, authenticated;
grant execute on function private.require_completed_resume() to service_role;

create function private.require_submitted_resume()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.resume_id is not null then
    perform 1 from public.resumes where id = new.resume_id and owner_id = new.seeker_id
      and upload_state = 'completed' for share;
    if not found then raise exception 'resume_not_completed' using errcode = '23514'; end if;
  end if;
  return new;
end;
$$;
create trigger require_submitted_resume before insert or update of resume_id, seeker_id on public.applications
for each row execute function private.require_submitted_resume();
revoke execute on function private.require_submitted_resume() from public, anon, authenticated;
grant execute on function private.require_submitted_resume() to service_role;

alter table public.agent_runs
  add column version integer not null default 1 check (version > 0),
  add column model_calls integer not null default 0 check (model_calls >= 0),
  add column context jsonb not null default '{}' check (jsonb_typeof(context) = 'object' and octet_length(context::text) <= 262144),
  add column reply text,
  add column receipt jsonb not null default '{}' check (jsonb_typeof(receipt) = 'object'),
  add column source_analysis_id uuid,
  add column source_version integer check (source_version > 0),
  add foreign key (source_analysis_id, owner_id) references public.resume_analyses(id, owner_id);

-- context and checkpoint history stay backend-only
revoke select on public.agent_runs from authenticated;
grant select (id, agent, owner_id, goal, event_id, application_id, status, steps_used,
  tokens_used, started_at, updated_at, finished_at, version, model_calls, reply, receipt,
  source_analysis_id, source_version) on public.agent_runs to authenticated;

alter table public.missions
  add column level text,
  add column source_analysis_id uuid,
  add column source_version integer check (source_version > 0),
  add column version integer not null default 1 check (version > 0),
  add column confirmed_run_version integer check (confirmed_run_version > 0),
  add column practice jsonb not null default '{"state":"preparing","skills":[],"receipt":null}'
    check (jsonb_typeof(practice) = 'object' and octet_length(practice::text) <= 32768),
  add foreign key (source_analysis_id, owner_id) references public.resume_analyses(id, owner_id);
create unique index mission_confirmation_identity on public.missions(run_id)
  where confirmed_run_version is not null;

alter table public.missions add constraint mission_identity_owner unique (id, owner_id);

create table public.agent_tasks (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.domain_events(id) on delete cascade,
  owner_id uuid not null references public.profiles(id) on delete cascade,
  action text not null check (action in ('analysis', 'coach', 'practice')),
  mission_id uuid,
  foreign key (mission_id, owner_id) references public.missions(id, owner_id) on delete cascade,
  source_version integer not null check (source_version > 0),
  state text not null default 'pending' check (state in ('pending', 'running', 'completed', 'failed')),
  attempts smallint not null default 0 check (attempts between 0 and 3),
  next_at timestamptz not null default now(),
  claim_token uuid,
  claim_expiry timestamptz,
  finished_at timestamptz,
  safe_error_code text check (safe_error_code in ('unavailable', 'invalid_output', 'stale_source', 'inactive_owner', 'exhausted')),
  output jsonb check (jsonb_typeof(output) = 'object' and octet_length(output::text) <= 262144),
  unique (event_id, owner_id, action),
  check ((state = 'running') = (claim_token is not null and claim_expiry is not null)),
  check ((state in ('completed', 'failed')) = (finished_at is not null)),
  check ((state = 'completed') = (output is not null)),
  check (action <> 'practice' or mission_id is not null)
);
create index agent_tasks_due on public.agent_tasks(next_at) where state = 'pending';
create index agent_tasks_expired on public.agent_tasks(claim_expiry) where state = 'running';
create unique index practice_output_identity on public.agent_tasks(mission_id, source_version)
  where action = 'practice';

alter table public.resume_analyses enable row level security;
alter table public.agent_tasks enable row level security;
create policy "Owners read analyses" on public.resume_analyses for select to authenticated
  using (owner_id = auth.uid());
create policy "Active accounts only" on public.resume_analyses as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));
create policy "Active accounts only" on public.agent_tasks as restrictive for all to authenticated
  using ((select private.is_active())) with check ((select private.is_active()));
revoke all on public.resume_analyses, public.agent_tasks from public, anon, authenticated;
grant select on public.resume_analyses to authenticated;
grant all on public.resume_analyses, public.agent_tasks to service_role;
