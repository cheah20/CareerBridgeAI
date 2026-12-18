-- Proves admin actions check permissions, leave audit rows and stay hidden from browsers.
-- Run this check only on a disposable migration replay.
begin;
create temporary table admin_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into admin_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation or unique_violation or serialization_failure or not_null_violation then
  reset role;
  return true;
end;
$$;
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid(); d uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); job uuid := gen_random_uuid();
  rule uuid := gen_random_uuid(); mission uuid := gen_random_uuid(); source_event uuid := gen_random_uuid(); task uuid := gen_random_uuid();
  report public.bug_reports; policy public.admin_standing_rules; notice uuid; result jsonb; f record;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'admin-round-a@example.test', '{}'), (b, 'admin-round-b@example.test', '{}'),
    (c, 'admin-round-c@example.test', '{}'), (d, 'admin-round-d@example.test', '{"role":"recruiter"}');
  update public.profiles set role = 'admin', is_super_admin = true where id = a;
  insert into public.companies(id, name) values (company, 'Synthetic Admin Company');
  insert into public.company_members(company_id, user_id) values (company, d);
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (job, company, 'Synthetic role', 'full_time', 'remote', 'entry', 'pending_review');
  perform pg_temp.record('recruiter cannot review company', pg_temp.refused(format(
    'select public.review_company(%L,%L,''verified'',null)', d, company)));
  perform pg_temp.record('recruiter cannot review job', pg_temp.refused(format(
    'select public.review_company_job(%L,%L,''published'',null)', d, job)));
  set local role service_role;
  perform public.review_company(a, company, 'verified', null);
  perform public.review_company_job(a, job, 'published', null);
  reset role;
  perform pg_temp.record('company and job reviews are audited', (select count(*) from public.admin_audit_events
    where actor_id = a and event in ('company_reviewed', 'job_reviewed')) = 2);
  set local role service_role;
  perform public.admin_change_user(a, d, 'disable');
  reset role;
  perform pg_temp.record('disabled recruiter cannot use retained membership', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''close'')', d, company, job)));
  set local role service_role;
  perform public.admin_change_user(a, d, 'enable');
  reset role;
  delete from public.company_members where user_id = d and company_id = company;
  perform pg_temp.record('enabled recruiter still needs membership', pg_temp.refused(format(
    'select public.manage_company_job(%L,%L,%L,''close'')', d, company, job)));

  set local role service_role;
  report := public.file_bug_report(b, 'high', 'Synthetic report text');
  report := public.triage_bug_report(a, report.id, 'investigating');
  reset role;
  set local role service_role;
  result := public.admin_read(a, 'bugs');
  reset role;
  perform pg_temp.record('admin bug list shows reporter role without owner identity', exists (
    select 1 from jsonb_array_elements(result) as item(report_row)
    where report_row ->> 'id' = report.id::text and report_row ->> 'reporter_role' = 'job_seeker'
      and not (report_row ? 'owner_id')));
  perform pg_temp.record('admin triage is audited', report.status = 'investigating' and exists
    (select 1 from public.admin_audit_events where target_id = report.id and event = 'bug_triaged'));
  perform pg_temp.record('seeker cannot triage', pg_temp.refused(format(
    'select public.triage_bug_report(%L,%L,''closed'')', c, report.id)));
  perform pg_temp.record('invalid severity refused', pg_temp.refused(format(
    'select public.file_bug_report(%L,''unknown'',''Synthetic report'')', b)));
  perform pg_temp.record('empty report refused', pg_temp.refused(format(
    'select public.file_bug_report(%L,''low'','' '')', b)));
  perform pg_temp.record('wrong role cannot change users', pg_temp.refused(format(
    'select public.admin_change_user(%L,%L,''disable'')', b, c)));
  perform pg_temp.record('admin cannot disable itself', pg_temp.refused(format(
    'select public.admin_change_user(%L,%L,''disable'')', a, a)));
  set local role service_role;
  perform public.admin_change_user(a, c, 'disable');
  reset role;
  perform pg_temp.record('disabled seeker cannot file report', pg_temp.refused(format(
    'select public.file_bug_report(%L,''low'',''Synthetic report'')', c)));
  perform pg_temp.record('disabled seeker cannot request deletion', pg_temp.refused(format(
    'select public.request_account_deletion(%L,false)', c)));
  set local role service_role;
  perform public.admin_change_user(a, c, 'enable');
  perform public.admin_change_user(a, c, 'role', 'recruiter');
  reset role;
  perform pg_temp.record('user changes are individually audited', (select count(*) from public.admin_audit_events
    where target_id = c and event in ('user_disabled', 'user_enabled', 'role_changed')) = 3);
  perform pg_temp.record('role change immediately blocks seeker actions', pg_temp.refused(format(
    'select public.seeker_reminder_settings(%L,true,2)', c)));
  set local role service_role;
  perform public.admin_change_user(a, c, 'role', 'job_seeker');
  policy := public.edit_admin_rule(a, rule, 0, 'prep_late', false, array['create_incident'], null);
  policy := public.edit_admin_rule(a, rule, 1, 'prep_late', true, array['create_incident'], clock_timestamp() + interval '1 hour');
  reset role;
  perform pg_temp.record('rule edits append versions', policy.version = 2 and (select count(*) from public.admin_rule_events where rule_id = rule) = 2);
  perform pg_temp.record('stale rule edits fail', pg_temp.refused(format(
    'select public.edit_admin_rule(%L,%L,1,''prep_late'',false,''{}'',null)', a, rule)));
  perform pg_temp.record('wrong role cannot edit rules', pg_temp.refused(format(
    'select public.edit_admin_rule(%L,%L,2,''prep_late'',false,''{}'',null)', b, rule)));
  perform pg_temp.record('expired enable refused', pg_temp.refused(format(
    'select public.edit_admin_rule(%L,%L,2,''prep_late'',true,''{create_incident}'',%L)', a, rule, clock_timestamp() - interval '1 second')));
  perform pg_temp.record('l4 action cannot be allowed', pg_temp.refused(format(
    'select public.edit_admin_rule(%L,%L,2,''prep_late'',true,''{hire}'',%L)', a, rule, clock_timestamp() + interval '1 hour')));
  insert into public.missions(id, owner_id, goal, target_role) values (mission, b, 'Learn SQL', 'Analyst');
  insert into public.domain_events(id, type) values (source_event, 'mission.created');
  insert into public.agent_tasks(id, event_id, owner_id, action, mission_id, source_version, next_at)
    values (task, source_event, b, 'practice', mission, 1, clock_timestamp() - interval '1 hour');
  set local role service_role;
  result := to_jsonb(public.apply_admin_rule(rule, 2, task, 0, 'prep_late'));
  reset role;
  perform pg_temp.record('active exact rule creates incident', result = 'true'::jsonb and (select count(*) from public.admin_audit_events where rule_id = rule and event = 'rule_used') = 1);
  set local role service_role;
  result := to_jsonb(public.notify_patrol_rule_required('prep_late'));
  reset role;
  perform pg_temp.record('active rule suppresses missing-rule notice', result = 'false'::jsonb);
  set local role service_role;
  result := to_jsonb(public.apply_admin_rule(rule, 2, task, 1, 'prep_late'));
  reset role;
  perform pg_temp.record('stale task metadata cannot act', result = 'false'::jsonb);
  set local role service_role;
  result := to_jsonb(public.apply_admin_rule(rule, 2, task, 0, 'prep_late'));
  reset role;
  perform pg_temp.record('durable action key rejects repeat', result = 'false'::jsonb);
  set local role service_role;
  policy := public.edit_admin_rule(a, rule, 2, 'prep_late', false, array['create_incident'], null);
  result := to_jsonb(public.apply_admin_rule(rule, 2, task, 0, 'prep_late'));
  reset role;
  perform pg_temp.record('revoked version never acts', result = 'false'::jsonb);
  set local role service_role;
  policy := public.edit_admin_rule(a, rule, 3, 'prep_late', true, array['create_incident'], clock_timestamp() + interval '1 hour');
  result := to_jsonb(public.apply_admin_rule(rule, 2, task, 0, 'prep_late'));
  reset role;
  perform pg_temp.record('reenabling cannot revive old version', result = 'false'::jsonb);
  update public.admin_standing_rules set expires_at = clock_timestamp() - interval '1 second' where id = rule;
  set local role service_role;
  result := to_jsonb(public.apply_admin_rule(rule, 4, task, 0, 'prep_late'));
  reset role;
  perform pg_temp.record('expired exact version never acts', result = 'false'::jsonb);
  set local role service_role;
  result := to_jsonb(public.notify_patrol_rule_required('failed'));
  result := to_jsonb(public.notify_patrol_rule_required('failed'));
  reset role;
  perform pg_temp.record('missing rule notice is delivered once', result = 'true'::jsonb and
    (select count(*) from public.notifications where user_id = a and duplicate_key = 'patrol-rule:failed') = 1);
  perform pg_temp.record('invalid patrol duty refused', pg_temp.refused('select public.notify_patrol_rule_required(''hire'')'));
  perform pg_temp.record('audit rows cannot be changed', pg_temp.refused('update public.admin_audit_events set event = ''user_enabled'''));
  perform pg_temp.record('rule events cannot be removed', pg_temp.refused('delete from public.admin_rule_events'));
  insert into public.mission_steps(mission_id, n, task, due) values
    (mission, 1, 'Synthetic step one', current_date - 1), (mission, 2, 'Synthetic step two', current_date - 1);
  set local role service_role;
  result := public.admin_maintenance();
  reset role;
  perform pg_temp.record('reminders default off', not exists (select 1 from public.notifications where user_id = b));
  set local role service_role;
  perform public.seeker_reminder_settings(b, true, 1);
  result := public.admin_maintenance();
  result := public.admin_maintenance();
  reset role;
  perform pg_temp.record('daily cap survives repeat passes', (select count(*) from public.notifications where user_id = b) = 1);
  select id into notice from public.notifications where user_id = b limit 1;
  perform pg_temp.record('foreign notification write refused', pg_temp.refused(format(
    'select public.read_seeker_notifications(%L,%L)', c, notice)));
  set local role service_role;
  result := public.read_seeker_notifications(b, notice);
  perform public.seeker_reminder_settings(b, true, 2);
  result := public.admin_maintenance();
  result := public.admin_maintenance();
  reset role;
  perform pg_temp.record('notification key rejects a second insert', pg_temp.refused(format(
    'insert into public.notifications(user_id,kind,title,duplicate_key) select user_id,kind,title,duplicate_key from public.notifications where id = %L', notice)));
  perform pg_temp.record('duplicate keys deliver each step once', (select count(*) from public.notifications where user_id = b) = 2
    and (select count(distinct duplicate_key) from public.notifications where user_id = b) = 2);
  perform pg_temp.record('own read marker saved', exists (select 1 from public.notifications where id = notice and read_at is not null));
  perform pg_temp.record('invalid cap fails', pg_temp.refused(format('select public.seeker_reminder_settings(%L,true,21)', b)));
  perform pg_temp.record('recruiter cannot change seeker reminder settings', pg_temp.refused(format('select public.seeker_reminder_settings(%L,true,2)', d)));
  set local role service_role;
  result := public.request_account_deletion(b, false);
  reset role;
  perform pg_temp.record('deletion request keeps grace account active', exists (select 1 from public.profiles
    where id = b and account_status = 'active' and deletion_requested_at is not null));
  perform pg_temp.record('deletion request never claims stored data deleted', result->>'stored_data_deleted' = 'false');
  set local role service_role;
  result := public.request_account_deletion(b, true);
  reset role;
  perform pg_temp.record('cancellation leaves other accounts alone', exists (select 1 from public.profiles where id = b and deletion_requested_at is null)
    and exists (select 1 from public.profiles where id = c and deletion_requested_at is null));
  set local role service_role;
  result := public.request_account_deletion(b, false);
  result := public.admin_maintenance();
  reset role;
  perform pg_temp.record('grace pass never disables early', exists (select 1 from public.profiles where id = b and account_status = 'active'));
  update public.profiles set deletion_requested_at = clock_timestamp() - interval '31 days' where id = b;
  perform pg_temp.record('elapsed grace cannot be cancelled', pg_temp.refused(format('select public.request_account_deletion(%L,true)', b)));
  set local role service_role;
  result := public.admin_maintenance();
  reset role;
  perform pg_temp.record('grace pass disables without removing data', exists (select 1 from public.profiles where id = b and account_status = 'disabled')
    and exists (select 1 from public.bug_reports where owner_id = b));
  perform pg_temp.record('disabled user cannot cancel via backend', pg_temp.refused(format('select public.request_account_deletion(%L,true)', b)));
  perform pg_temp.record('admin cannot enable elapsed deletion account', pg_temp.refused(format('select public.admin_change_user(%L,%L,''enable'')', a, b)));
  perform pg_temp.record('non-admin cannot read dashboard', pg_temp.refused(format('select public.admin_read(%L,''stats'')', c)));
  update public.profiles set account_status = 'disabled' where id = a;
  perform pg_temp.record('disabled admin cannot read dashboard', pg_temp.refused(format('select public.admin_read(%L,''stats'')', a)));
  perform pg_temp.record('disabled admin cannot enable another user', pg_temp.refused(format('select public.admin_change_user(%L,%L,''enable'')', a, b)));
  perform pg_temp.record('disabled admin cannot triage', pg_temp.refused(format('select public.triage_bug_report(%L,%L,''closed'')', a, report.id)));
  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('admin_change_user', 'file_bug_report', 'triage_bug_report', 'edit_admin_rule',
      'apply_admin_rule', 'request_account_deletion', 'seeker_reminder_settings', 'read_seeker_notifications', 'admin_maintenance', 'admin_read', 'notify_patrol_rule_required') loop
    perform pg_temp.record('backend-only function ' || f.signature::text,
      not has_function_privilege('authenticated', f.signature, 'execute') and not has_function_privilege('anon', f.signature, 'execute'));
  end loop;
  perform pg_temp.record('new tables deny client writes', not has_table_privilege('authenticated', 'public.bug_reports', 'insert')
    and not has_table_privilege('authenticated', 'public.admin_audit_events', 'insert'));
