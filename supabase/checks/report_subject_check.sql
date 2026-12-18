-- Proves bug report subjects store separately, reject blanks and stay private to reporters.
-- Run this check only on a disposable migration replay.
begin;
create temporary table report_subject_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into report_subject_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;

do $$
declare
  owner uuid := gen_random_uuid();
  stranger uuid := gen_random_uuid();
  filed public.bug_reports;
  legacy public.bug_reports;
  can_file boolean;
  visible boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (owner, 'report-owner@example.test', '{}'), (stranger, 'report-stranger@example.test', '{}');

  set local role service_role;
  filed := public.file_bug_report_with_subject(owner, 'medium', 'The upload stopped.', ' Resume upload ');
  legacy := public.file_bug_report(owner, 'low', 'An old report.');
  begin
    perform public.file_bug_report_with_subject(owner, 'medium', 'The upload stopped.', ' ');
    can_file := true;
  exception when check_violation then
    can_file := false;
  end;
  reset role;

  perform pg_temp.record('subject is stored separately for the owner',
    filed.owner_id = owner and filed.subject = 'Resume upload' and filed.description = 'The upload stopped.');
  perform pg_temp.record('legacy report can still be filed', legacy.id is not null and legacy.subject is null);
  perform pg_temp.record('blank subject is refused', not can_file);
  perform pg_temp.record('authenticated users cannot call the filing function directly',
    not has_function_privilege('authenticated', 'public.file_bug_report_with_subject(uuid,text,text,text)', 'execute'));

  perform set_config('request.jwt.claim.sub', stranger::text, true);
  set local role authenticated;
  select exists(select 1 from public.bug_reports where id = filed.id) into visible;
  reset role;
  perform pg_temp.record('another reporter cannot read the subject', not visible);
end;
$$;

select case when bool_and(passed) then 'PASS' else 'FAIL' end from report_subject_results;
rollback;
