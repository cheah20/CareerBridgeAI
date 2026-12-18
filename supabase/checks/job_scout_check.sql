-- Proves job scout opt-in, bounded fanout, claim leases and consent checks work.
-- Run this check only on a disposable migration replay.
begin;
create temporary table scout_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into scout_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  execute statement;
  return false;
exception when insufficient_privilege or check_violation or serialization_failure or unique_violation then return true;
end;
$$;
do $$
declare
  a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); off_user uuid := gen_random_uuid();
  disabled uuid := gen_random_uuid(); admin uuid := gen_random_uuid(); recruiter uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); first_job public.jobs; other_job public.jobs; new_job public.jobs; t public.agent_tasks;
  reclaimed public.agent_tasks; second_task public.agent_tasks; event uuid; tick uuid := gen_random_uuid();
  settings public.user_agent_settings; mission public.missions; result jsonb; n integer; first_token uuid; accepted boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (a, 'scout-a@example.test', '{}'), (b, 'scout-b@example.test', '{}'),
    (off_user, 'scout-off@example.test', '{}'), (disabled, 'scout-disabled@example.test', '{}'),
    (admin, 'scout-admin@example.test', '{}'), (recruiter, 'scout-recruiter@example.test', '{"role":"recruiter"}');
  update public.profiles set role = 'admin' where id = admin;
  update public.profiles set account_status = 'disabled' where id = disabled;
  update public.seeker_profiles set skills = array[' Python '] where user_id in (a, b);
  insert into public.companies(id, name) values (company, 'Synthetic scout company');
  insert into public.company_members(company_id, user_id) values (company, recruiter);
  insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills, location)
    values (company, 'Synthetic engineer', 'full_time', 'on_site', 'entry', 'pending_review', array['PYTHON'], 'Singapore')
    returning * into first_job;

  perform pg_temp.record('helper columns default off',
    (select column_default = 'false' from information_schema.columns where table_schema = 'public'
      and table_name = 'user_agent_settings' and column_name = 'job_helper')
    and (select column_default = 'false' from information_schema.columns where table_schema = 'public'
      and table_name = 'user_agent_settings' and column_name = 'helper_drafts')
    and (select column_default = 'false' from information_schema.columns where table_schema = 'public'
      and table_name = 'user_agent_settings' and column_name = 'digest_email'));
  perform pg_temp.record('recruiter cannot opt in', pg_temp.refused(format(
    'select public.set_job_helper_settings(%L,true,false,false)', recruiter)));
  perform pg_temp.record('disabled seeker cannot opt in', pg_temp.refused(format(
    'select public.set_job_helper_settings(%L,true,false,false)', disabled)));
  perform pg_temp.record('null consent refused', pg_temp.refused(format(
    'select public.set_job_helper_settings(%L,null,false,false)', a)));
  settings := public.set_job_helper_settings(a, true, false, false);
  perform public.set_job_helper_settings(b, true, false, false);
  insert into public.user_agent_settings(user_id, job_helper) values (disabled, true);
  first_job := public.review_company_job(admin, first_job.id, 'published', 'Reviewed for this check.');
  perform pg_temp.record('publication writes exactly one versioned event',
    (select count(*) = 1 from public.domain_events where type = 'job_published' and entity_id = first_job.id
      and scout_version = first_job.scout_version));
  perform pg_temp.record('duplicate event refused', pg_temp.refused(format(
    'insert into public.domain_events(type,entity_id,scout_version) values (''job_published'',%L,%s)',
    first_job.id, first_job.scout_version)));
  result := public.enqueue_job_scout(first_job.id, 1);
  perform pg_temp.record('fanout is bounded and resumable', (result->>'enqueued')::integer = 1
    and result->>'cursor' is not null and result->'done' = 'false'::jsonb);
  result := public.enqueue_job_scout(first_job.id, 1, (result->>'cursor')::uuid);
  perform pg_temp.record('second page enqueues the other seeker', (result->>'enqueued')::integer = 1);
  perform public.enqueue_job_scout(first_job.id, 1);
  perform public.enqueue_job_scout(first_job.id, 100);
  perform pg_temp.record('repeat fanout is unique and opt in only',
    (select count(*) = 2 and count(*) filter (where owner_id in (off_user, disabled)) = 0
      from public.agent_tasks where job_id = first_job.id));

  select * into t from public.agent_tasks where job_id = first_job.id and owner_id = a;
  select * into t from public.claim_agent_task(t.id);
  first_token := t.claim_token;
  perform pg_temp.record('another claim cannot take the running task', not exists (select 1 from public.claim_agent_task(t.id)));
  update public.agent_tasks set claim_expiry = clock_timestamp() - interval '1 second' where id = t.id;
  select * into reclaimed from public.claim_agent_task(t.id);
  perform pg_temp.record('expired lease gets a new token', reclaimed.id = t.id and reclaimed.claim_token <> first_token and reclaimed.attempts = 2);
  perform pg_temp.record('old token cannot complete', not public.complete_agent_task(t.id, first_token, '{}'::jsonb));
  perform pg_temp.record('old token cannot retry', not public.retry_agent_task(t.id, first_token, 'unavailable'));
  perform pg_temp.record('practice schema refused for scout', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, reclaimed.claim_token,
    '{"state":"ready","skills":[],"receipt":{}}')));
  perform pg_temp.record('foreign owner cannot read source', pg_temp.refused(format(
    'select public.scout_task_source(%L,%L,%L)', t.id, reclaimed.claim_token, b)));
  result := private.scout_result(a, first_job.id);
  perform pg_temp.record('one required skill is sufficient', result->'suggested' = 'true'::jsonb
    and result->'shared_skills' = '["python"]'::jsonb and result->'coverage' = '100'::jsonb);
  accepted := public.complete_agent_task(t.id, reclaimed.claim_token, result);
  perform pg_temp.record('completion and notice item are atomic', accepted
    and exists (select 1 from public.helper_notice_items where task_id = t.id and state = 'pending'));
  perform pg_temp.record('completion replay fails', not public.complete_agent_task(t.id, reclaimed.claim_token, result));

  update public.jobs set required_skills = array['python','sql','dart'] where id = first_job.id;
  perform pg_temp.record('below forty percent not suggested', private.scout_result(a, first_job.id)->'suggested' = 'false'::jsonb);
  update public.jobs set required_skills = array['python','sql','dart','go','rust'] where id = first_job.id;
  update public.seeker_profiles set skills = array['python','sql'] where user_id = a;
  perform pg_temp.record('exactly forty percent suggested', private.scout_result(a, first_job.id)->'coverage' = '40'::jsonb
    and private.scout_result(a, first_job.id)->'suggested' = 'true'::jsonb);
  update public.jobs set required_skills = array['python'], status = 'closed' where id = first_job.id;
  perform pg_temp.record('closed jobs not suggested', private.scout_result(a, first_job.id)->'suggested' = 'false'::jsonb);
  update public.jobs set status = 'published', application_deadline = current_date - 1 where id = first_job.id;
  perform pg_temp.record('expired jobs not suggested', private.scout_result(a, first_job.id)->'suggested' = 'false'::jsonb);
  update public.jobs set application_deadline = current_date where id = first_job.id;
  update public.seeker_profiles set preferred_locations = array['Tokyo'] where user_id = a;
  perform pg_temp.record('location mismatch not suggested', private.scout_result(a, first_job.id)->'suggested' = 'false'::jsonb);
  update public.jobs set work_mode = 'remote' where id = first_job.id;
  perform pg_temp.record('remote overrides preferred locations', private.scout_result(a, first_job.id)->'suggested' = 'true'::jsonb);
  insert into public.applications(job_id, seeker_id) values (first_job.id, a);
  perform pg_temp.record('already applied jobs not suggested', private.scout_result(a, first_job.id)->'suggested' = 'false'::jsonb);
  -- History rows are immutable, so disable triggers to remove the test row.
  set local session_replication_role = replica;
  delete from public.applications where job_id = first_job.id and seeker_id = a;
  set local session_replication_role = origin;

  select * into second_task from public.agent_tasks where job_id = first_job.id and owner_id = b;
  update public.user_agent_settings set job_helper = false where user_id = b;
  perform pg_temp.record('claim rechecks current consent', not exists(select 1 from public.claim_agent_task(second_task.id)));
  perform public.set_job_helper_settings(b, false, false, false);
  perform pg_temp.record('pause before claim cancels work', not exists (select 1 from public.claim_agent_task(second_task.id))
    and (select state = 'failed' from public.agent_tasks where id = second_task.id));

  insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
    values (company, 'Synthetic analyst', 'full_time', 'remote', 'entry', 'pending_review', array['python']) returning * into other_job;
  other_job := public.review_company_job(admin, other_job.id, 'published', 'Reviewed for this check.');
  perform public.enqueue_job_scout(other_job.id);
  select * into second_task from public.agent_tasks where job_id = other_job.id and owner_id = a;
  select * into second_task from public.claim_agent_task(second_task.id);
  perform public.complete_agent_task(second_task.id, second_task.claim_token, private.scout_result(a, other_job.id));
  update public.user_agent_settings set daily_alert_limit = 1 where user_id = a;
  insert into public.notifications(user_id, kind, title, body) values (a, 'due_step', 'Synthetic reminder', 'Open your plan.');
  perform pg_temp.record('shared reminder allowance defers helper notice', not public.publish_helper_notice(a, tick)
    and (select count(*) = 2 from public.helper_notice_items where owner_id = a and state = 'pending'));
  update public.notifications set created_at = clock_timestamp() - interval '1 day' where user_id = a;
  accepted := public.publish_helper_notice(a, tick);
  perform pg_temp.record('many jobs produce one grouped notice', accepted
    and (select count(*) = 1 from public.notifications where user_id = a and kind = 'job_helper')
    and (select body like '%Synthetic engineer%' and body like '%Synthetic analyst%' and body like '%coverage%'
      and body like '%shared required skills%' and body like '%missing required skills%'
      from public.notifications where user_id = a and kind = 'job_helper'));
  perform pg_temp.record('announced jobs remain available in Today',
    jsonb_array_length(public.read_helper_today(a)->'suggestions') = 2);
  update public.helper_notice_items set state = 'cancelled' where owner_id = a;
  perform pg_temp.record('expired notice delivery does not hide useful suggestions',
    jsonb_array_length(public.read_helper_today(a)->'suggestions') = 2);
  update public.helper_notice_items set state = 'delivered' where owner_id = a;
  perform pg_temp.record('same tick and new tick cannot repeat delivery', not public.publish_helper_notice(a, tick)
    and not public.publish_helper_notice(a, gen_random_uuid())
    and (select count(*) = 1 from public.notifications where user_id = a and kind = 'job_helper'));

  update public.user_agent_settings set daily_alert_limit = 3 where user_id = a;
  insert into public.jobs(company_id, title, work_type, work_mode, experience_level, status, required_skills)
    values (company, 'Synthetic third role', 'full_time', 'remote', 'entry', 'pending_review', array['python']) returning * into new_job;
  new_job := public.review_company_job(admin, new_job.id, 'published', 'Reviewed for this check.');
  perform public.enqueue_job_scout(new_job.id);
  select * into t from public.agent_tasks where job_id = new_job.id and owner_id = a;
  select * into t from public.claim_agent_task(t.id);
  perform public.complete_agent_task(t.id, t.claim_token, private.scout_result(a, new_job.id));
  accepted := public.publish_helper_notice(a, tick);
  perform pg_temp.record('same tick cannot send a second group with fresh jobs', not accepted
    and (select state = 'pending' from public.helper_notice_items where task_id = t.id)
    and (select count(*) = 1 from public.notifications where user_id = a and kind = 'job_helper'));
  perform pg_temp.record('fresh jobs can be delivered on the next tick', public.publish_helper_notice(a, gen_random_uuid()));

  update public.jobs set status = 'pending_review' where id = first_job.id;
  first_job := public.review_company_job(admin, first_job.id, 'published', 'Reviewed for this check.');
  perform pg_temp.record('republication has a new event version', first_job.scout_version = 2
    and (select count(*) = 2 from public.domain_events where type = 'job_published' and entity_id = first_job.id));
  perform public.enqueue_job_scout(first_job.id);
  select * into t from public.agent_tasks where job_id = first_job.id and owner_id = a and source_version = 2;
  select * into t from public.claim_agent_task(t.id);
  update public.user_agent_settings set job_helper = false where user_id = a;
  perform pg_temp.record('revoked consent blocks retry', not public.retry_agent_task(t.id, t.claim_token, 'unavailable'));
  perform pg_temp.record('revoked consent blocks completion', not public.complete_agent_task(t.id, t.claim_token, private.scout_result(a, first_job.id)));
  perform public.set_job_helper_settings(a, false, false, false);
  perform pg_temp.record('revoked consent blocks delivery', not public.publish_helper_notice(a, gen_random_uuid()));
  perform public.set_job_helper_settings(a, true, false, false);
  update public.jobs set status = 'pending_review' where id = first_job.id;
  first_job := public.review_company_job(admin, first_job.id, 'published', 'Reviewed for this check.');
  perform public.enqueue_job_scout(first_job.id);
  select * into t from public.agent_tasks where job_id = first_job.id and owner_id = a and source_version = 3;
  update public.profiles set account_status = 'disabled' where id = a;
  perform pg_temp.record('disabled owner cannot claim', not exists(select 1 from public.claim_agent_task(t.id)));
  perform pg_temp.record('disabled owner cannot receive a notice', not public.publish_helper_notice(a, gen_random_uuid()));
  update public.profiles set account_status = 'active' where id = a;

  insert into public.domain_events(type, user_id) values ('synthetic', a) returning id into event;
  insert into public.agent_tasks(event_id, owner_id, action, source_version)
    values (event, a, 'analysis', 1) returning * into t;
  select * into t from public.claim_agent_task(t.id);
  perform pg_temp.record('analysis continues to accept any object', public.complete_agent_task(t.id, t.claim_token, '{"any":true}'));
  insert into public.agent_tasks(event_id, owner_id, action, source_version)
    values (event, a, 'coach', 1) returning * into t;
  select * into t from public.claim_agent_task(t.id);
  perform pg_temp.record('coach continues to accept any object', public.complete_agent_task(t.id, t.claim_token, '{}'));

  insert into public.missions(owner_id, goal, target_role) values (a, 'Practice', 'engineer') returning * into mission;
  insert into public.agent_tasks(event_id, owner_id, action, mission_id, source_version)
    values (event, a, 'practice', mission.id, mission.version) returning * into t;
  select * into t from public.claim_agent_task(t.id);
  perform pg_temp.record('scout schema refused for practice', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, private.scout_result(a, first_job.id)::text)));
  accepted := public.complete_agent_task(t.id, t.claim_token, '{"state":"ready","skills":[],"receipt":{}}');
  perform pg_temp.record('practice flow still completes transactionally', accepted
    and (select practice->>'state' = 'ready' and version = mission.version + 1 from public.missions where id = mission.id));

  perform public.set_job_helper_settings(b, true, false, false);
  update public.jobs set status = 'pending_review' where id = other_job.id;
  other_job := public.review_company_job(admin, other_job.id, 'published', 'Reviewed for this check.');
  perform public.enqueue_job_scout(other_job.id);
  select * into t from public.agent_tasks where job_id = other_job.id and owner_id = b and source_version = other_job.scout_version;
  select * into t from public.claim_agent_task(t.id);
  perform public.complete_agent_task(t.id, t.claim_token, private.scout_result(b, other_job.id));
  perform pg_temp.record('a notice waits before revocation', exists(select 1 from public.helper_notice_items where task_id = t.id and state = 'pending'));
  update public.user_agent_settings set job_helper = false where user_id = b;
  accepted := public.publish_helper_notice(b, gen_random_uuid());
  perform pg_temp.record('delivery rechecks consent before inserting', not accepted
    and (select state = 'cancelled' from public.helper_notice_items where task_id = t.id));
  perform public.set_job_helper_settings(b, false, false, false);
  perform pg_temp.record('pausing cancels a prepared notice before delivery',
    (select state = 'cancelled' from public.helper_notice_items where task_id = t.id)
    and not public.publish_helper_notice(b, gen_random_uuid()));

  select * into second_task from public.agent_tasks where job_id = other_job.id and owner_id = a and source_version = other_job.scout_version;
  select * into second_task from public.claim_agent_task(second_task.id);
  perform public.complete_agent_task(second_task.id, second_task.claim_token, private.scout_result(a, other_job.id));
  perform pg_temp.record('a second prepared notice waits before pausing',
    exists(select 1 from public.helper_notice_items where task_id = second_task.id and state = 'pending'));
  perform public.set_job_helper_settings(a, false, false, false);
  perform pg_temp.record('pausing directly cancels pending notices',
    (select state = 'cancelled' from public.helper_notice_items where task_id = second_task.id));
  perform public.set_job_helper_settings(a, true, false, false);

  perform public.set_job_helper_settings(b, true, false, false);
  update public.jobs set status = 'pending_review' where id = other_job.id;
  other_job := public.review_company_job(admin, other_job.id, 'published', 'Reviewed for this check.');
  perform public.enqueue_job_scout(other_job.id);
  select * into t from public.agent_tasks where job_id = other_job.id and owner_id = b and source_version = other_job.scout_version;
  select * into t from public.claim_agent_task(t.id);
  update public.profiles set account_status = 'disabled' where id = b;
  perform pg_temp.record('disabled after claim cannot complete', pg_temp.refused(format(
    'select public.complete_agent_task(%L,%L,%L::jsonb)', t.id, t.claim_token, private.scout_result(b, other_job.id)::text)));
  update public.profiles set account_status = 'active' where id = b;
  perform public.complete_agent_task(t.id, t.claim_token, private.scout_result(b, other_job.id));
  update public.profiles set account_status = 'disabled' where id = b;
  accepted := public.publish_helper_notice(b, gen_random_uuid());
  perform pg_temp.record('disabled after preparation cancels pending delivery', not accepted
    and (select state = 'cancelled' from public.helper_notice_items where task_id = t.id));

  perform pg_temp.record('browser cannot call helper functions',
    not has_function_privilege('authenticated', 'public.set_job_helper_settings(uuid,boolean,boolean,boolean)', 'execute')
    and not has_function_privilege('anon', 'public.enqueue_job_scout(uuid,integer,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.publish_helper_notice(uuid,uuid)', 'execute')
    and not has_function_privilege('authenticated', 'public.scout_task_source(uuid,uuid,uuid)', 'execute'));
  perform pg_temp.record('helper state is backend only with rls',
    not has_table_privilege('authenticated', 'public.helper_notice_items', 'select')
    and not has_table_privilege('authenticated', 'public.helper_notice_batches', 'select')
    and (select relrowsecurity from pg_class where oid = 'public.helper_notice_items'::regclass));
  perform pg_temp.record('browser cannot write helper consent',
    not has_column_privilege('authenticated', 'public.user_agent_settings', 'job_helper', 'update')
    and not has_column_privilege('authenticated', 'public.user_agent_settings', 'digest_email', 'insert'));
  perform pg_temp.record('structural receipts reject mutation', pg_temp.refused(
    'update public.helper_receipts set outcome = ''delivered'' where outcome = ''prepared'''));
  perform pg_temp.record('structural receipts cannot be changed by backend role',
    not has_table_privilege('service_role', 'public.helper_receipts', 'update')
    and not has_table_privilege('service_role', 'public.helper_receipts', 'delete'));