end;
$$;

-- Check report row security
do $$
declare a uuid; b uuid; report uuid; leaked boolean;
begin
  select id into a from public.profiles where email = 'admin-round-c@example.test';
  select id into b from public.profiles where email = 'admin-round-d@example.test';
  insert into public.bug_reports(owner_id, severity, description) values (a, 'low', 'Synthetic private report') returning id into report;
  perform set_config('request.jwt.claim.sub', a::text, true);
  set local role authenticated;
  select exists (select 1 from public.bug_reports where id = report) into leaked;
  reset role;
  perform pg_temp.record('owner reads own report through rls', leaked);
  perform set_config('request.jwt.claim.sub', b::text, true);
  set local role authenticated;
  select exists (select 1 from public.bug_reports where id = report) into leaked;
  reset role;
  perform pg_temp.record('foreign report invisible through rls', not leaked);
  create policy "temporary leak" on public.bug_reports for select to authenticated using (true);
  set local role authenticated;
  select exists (select 1 from public.bug_reports where id = report) into leaked;
  reset role;
  perform pg_temp.record('isolation assertion detects deliberately weakened policy', leaked);
  drop policy "temporary leak" on public.bug_reports;
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from admin_results;
do $$ begin
  if exists (select 1 from admin_results where not passed) then raise exception 'FAIL: admin backend'; end if;
end; $$;
rollback;
