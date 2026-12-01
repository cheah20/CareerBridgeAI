-- writes accept only identities verified by the backend
create function private.require_actor(actor uuid, required_role public.user_role)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.profiles where id = actor and role = required_role
    and account_status = 'active' for update;
  if not found then raise exception 'actor_refused' using errcode = '42501'; end if;
end;
$$;

create function private.require_recruiter(actor uuid, company uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'recruiter');
  perform 1 from public.company_members where user_id = actor and company_id = company for share;
  if not found then raise exception 'membership_required' using errcode = '42501'; end if;
end;
$$;

create or replace function private.is_company_member(target_company uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.company_members m join public.profiles p on p.id = m.user_id
    where m.company_id = target_company and m.user_id = auth.uid()
      and p.role = 'recruiter' and p.account_status = 'active');
$$;

create or replace function private.is_applicant_of_my_company(target_seeker uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.applications a join public.jobs j on j.id = a.job_id
    where a.seeker_id = target_seeker and private.is_company_member(j.company_id));
$$;

create or replace function private.is_resume_shared_with_me(target_resume uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.applications a join public.jobs j on j.id = a.job_id
    join public.resumes r on r.id = a.resume_id
    where r.id = target_resume and r.upload_state = 'completed'
      and private.is_company_member(j.company_id));
$$;
create policy "Recruiters read submitted resumes" on public.resumes for select to authenticated
  using (private.is_resume_shared_with_me(id));
-- parsed content stays backend only
revoke select on public.resumes from authenticated;
grant select (id, owner_id, file_name, storage_path, mime_type, file_size_bytes, parse_status,
  parsed_at, created_at, updated_at, upload_state, upload_slot) on public.resumes to authenticated;
drop policy "Completed resume files only" on storage.objects;
create policy "Completed resume files only" on storage.objects as restrictive for select to authenticated
  using (bucket_id <> 'resumes' or exists (select 1 from public.resumes r
    where r.storage_path = name and r.upload_state = 'completed'
      and (r.owner_id = auth.uid() or private.is_resume_shared_with_me(r.id))));
create policy "Recruiters read submitted files" on storage.objects for select to authenticated
  using (bucket_id = 'resumes' and exists (select 1 from public.resumes r
    where r.storage_path = name and private.is_resume_shared_with_me(r.id)));

create function public.save_company_profile(actor uuid, company uuid, fields jsonb)
returns public.companies language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_recruiter(actor, company);
  if fields is null or jsonb_typeof(fields) <> 'object' or fields - array[
    'name', 'registration_no', 'industry', 'website', 'description', 'location', 'logo_path', 'proof_document_path'] <> '{}'::jsonb then
    raise exception 'invalid_fields' using errcode = '23514';
  end if;
  select * into c from public.companies where id = company for update;
  c := jsonb_populate_record(c, fields);
  update public.companies set name = c.name, registration_no = c.registration_no,
    industry = c.industry, website = c.website, description = c.description, location = c.location,
    logo_path = c.logo_path, proof_document_path = c.proof_document_path,
    verification_status = case when verification_status in ('verified', 'rejected')
      then 're_review'::public.verification_status else verification_status end,
    verified_by = null, verified_at = null, rejection_reason = null
    where id = company returning * into c;
  return c;
end;
$$;