end;
$$;
-- Check notice recipient fairness
do $$
declare
  first_owner uuid := gen_random_uuid(); later_owner uuid := gen_random_uuid();
  member uuid := gen_random_uuid(); company uuid := gen_random_uuid(); job uuid; event uuid; task uuid;
  n integer; recipients jsonb; swap uuid;
begin
  if first_owner > later_owner then swap := first_owner; first_owner := later_owner; later_owner := swap; end if;
  insert into auth.users(id,email,raw_user_meta_data) values
    (first_owner,'polish-exhausted@example.test','{}'), (later_owner,'polish-eligible@example.test','{}'),
    (member,'polish-notice-member@example.test','{"role":"recruiter"}');
  insert into public.companies(id,name) values (company,'Synthetic notice company');
  insert into public.company_members(company_id,user_id) values (company,member);
  update public.seeker_profiles set skills = array['sql'] where user_id in (first_owner,later_owner);
  perform public.set_job_helper_settings(first_owner,true,false,false);
  perform public.set_job_helper_settings(later_owner,true,false,false);
  update public.user_agent_settings set daily_alert_limit = 0 where user_id = first_owner;
  update public.user_agent_settings set daily_alert_limit = 2 where user_id = later_owner;
  for n in 1..101 loop
    insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills,scout_version)
      values (company,'Synthetic queue role ' || n,'full_time','remote','entry','published',array['sql'],1) returning id into job;
    insert into public.domain_events(type,entity_id,scout_version) values ('job_published',job,1) returning id into event;
    insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
      values (event,first_owner,'scout',1,job,'completed',clock_timestamp(),private.scout_result(first_owner,job)) returning id into task;
    insert into public.helper_notice_items(task_id,owner_id,job_id,source_version) values (task,first_owner,job,1);
  end loop;
  insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
    values (event,later_owner,'scout',1,job,'completed',clock_timestamp(),private.scout_result(later_owner,job)) returning id into task;
  insert into public.helper_notice_items(task_id,owner_id,job_id,source_version) values (task,later_owner,job,1);
  recipients := public.pending_helper_notice_owners(100);
  perform pg_temp.record('over one hundred exhausted items do not starve a later owner',
    exists(select 1 from jsonb_array_elements(recipients) r where r->>'owner_id' = later_owner::text)
    and not exists(select 1 from jsonb_array_elements(recipients) r where r->>'owner_id' = first_owner::text)
    and public.publish_helper_notice(later_owner,gen_random_uuid()));
  perform pg_temp.record('recipient selection is backend only',
    not has_function_privilege('authenticated','public.pending_helper_notice_owners(integer)','execute')
    and not has_function_privilege('anon','public.pending_helper_notice_owners(integer)','execute'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from scout_results;
rollback;
