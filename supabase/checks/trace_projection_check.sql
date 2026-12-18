-- Proves recruiter notifications project once, respect caps and keep private traces hidden.
-- Run this check only on a disposable migration replay.
begin;
create temporary table relay_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into relay_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  execute statement;
  return false;
exception when insufficient_privilege then return true;
end;
$$;
do $$
declare a uuid := gen_random_uuid(); r uuid := gen_random_uuid(); other_r uuid := gen_random_uuid();
  s uuid := gen_random_uuid(); c uuid := gen_random_uuid(); run uuid := gen_random_uuid();
  notice uuid; result jsonb; i integer;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'relay-admin@example.test', '{}'), (r, 'relay-recruiter@example.test', '{}'),
    (other_r, 'relay-other@example.test', '{}'), (s, 'relay-seeker@example.test', '{}');
  update public.profiles set role = 'admin' where id = a;
  update public.profiles set role = 'recruiter' where id in (r, other_r);
  insert into public.companies(id, name) values (c, 'Example company');
  insert into public.company_members(company_id, user_id) values (c, r);
  insert into public.user_agent_settings(user_id, daily_alert_limit) values (r, 2);
  perform public.review_company(a, c, 'verified', null);
  perform pg_temp.record('review queues a structural event', exists (select 1 from public.domain_events
    where user_id = r and entity_id = c and type = 'recruiter_company_verified' and payload = '{}'::jsonb));
  perform public.deliver_recruiter_notifications();
  result := public.read_recruiter_notifications(r);
  perform pg_temp.record('worker delivers company event', jsonb_array_length(result) = 1);
  notice := (result->0->>'id')::uuid;
  perform public.deliver_recruiter_notifications();
  perform pg_temp.record('second pass does not duplicate', jsonb_array_length(public.read_recruiter_notifications(r)) = 1);
  perform pg_temp.record('foreign recruiter gets empty inbox', public.read_recruiter_notifications(other_r) = '[]'::jsonb);
  perform pg_temp.record('foreign mark read refused', pg_temp.refused(format(
    'select public.read_recruiter_notifications(%L,%L)', other_r, notice)));
  perform public.read_recruiter_notifications(r, notice);
  perform pg_temp.record('owner marks read', (select read_at is not null from public.notifications where id = notice));
  perform pg_temp.record('seeker cannot read recruiter inbox', pg_temp.refused(format(
    'select public.read_recruiter_notifications(%L)', s)));
  for i in 1..3 loop
    insert into public.domain_events(type, entity_id, user_id) values ('recruiter_application', c, r);
  end loop;
  perform public.deliver_recruiter_notifications();
  perform pg_temp.record('daily cap holds', (select count(*) from public.notifications where user_id = r) = 2);
  perform pg_temp.record('capped events stay pending', (select count(*) from public.domain_events
    where user_id = r and processed_at is null) = 2);
  insert into public.agent_runs(id, agent, owner_id, goal, reply, model_calls, context)
    values (run, 'recruitment', r, 'Private synthetic name', 'Private synthetic reply', 1,
      '{"turns":[{"ok":false}]}');
  insert into public.agent_steps(run_id, n, tool, result_summary, status)
    values (run, 1, 'Private synthetic name', 'Private synthetic reply', 'failed');
  result := public.read_admin_agent_traces(a, run);
  perform pg_temp.record('failed model call is automatic', result->'run'->>'receipt_marker' = 'Prepared automatically');
  perform pg_temp.record('trace removes private strings', result::text not like '%Private synthetic%');
  update public.agent_runs set context = '{"turns":[{"ok":true}]}' where id = run;
  result := public.read_admin_agent_traces(a, run);
  perform pg_temp.record('returned model call is assisted', result->'run'->>'receipt_marker' = 'AI-assisted preparation');
  update public.agent_runs set context = '{"turns":[{"ok":true}],"steps":[{"tool":"read_resume","status":"ok","result_summary":"Private synthetic reply"}]}' where id = run;
  result := public.read_admin_agent_traces(a, run);
  perform pg_temp.record('packed run steps are visible', jsonb_array_length(result->'steps') = 1
    and result->'steps'->0->>'tool' = 'read_resume' and result->'run'->>'steps_count' = '1');
  perform pg_temp.record('packed summaries stay private', result::text not like '%Private synthetic%');
  perform pg_temp.record('recruiter trace refused', pg_temp.refused(format(
    'select public.read_admin_agent_traces(%L)', r)));
  perform pg_temp.record('seeker trace refused', pg_temp.refused(format(
    'select public.read_admin_agent_traces(%L)', s)));
  perform pg_temp.record('client cannot invoke worker', not has_function_privilege('authenticated',
    'public.deliver_recruiter_notifications()', 'execute'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from relay_results;
rollback;