create function public.review_company(actor uuid, company uuid, decision public.verification_status, reason text)
returns public.companies language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('verified', 'rejected', 're_review')
    or (decision = 'rejected' and nullif(trim(reason), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  update public.companies set verification_status = decision,
    verified_by = case when decision = 'verified' then actor end,
    verified_at = case when decision = 'verified' then clock_timestamp() end,
    rejection_reason = case when decision = 'rejected' then reason end
    where id = company returning * into c;
  if not found then raise exception 'company_missing' using errcode = '42501'; end if;
  return c;
end;
$$;

create function public.save_company_job(actor uuid, company uuid, job uuid, fields jsonb)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_recruiter(actor, company);
  if fields is null or jsonb_typeof(fields) <> 'object' or fields - array['title', 'description',
    'location', 'work_type', 'work_mode', 'experience_level', 'required_skills',
    'education_requirement', 'industry', 'vacancy_count', 'application_deadline'] <> '{}'::jsonb then
    raise exception 'invalid_fields' using errcode = '23514';
  end if;
  if job is null then
    insert into public.jobs(company_id, created_by, title, work_type, work_mode, experience_level)
      values (company, actor, coalesce(fields->>'title', ''),
        (fields->>'work_type')::public.work_type, (fields->>'work_mode')::public.work_mode,
        (fields->>'experience_level')::public.experience_level) returning * into j;
  else
    select * into j from public.jobs where id = job and company_id = company for update;
    if not found then raise exception 'job_missing' using errcode = '42501'; end if;
    if j.status not in ('draft', 'rejected') then
      raise exception 'job_not_editable' using errcode = '23514';
    end if;
  end if;
  j := jsonb_populate_record(j, fields);
  update public.jobs set title = j.title, description = j.description, location = j.location,
    work_type = j.work_type, work_mode = j.work_mode, experience_level = j.experience_level,
    required_skills = j.required_skills, education_requirement = j.education_requirement,
    industry = j.industry, vacancy_count = j.vacancy_count, application_deadline = j.application_deadline,
    status = 'draft', reviewed_by = null, reviewed_at = null, review_note = null
    where id = j.id returning * into j;
  return j;
end;
$$;

create function public.submit_company_job(actor uuid, job uuid)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  select * into j from public.jobs where id = job for update;
  if not found then raise exception 'job_missing' using errcode = '42501'; end if;
  perform private.require_recruiter(actor, j.company_id);
  if j.status not in ('draft', 'rejected') then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  update public.jobs set status = 'pending_review', review_note = null,
    reviewed_by = null, reviewed_at = null where id = job returning * into j;
  return j;
end;
$$;

create function public.review_company_job(actor uuid, job uuid, decision public.job_status, note text)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_actor(actor, 'admin');
  if decision is null or decision not in ('published', 'rejected')
    or (decision = 'rejected' and nullif(trim(note), '') is null) then
    raise exception 'invalid_review' using errcode = '23514';
  end if;
  update public.jobs set status = decision, reviewed_by = actor, reviewed_at = clock_timestamp(),
    review_note = note, published_at = case when decision = 'published' then clock_timestamp() end
    where id = job and status = 'pending_review' returning * into j;
  if not found then raise exception 'invalid_job_state' using errcode = '23514'; end if;
  return j;
end;
$$;

alter table public.applications
  add column interview_at timestamptz,
  add column interview_mode text check (interview_mode in ('on_site', 'phone', 'video')),
  add column interview_place text,
  add column interview_link text,
  add column interview_note text;

-- history records structural outcomes only
create or replace function public.log_application_status()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.application_status_history(application_id, to_status)
      values (new.id, new.status);
  elsif new.status is distinct from old.status then
    insert into public.application_status_history(application_id, from_status, to_status)
      values (new.id, old.status, new.status);
  end if;
  return new;
end;
$$;
create function private.immutable_status_history()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'history_immutable' using errcode = '42501';
end;
$$;
create trigger immutable_status_history before update or delete on public.application_status_history
  for each row execute function private.immutable_status_history();

create function public.apply_to_job(actor uuid, job uuid, resume uuid, note text default null)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications;
begin
  perform private.require_seeker(actor);
  perform 1 from public.jobs where id = job and status = 'published'
    and (application_deadline is null or application_deadline >= current_date) for share;
  if not found then raise exception 'job_unavailable' using errcode = '42501'; end if;
  perform 1 from public.resumes where id = resume and owner_id = actor and upload_state = 'completed' for share;
  if not found then raise exception 'resume_unavailable' using errcode = '42501'; end if;
  insert into public.applications(job_id, seeker_id, resume_id, cover_note)
    values (job, actor, resume, note) returning * into a;
  return a;
end;
$$;
create function public.withdraw_application(actor uuid, application uuid)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications;
begin
  perform private.require_seeker(actor);
  update public.applications set status = 'withdrawn', withdrawn_at = clock_timestamp()
    where id = application and seeker_id = actor and status not in ('withdrawn', 'hired', 'rejected') returning * into a;
  if not found then raise exception 'application_unavailable' using errcode = '42501'; end if;
  return a;
end;
$$;
-- this function is invoked only by an explicit recruiter action
create function public.change_application_status(actor uuid, application uuid,
  next_status public.application_status, interview jsonb default '{}'::jsonb)
returns public.applications language plpgsql security definer set search_path = '' as $$
declare a public.applications; company uuid;
begin
  select * into a from public.applications where id = application for update;
  select company_id into company from public.jobs where id = a.job_id;
  perform private.require_recruiter(actor, company);
  if a.id is null or a.status in ('withdrawn', 'hired', 'rejected') or next_status is null
    or next_status not in ('under_review', 'shortlisted', 'interview', 'offer', 'hired', 'rejected')
    or interview is null or jsonb_typeof(interview) <> 'object'
    or interview - array['interview_at', 'interview_mode', 'interview_place', 'interview_link', 'interview_note'] <> '{}'::jsonb then
    raise exception 'invalid_application_state' using errcode = '23514';
  end if;
  a := jsonb_populate_record(a, interview);
  if next_status = 'interview' and (a.interview_at is null or a.interview_mode is null
    or (a.interview_mode = 'on_site' and nullif(trim(a.interview_place), '') is null)
    or (a.interview_mode = 'video' and nullif(trim(a.interview_link), '') is null)) then
    raise exception 'interview_details_required' using errcode = '23514';
  end if;
  update public.applications set status = next_status, interview_at = a.interview_at,
    interview_mode = a.interview_mode, interview_place = a.interview_place,
    interview_link = a.interview_link, interview_note = a.interview_note
    where id = application returning * into a;
  return a;
end;
$$;

create function public.start_application_preparation(actor uuid, application uuid, purpose text)
returns public.agent_runs language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; company uuid;
begin
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = application and a.status not in ('withdrawn', 'hired', 'rejected') for share of a;
  perform private.require_recruiter(actor, company);
  insert into public.agent_runs(agent, owner_id, application_id, goal, status)
    values ('recruitment', actor, application, purpose, 'preparing') returning * into r;
  return r;
end;
$$;

create function public.save_preparation_evidence(actor uuid, run uuid, skill_name text, preparation text)
returns public.candidate_evidence language plpgsql security definer set search_path = '' as $$
declare r public.agent_runs; company uuid; e public.candidate_evidence;
begin
  select * into r from public.agent_runs where id = run and agent in ('recruitment', 'assessment') for update;
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = r.application_id and a.status not in ('withdrawn', 'hired', 'rejected') for share of a;
  perform private.require_recruiter(actor, company);
  if r.status is null or r.status not in ('preparing', 'running', 'paused_for_user') then
    raise exception 'invalid_run_state' using errcode = '23514';
  end if;
  insert into public.candidate_evidence(application_id, run_id, skill, question)
    values (r.application_id, run, skill_name, preparation) returning * into e;
  return e;
end;
$$;

-- these drafts are entered by a recruiter and never trigger automatic outreach
create table public.application_requests (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id),
  draft text not null check (length(trim(draft)) > 0),
  version integer not null default 1 check (version > 0),
  shared_at timestamptz,
  reply text,
  replied_at timestamptz
);
create table public.request_approvals (
  id uuid primary key default gen_random_uuid(),
  request_id uuid not null references public.application_requests(id),
  recruiter_id uuid not null references public.profiles(id),
  draft text not null,
  version integer not null,
  expires_at timestamptz not null,
  consumed_at timestamptz
);
alter table public.application_requests enable row level security;
alter table public.request_approvals enable row level security;
create policy "Read shared requests or company drafts" on public.application_requests for select to authenticated
  using (private.is_active() and exists (select 1 from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = application_id and (private.is_company_member(j.company_id)
      or (a.seeker_id = auth.uid() and shared_at is not null))));
create policy "Recruiters read own request approvals" on public.request_approvals for select to authenticated
  using (private.is_active() and recruiter_id = auth.uid() and exists (
    select 1 from public.application_requests r join public.applications a on a.id = r.application_id
    join public.jobs j on j.id = a.job_id where r.id = request_id and private.is_company_member(j.company_id)));
revoke all on public.application_requests, public.request_approvals from public, anon, authenticated;
grant select on public.application_requests, public.request_approvals to authenticated;
grant all on public.application_requests, public.request_approvals to service_role;

create function private.require_request_actor(actor uuid, application uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare company uuid;
begin
  select j.company_id into company from public.applications a join public.jobs j on j.id = a.job_id
    where a.id = application and a.status not in ('withdrawn', 'hired', 'rejected') for share of a;
  perform private.require_recruiter(actor, company);
end;
$$;
create function public.save_application_request(actor uuid, application uuid, request uuid,
  expected_version integer, content text)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests;
begin
  perform private.require_request_actor(actor, application);
  if request is null then
    insert into public.application_requests(application_id, draft) values (application, content) returning * into r;
  else
    update public.application_requests set draft = content, version = version + 1
      where id = request and application_id = application and version = expected_version
        and shared_at is null returning * into r;
    if not found then raise exception 'stale_request' using errcode = '40001'; end if;
  end if;
  return r;
end;
$$;
create function public.approve_application_request(actor uuid, request uuid, expected_version integer,
  exact_draft text, expiry timestamptz)
returns public.request_approvals language plpgsql security definer set search_path = '' as $$
declare r public.application_requests; approval public.request_approvals;
begin
  select * into r from public.application_requests where id = request for update;
  perform private.require_request_actor(actor, r.application_id);
  if r.id is null or r.version is distinct from expected_version or r.draft is distinct from exact_draft
    or r.shared_at is not null or expiry is null or expiry <= clock_timestamp()
    or expiry > clock_timestamp() + interval '1 day' then
    raise exception 'invalid_approval' using errcode = '23514';
  end if;
  insert into public.request_approvals(request_id, recruiter_id, draft, version, expires_at)
    values (request, actor, r.draft, r.version, expiry) returning * into approval;
  return approval;
end;
$$;
create function public.share_application_request(actor uuid, request uuid, approval uuid)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests;
begin
  select * into r from public.application_requests where id = request for update;
  perform private.require_request_actor(actor, r.application_id);
  if r.id is null or r.shared_at is not null then raise exception 'request_unavailable' using errcode = '42501'; end if;
  update public.request_approvals set consumed_at = clock_timestamp()
    where id = approval and request_id = request and recruiter_id = actor
      and draft = r.draft and version = r.version and expires_at > clock_timestamp() and consumed_at is null;
  if not found then raise exception 'approval_refused' using errcode = '42501'; end if;
  update public.application_requests set shared_at = clock_timestamp() where id = request returning * into r;
  return r;
end;
$$;
create function public.reply_application_request(actor uuid, request uuid, response text)
returns public.application_requests language plpgsql security definer set search_path = '' as $$
declare r public.application_requests;
begin
  perform private.require_seeker(actor);
  update public.application_requests target set reply = response, replied_at = clock_timestamp()
    where target.id = request and target.shared_at is not null and target.replied_at is null and exists (
      select 1 from public.applications a where a.id = target.application_id and a.seeker_id = actor
        and a.status not in ('withdrawn', 'hired', 'rejected')) returning target.* into r;
  if not found then raise exception 'request_unavailable' using errcode = '42501'; end if;
  return r;
end;
$$;

-- only the backend may supply actor identities to mutations
do $$
declare f regprocedure;
begin
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where (n.nspname = 'public' and p.proname = any(array[
      'save_company_profile', 'review_company', 'save_company_job', 'submit_company_job',
      'review_company_job', 'apply_to_job', 'withdraw_application', 'change_application_status',
      'start_application_preparation', 'save_preparation_evidence', 'save_application_request',
      'approve_application_request', 'share_application_request', 'reply_application_request']))
      or (n.nspname = 'private' and p.proname = any(array[
        'require_actor', 'require_recruiter', 'require_request_actor', 'immutable_status_history']))
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;
