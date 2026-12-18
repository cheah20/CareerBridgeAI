-- Proves job applications enforce review, status order, sharing and member access rules.
-- Run this check only on a disposable migration replay.
begin;
create temporary table job_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into job_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.act(actor uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', actor::text, true);
  set local role authenticated;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation or unique_violation or serialization_failure
  or not_null_violation then
  reset role;
  return true;
end;
$$;
do $$
declare
  seeker uuid := gen_random_uuid(); other uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid(); foreign_recruiter uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  resume public.resumes; foreign_resume public.resumes; pending public.resumes;
  job public.jobs; unpublished public.jobs; application public.applications;
  hired_application public.applications;
  run public.agent_runs; evidence public.candidate_evidence; request public.application_requests;
  approval public.request_approvals; second_request public.application_requests; c public.companies; n integer; f regprocedure;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (seeker, 'jobs-seeker@example.test', '{}'), (other, 'jobs-other@example.test', '{}'),
    (recruiter, 'jobs-recruiter@example.test', '{"role":"recruiter"}'),
    (foreign_recruiter, 'jobs-foreign@example.test', '{"role":"recruiter"}'),
    (admin, 'jobs-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic X'), (foreign_company, 'Synthetic Y');
  insert into public.company_members(company_id, user_id) values (company, recruiter), (foreign_company, foreign_recruiter);
  set local role service_role;
  job := public.save_company_job(recruiter, company, null,
    '{"title":"Analyst", "work_type":"full_time", "work_mode":"remote", "experience_level":"entry"}');
  unpublished := public.save_company_job(recruiter, company, null,
    '{"title":"Draft", "work_type":"full_time", "work_mode":"remote", "experience_level":"entry"}');
  job := public.save_company_job(recruiter, company, job.id, '{"description":"Synthetic description"}');
  reset role;
  perform pg_temp.record('member creates and edits draft', job.status = 'draft' and job.description = 'Synthetic description');
  perform pg_temp.record('foreign member cannot edit job', pg_temp.refused(format(
    'select public.save_company_job(%L,%L,%L,%L)', foreign_recruiter, company, job.id, '{"title":"Changed"}')));
  perform pg_temp.record('seeker cannot create job', pg_temp.refused(format(
    'select public.save_company_job(%L,%L,null,%L)', seeker, company, '{}')));
  perform pg_temp.record('admin cannot publish unsubmitted draft', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''published'',null)', admin, job.id)));
  set local role service_role;
  job := public.submit_company_job(recruiter, job.id);
  reset role;
  perform pg_temp.record('recruiter cannot publish', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''published'',null)', recruiter, job.id)));
  perform pg_temp.record('rejection needs note', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''rejected'','''')', admin, job.id)));
  set local role service_role;
  job := public.review_company_job(admin, job.id, 'rejected', 'Please clarify the duties');
  job := public.save_company_job(recruiter, company, job.id, '{"description":"Clear duties"}');
  job := public.submit_company_job(recruiter, job.id);
  reset role;
  perform pg_temp.record('unverified company approval needs a note', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''published'',null)', admin, job.id)));
  perform pg_temp.record('short approval note is refused', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''published'',''short'')', admin, job.id)));
  perform pg_temp.record('stale approval cannot publish a changed job', pg_temp.refused(format(
    'select public.review_checked_job(%L,%L,''published'',''Reviewed for this check.'',%s)',
    admin, job.id, job.draft_version - 1)));
  set local role service_role;
  job := public.review_checked_job(admin, job.id, 'published', 'Reviewed for this check.', job.draft_version);
  reset role;
  perform pg_temp.record('approval note stays with the reviewed job',
    job.review_note = 'Reviewed for this check.');
  set local role service_role;
  resume := public.reserve_resume(seeker, 'submitted.pdf', 'application/pdf', 100);
  resume := public.complete_resume_upload(seeker, resume.id);
  foreign_resume := public.reserve_resume(other, 'other.pdf', 'application/pdf', 100);
  foreign_resume := public.complete_resume_upload(other, foreign_resume.id);
  pending := public.reserve_resume(seeker, 'pending.pdf', 'application/pdf', 100);
  reset role;
  set local role anon;
  select count(*) into n from public.jobs where id in (job.id, unpublished.id);
  reset role;
  perform pg_temp.record('guest reads published job only', n = 1);
  perform pg_temp.record('foreign resume refused', pg_temp.refused(format(
    'select public.apply_to_job(%L,%L,%L)', seeker, job.id, foreign_resume.id)));
  perform pg_temp.record('pending resume refused', pg_temp.refused(format(
    'select public.apply_to_job(%L,%L,%L)', seeker, job.id, pending.id)));
  perform pg_temp.record('unpublished job refused', pg_temp.refused(format(
    'select public.apply_to_job(%L,%L,%L)', seeker, unpublished.id, resume.id)));
  set local role service_role;
  application := public.apply_to_job(seeker, job.id, resume.id);
  reset role;
  perform pg_temp.record('completed owned resume accepted', application.resume_id = resume.id);
  perform pg_temp.record('apply records seeker actor', exists (
    select 1 from public.application_status_history where application_id = application.id and changed_by = seeker));
  perform pg_temp.record('applied cannot jump to hired', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''hired'')', recruiter, application.id)));

  perform pg_temp.record('duplicate application refused', pg_temp.refused(format(
    'select public.apply_to_job(%L,%L,%L)', seeker, job.id, resume.id)));
  perform pg_temp.record('foreign status change refused', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''under_review'')', foreign_recruiter, application.id)));
  set local role service_role;
  application := public.change_application_status(recruiter, application.id, 'under_review');
  application := public.change_application_status(recruiter, application.id, 'shortlisted');
  reset role;
  perform pg_temp.record('incomplete interview refused', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''interview'')', recruiter, application.id)));
  set local role service_role;
  application := public.change_application_status(recruiter, application.id, 'interview',
    '{"interview_at":"2030-01-15T10:00:00Z","interview_mode":"video","interview_link":"https://example.test/meeting","interview_note":"Bring questions"}');
  hired_application := public.apply_to_job(other, job.id, foreign_resume.id);
  hired_application := public.change_application_status(recruiter, hired_application.id, 'under_review');
  hired_application := public.change_application_status(recruiter, hired_application.id, 'shortlisted');
  hired_application := public.change_application_status(recruiter, hired_application.id, 'interview',
    '{"interview_at":"2030-01-15T10:00:00Z","interview_mode":"phone"}');
  hired_application := public.change_application_status(recruiter, hired_application.id, 'offer');
  hired_application := public.change_application_status(recruiter, hired_application.id, 'hired');
  reset role;
  perform pg_temp.record('full forward path reaches hired with actor history', hired_application.status = 'hired'
    and (select count(*) = 6 from public.application_status_history where application_id = hired_application.id)
    and not exists (select 1 from public.application_status_history where application_id = hired_application.id
      and changed_by is distinct from case when from_status is null then other else recruiter end));
  perform pg_temp.record('hired cannot return to review', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''under_review'')', recruiter, hired_application.id)));
  set local role service_role;
  run := public.start_application_preparation(recruiter, application.id, 'Prepare questions');
  evidence := public.save_preparation_evidence(recruiter, run.id, 'SQL', 'Private preparation');
  request := public.save_application_request(recruiter, application.id, null, null, 'Please share an example');
  reset role;
  perform pg_temp.record('interview details and status history persist', application.interview_mode = 'video'
    and (select count(*) = 4 from public.application_status_history where application_id = application.id)
    and not exists (select 1 from public.application_status_history where application_id = application.id
      and (note is not null or changed_by is distinct from
        case when from_status is null then seeker else recruiter end)));
  perform pg_temp.record('interview cannot move back to shortlisted', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''shortlisted'')', recruiter, application.id)));
  perform pg_temp.record('interview cannot skip offer', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''hired'')', recruiter, application.id)));
  begin
    update public.application_status_history set note = 'changed' where application_id = application.id;
    perform pg_temp.record('history is immutable', false);
  exception when insufficient_privilege then perform pg_temp.record('history is immutable', true); end;
  insert into storage.objects(bucket_id, name) values
    ('resumes', resume.storage_path), ('resumes', foreign_resume.storage_path), ('resumes', pending.storage_path);
  perform pg_temp.act(recruiter);
  select count(*) into n from public.resumes;
  reset role;
  perform pg_temp.record('recruiter sees exactly submitted metadata', n = 2);
  perform pg_temp.act(recruiter);
  select count(*) into n from storage.objects where bucket_id = 'resumes';
  reset role;
  perform pg_temp.record('recruiter sees exactly submitted file', n = 2);
  perform pg_temp.act(foreign_recruiter);
  select (select count(*) from public.applications) + (select count(*) from public.resumes)
    + (select count(*) from public.candidate_evidence) + (select count(*) from public.application_requests)
    + (select count(*) from storage.objects where bucket_id = 'resumes') into n;
  reset role;
  perform pg_temp.record('company Y cannot read company X applicant material', n = 0);
  perform pg_temp.act(seeker);
  select (select count(*) from public.candidate_evidence) + (select count(*) from public.agent_runs where id = run.id)
    + (select count(*) from public.application_requests) + (select count(*) from public.request_approvals) into n;
  reset role;
  perform pg_temp.record('applicant cannot read preparation or unshared requests', n = 0);
  create policy jobs_bad_preparation on public.candidate_evidence for select to authenticated using (true);
  perform pg_temp.act(seeker);
  select count(*) into n from public.candidate_evidence;
  reset role;
  perform pg_temp.record('counterexample detects preparation leak', n > 0);
  drop policy jobs_bad_preparation on public.candidate_evidence;
  perform pg_temp.record('foreign recruiter cannot approve draft', pg_temp.refused(format(
    'select public.approve_application_request(%L,%L,1,%L,now()+interval ''1 hour'')',
    foreign_recruiter, request.id, request.draft)));
  perform pg_temp.record('changed text cannot be approved', pg_temp.refused(format(
    'select public.approve_application_request(%L,%L,1,''different'',now()+interval ''1 hour'')', recruiter, request.id)));
  set local role service_role;
  approval := public.approve_application_request(recruiter, request.id, 1, request.draft, now() + interval '1 hour');
  request := public.save_application_request(recruiter, application.id, request.id, 1, 'Revised question');
  reset role;
  perform pg_temp.record('changed draft invalidates approval', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  set local role service_role;
  approval := public.approve_application_request(recruiter, request.id, 2, request.draft, now() + interval '1 hour');
  request := public.save_application_request(recruiter, application.id, request.id, 2, request.draft);
  reset role;
  perform pg_temp.record('version change alone invalidates approval', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  set local role service_role;
  approval := public.approve_application_request(recruiter, request.id, 3, request.draft, now() + interval '1 hour');
  reset role;
  update public.request_approvals set expires_at = now() - interval '1 second' where id = approval.id;
  perform pg_temp.record('expired approval fails', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  set local role service_role;
  approval := public.approve_application_request(recruiter, request.id, 3, request.draft, now() + interval '1 hour');
  second_request := public.save_application_request(recruiter, application.id, null, null, request.draft);
  reset role;
  perform pg_temp.record('approval for another request fails', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, second_request.id, approval.id)));
  perform pg_temp.record('foreign approval consumption fails', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', foreign_recruiter, request.id, approval.id)));
  set local role service_role;
  request := public.share_application_request(recruiter, request.id, approval.id);
  reset role;
  perform pg_temp.record('exact current approval permits explicit sharing', request.shared_at is not null);
  perform pg_temp.record('approval replay fails', pg_temp.refused(format(
    'select public.share_application_request(%L,%L,%L)', recruiter, request.id, approval.id)));
  perform pg_temp.act(seeker);
  select count(*) into n from public.application_requests where id = request.id;
  reset role;
  perform pg_temp.record('applicant reads shared request', n = 1);
  perform pg_temp.record('foreign seeker cannot reply', pg_temp.refused(format(
    'select public.reply_application_request(%L,%L,''Example'')', other, request.id)));
  set local role service_role;
  request := public.reply_application_request(seeker, request.id, 'My example');
  c := public.review_company(admin, company, 'verified', null);
  c := public.save_company_profile(recruiter, company, '{"description":"Updated profile"}');
  reset role;
  perform pg_temp.record('verified profile edit requires re-review', c.verification_status = 're_review' and c.verified_by is null);
  perform pg_temp.record('recruiter cannot verify company', pg_temp.refused(format(
    'select public.review_company(%L,%L,''verified'',null)', recruiter, company)));
  update public.profiles set account_status = 'disabled' where id = admin;
  perform pg_temp.record('disabled admin cannot review company', pg_temp.refused(format(
    'select public.review_company(%L,%L,''verified'',null)', admin, company)));
  update public.profiles set account_status = 'active' where id = admin;
  perform pg_temp.record('company rejection requires reason', pg_temp.refused(format(
    'select public.review_company(%L,%L,''rejected'',null)', admin, company)));
  set local role service_role;
  c := public.review_company(admin, company, 'rejected', 'Please update the profile');
  reset role;
  perform pg_temp.record('admin rejection reason persists', c.rejection_reason = 'Please update the profile');
  delete from public.company_members where user_id = recruiter;
  perform pg_temp.act(recruiter);
  select (select count(*) from public.applications) + (select count(*) from public.resumes)
    + (select count(*) from public.candidate_evidence) + (select count(*) from public.application_requests)
    + (select count(*) from public.agent_runs) + (select count(*) from storage.objects where bucket_id = 'resumes') into n;
  reset role;
  perform pg_temp.record('removed member loses all applicant access', n = 0);
  perform pg_temp.record('removed member cannot write', pg_temp.refused(format(
    'select public.change_application_status(%L,%L,''under_review'')', recruiter, application.id)));
  insert into public.company_members(company_id, user_id) values (company, recruiter);
  update public.profiles set account_status = 'disabled' where id = recruiter;
  perform pg_temp.act(recruiter);
  select (select count(*) from public.applications) + (select count(*) from public.resumes)
    + (select count(*) from public.application_requests) + (select count(*) from storage.objects where bucket_id = 'resumes') into n;
  reset role;
  perform pg_temp.record('disabled recruiter reads nothing', n = 0);
  perform pg_temp.record('disabled recruiter cannot write', pg_temp.refused(format(
    'select public.save_company_profile(%L,%L,''{}'')', recruiter, company)));
  update public.profiles set account_status = 'disabled' where id = seeker;
  perform pg_temp.record('disabled seeker cannot apply', pg_temp.refused(format(
    'select public.apply_to_job(%L,%L,%L)', seeker, job.id, resume.id)));
  perform pg_temp.record('disabled seeker cannot withdraw', pg_temp.refused(format(
    'select public.withdraw_application(%L,%L)', seeker, application.id)));
  update public.profiles set account_status = 'active' where id = seeker;
  perform pg_temp.record('foreign seeker cannot withdraw', pg_temp.refused(format(
    'select public.withdraw_application(%L,%L)', other, application.id)));
  set local role service_role;
  application := public.withdraw_application(seeker, application.id);
  reset role;
  perform pg_temp.record('seeker withdraws explicitly with history', application.withdrawn_at is not null
    and (select count(*) = 5 from public.application_status_history where application_id = application.id));
  perform pg_temp.record('withdrawal records seeker rather than previous recruiter', exists (
    select 1 from public.application_status_history where application_id = application.id
      and to_status = 'withdrawn' and changed_by = seeker));
  for f in select p.oid::regprocedure from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    where s.nspname = 'public' and p.proname = any(array['save_company_profile', 'review_company',
      'save_company_job', 'submit_company_job', 'review_company_job', 'review_checked_job', 'apply_to_job', 'withdraw_application',
      'change_application_status', 'start_application_preparation', 'save_preparation_evidence',
      'save_application_request', 'approve_application_request', 'share_application_request', 'reply_application_request'])
  loop
    perform pg_temp.record('backend only ' || f::text,
      not has_function_privilege('anon', f, 'execute') and not has_function_privilege('authenticated', f, 'execute')
      and has_function_privilege('service_role', f, 'execute'));
  end loop;
end;
$$;
do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from job_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
