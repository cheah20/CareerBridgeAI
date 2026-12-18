-- Proves helper digests run once daily, honour quiet hours and need consent to email.
-- Run this check only on a disposable migration replay.
begin;
create temporary table digest_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into digest_results values (test, coalesce(passed, false));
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
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  recruiter uuid := gen_random_uuid(); company uuid := gen_random_uuid(); job public.jobs; task public.agent_tasks;
  event uuid; digest uuid; second_digest uuid; application uuid; edit jsonb; row jsonb; payload jsonb;
  rule uuid := gen_random_uuid(); at_time timestamptz := date_trunc('day', clock_timestamp() at time zone 'UTC') at time zone 'UTC';
  late_ok boolean; new_job uuid; new_event uuid; new_task uuid; notice_body text;
  n integer; v integer; f jsonb; fixtures jsonb := $fixtures$[{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":true,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":["Python","PYTHON","sql",""],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":true,"shared_skills":["python"],"missing_skills":["sql"],"coverage":50.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":["python","sql","dart"],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":["dart","sql"],"coverage":33.33,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":[],"missing_skills":[],"coverage":0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["sql"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":[],"missing_skills":["python"],"coverage":0.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"closed","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"draft","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site","application_deadline":"2026-11-10"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[]},"applied":true,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":["Tokyo"]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":null,"work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[""]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"remote"},"profile":{"skills":["python"],"preferred_locations":["Tokyo"]},"applied":false,"today":"2026-11-11","expected":{"suggested":true,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":["python","sql","go","dart","rust"],"location":"Singapore","work_mode":"on_site","application_deadline":"2026-11-11"},"profile":{"skills":["python","sql"],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":true,"shared_skills":["python","sql"],"missing_skills":["dart","go","rust"],"coverage":40.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[" Python "],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":["python"],"preferred_locations":[" SINGAPORE "]},"applied":false,"today":"2026-11-11","expected":{"suggested":true,"shared_skills":["python"],"missing_skills":[],"coverage":100.0,"receipt":{"marker":"Prepared automatically","rule_version":1}}},{"job":{"status":"published","required_skills":[],"location":"Singapore","work_mode":"on_site"},"profile":{"skills":[],"preferred_locations":[]},"applied":false,"today":"2026-11-11","expected":{"suggested":false,"coverage":40.0,"receipt":{"marker":"Prepared automatically","rule_version":1}},"required_count":20000,"shared_count":7999}]$fixtures$::jsonb;
begin
  insert into auth.users(id,email,raw_user_meta_data) values
    (a,'digest-a@example.test','{}'), (b,'digest-b@example.test','{}'),
    (admin,'digest-admin@example.test','{}'), (recruiter,'digest-recruiter@example.test','{"role":"recruiter"}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id,name) values (company,'Synthetic digest company');
  insert into public.company_members(company_id,user_id) values (company,recruiter);
  insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills,location)
    values (company,'Synthetic digest role','full_time','on_site','entry','published',array['python'],'Singapore') returning * into job;

  for f in select value from jsonb_array_elements(fixtures) loop
    if f ? 'required_count' then
      f := jsonb_set(f, '{expected}', f->'expected' || jsonb_build_object(
        'shared_skills', (select jsonb_agg(skill order by skill collate "C") from
          (select 'skill' || s.value as skill from generate_series(0,(f->>'shared_count')::integer - 1) s(value)) skills),
        'missing_skills', (select jsonb_agg(skill order by skill collate "C") from
          (select 'skill' || s.value as skill from generate_series((f->>'shared_count')::integer,
            (f->>'required_count')::integer - 1) s(value)) skills)));
    end if;
    update public.jobs set status = (f->'job'->>'status')::public.job_status,
      required_skills = case when f ? 'required_count' then
        array(select 'skill' || s.value from generate_series(0,(f->>'required_count')::integer - 1) s(value))
        else array(select jsonb_array_elements_text(f->'job'->'required_skills')) end,
      location = f->'job'->>'location', work_mode = (f->'job'->>'work_mode')::public.work_mode,
      application_deadline = current_date + ((f->'job'->>'application_deadline')::date - (f->>'today')::date)
      where id = job.id;
    update public.seeker_profiles set skills = case when f ? 'shared_count' then
        array(select 'skill' || s.value from generate_series(0,(f->>'shared_count')::integer - 1) s(value))
        else array(select jsonb_array_elements_text(f->'profile'->'skills')) end,
      preferred_locations = array(select jsonb_array_elements_text(f->'profile'->'preferred_locations')) where user_id = a;
    if (f->>'applied')::boolean then
      insert into public.applications(job_id,seeker_id) values (job.id,a) returning id into application;
    end if;
    perform pg_temp.record('matching implementations agree for fixture ' || (f->'expected')::text,
      private.scout_result(a,job.id) = f->'expected');
    if (f->>'applied')::boolean then
      set local session_replication_role = replica;
      delete from public.application_status_history where application_id = application;
      delete from public.applications where id = application;
      set local session_replication_role = origin;
    end if;
  end loop;
  update public.jobs set status = 'published', required_skills = array['python','sql'],
    application_deadline = null, work_mode = 'remote', scout_version = 1 where id = job.id;
  update public.seeker_profiles set skills = array['python'], preferred_locations = '{}' where user_id = a;
  perform public.set_job_helper_settings(a,true,false,false);
  update public.user_agent_settings set daily_alert_limit = 0 where user_id = a;
  perform pg_temp.record('zero allowance blocks digest', not private.prepare_helper_digest(a,at_time + interval '23 hours'));
  update public.user_agent_settings set daily_alert_limit = 20 where user_id = a;
  insert into public.domain_events(type,entity_id,scout_version) values ('job_published',job.id,1) returning id into event;
  perform pg_temp.record('completed task requires finish time', pg_temp.refused(format(
    'insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,output) values (%L,%L,''scout'',1,%L,''completed'',%L::jsonb)',
    event,a,job.id,private.scout_result(a,job.id))));
  perform pg_temp.record('completed task requires output', pg_temp.refused(format(
    'insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at) values (%L,%L,''scout'',1,%L,''completed'',clock_timestamp())',
    event,a,job.id)));
  insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
    values (event,a,'scout',1,job.id,'completed',clock_timestamp(),private.scout_result(a,job.id)) returning * into task;
  insert into public.helper_notice_items(task_id,owner_id,job_id,source_version) values (task.id,a,job.id,1);
  perform pg_temp.record('first digest waits until twenty three', not private.prepare_helper_digest(a,at_time + interval '14 hours'));
  perform pg_temp.record('preparation after twenty three is due', private.prepare_helper_digest(a,at_time + interval '23 hours'));
  select id into digest from public.helper_digests where owner_id = a;
  perform pg_temp.record('stored email address is not consent', not exists(select 1 from public.helper_digest_mail where digest_id = digest));
  perform pg_temp.record('digest contains pending suggestion once',
    (select jsonb_array_length(content->'suggestions') = 1 from public.helper_digests where id = digest)
    and (select state = 'delivered' from public.helper_notice_items where task_id = task.id)
    and not public.publish_helper_notice(a,gen_random_uuid()));
  perform pg_temp.record('two ticks for the same day are one digest', not private.prepare_helper_digest(a,at_time + interval '23 hours 30 minutes'));
  perform pg_temp.record('unique digest identity refuses duplicates', pg_temp.refused(format(
    'insert into public.helper_digests(owner_id,day,content) select owner_id,day,content from public.helper_digests where id=%L',digest)));
  perform public.set_job_helper_settings(a,true,false,true);
  late_ok := private.prepare_helper_digest(a,at_time + interval '4 days 12 hours');
  perform pg_temp.record('late tick coalesces missed days',
    late_ok and (select count(*) = 2 from public.helper_digests where owner_id = a));
  perform pg_temp.record('delayed tick and evening tick share one daily identity',
    not private.prepare_helper_digest(a,at_time + interval '4 days 23 hours'));
  select id into second_digest from public.helper_digests where owner_id = a and id <> digest;
  perform pg_temp.record('next digest does not repeat announced jobs',
    (select content->'suggestions' = '[]'::jsonb from public.helper_digests where id = second_digest));
  perform pg_temp.record('quiet window starts at fifteen', private.claim_helper_digest_mail(second_digest,at_time + interval '15 hours') is null);
  perform pg_temp.record('quiet window lasts until twenty three', private.claim_helper_digest_mail(second_digest,at_time + interval '22 hours 59 minutes') is null);
  row := private.claim_helper_digest_mail(second_digest,at_time + interval '23 hours');
  perform pg_temp.record('delivery opens at twenty three', row->>'address' = 'digest-a@example.test');
  perform pg_temp.record('uncertain send is not retried',
    (select state = 'unknown' from public.helper_digest_mail where digest_id = second_digest)
    and private.claim_helper_digest_mail(second_digest,at_time + interval '1 day') is null);
  update public.helper_digest_mail set claimed_at = clock_timestamp() - interval '61 minutes' where digest_id = second_digest;
  perform pg_temp.record('oversight counts older unknown mail', (public.helper_oversight(admin)->>'unknown_digest_mail')::integer = 1);
  update public.helper_digest_mail set claimed_at = clock_timestamp() - interval '59 minutes' where digest_id = second_digest;
  perform pg_temp.record('oversight excludes recent unknown mail', (public.helper_oversight(admin)->>'unknown_digest_mail')::integer = 0);
  perform public.set_job_helper_settings(a,false,false,false);
  perform pg_temp.record('paused helper cannot prepare', not private.prepare_helper_digest(a,at_time + interval '5 days 23 hours'));
  perform public.set_job_helper_settings(a,true,false,true);
  perform private.prepare_helper_digest(a,at_time + interval '5 days 23 hours');
  select id into digest from public.helper_digests where owner_id = a order by day desc limit 1;
  perform public.set_job_helper_settings(a,true,false,false);
  perform pg_temp.record('switching email off cancels queue',
    (select state = 'cancelled' from public.helper_digest_mail where digest_id = digest)
    and private.claim_helper_digest_mail(digest,at_time + interval '1 day') is null);
  perform public.set_job_helper_settings(a,true,false,true);
  perform private.prepare_helper_digest(a,at_time + interval '6 days 23 hours');
  select id into digest from public.helper_digests where owner_id = a order by day desc limit 1;
  perform public.set_job_helper_settings(a,false,false,true);
  perform pg_temp.record('pausing helper cancels queued mail',
    (select state = 'cancelled' from public.helper_digest_mail where digest_id = digest));
  perform public.set_job_helper_settings(a,true,false,true);
  perform private.prepare_helper_digest(a,at_time + interval '7 days 23 hours');
  select id into digest from public.helper_digests where owner_id = a order by day desc limit 1;
  update auth.users set email = null where id = a;
  row := private.claim_helper_digest_mail(digest,at_time + interval '1 day');
  perform pg_temp.record('missing address cancels mail at delivery',
    row is null and (select state = 'cancelled' from public.helper_digest_mail where digest_id = digest));
  update auth.users set email = 'digest-a@example.test' where id = a;
  perform private.prepare_helper_digest(a,at_time + interval '8 days 23 hours');
  select id into digest from public.helper_digests where owner_id = a order by day desc limit 1;
  update public.profiles set account_status = 'disabled' where id = a;
  perform pg_temp.record('disabled account cannot prepare or receive mail',
    not private.prepare_helper_digest(a,at_time + interval '9 days 23 hours')
    and private.claim_helper_digest_mail(digest,at_time + interval '1 day') is null);
  update public.profiles set account_status = 'active' where id = a;
  perform pg_temp.record('another seeker has no digest data',
    public.read_helper_today(b)->'suggestions' = '[]'::jsonb);
  perform pg_temp.record('wrong role cannot read today', pg_temp.refused(format('select public.read_helper_today(%L)',recruiter)));

  select version into v from public.seeker_profiles where user_id = a;
  perform pg_temp.record('preference edit needs confirmation', pg_temp.refused(format(
    'select public.edit_helper_preference(%L,''sql'',%s,false)',a,v))
    and (select ignored_skill_gaps = '{}' from public.seeker_profiles where user_id = a));
  update public.seeker_profiles set ignored_skill_gaps = array['rust'] where user_id = a;
  select version into v from public.seeker_profiles where user_id = a;
  edit := public.edit_helper_preference(a,'sql',v,true);
  perform pg_temp.record('confirmed preference saved', (select ignored_skill_gaps = array['rust','sql'] from public.seeker_profiles where user_id = a));
  perform pg_temp.record('another seeker cannot undo', pg_temp.refused(format('select public.undo_helper_preference(%L,%L)',b,edit->>'id')));
  perform public.undo_helper_preference(a,(edit->>'id')::uuid);
  perform pg_temp.record('undo restores previous value', (select ignored_skill_gaps = array['rust'] from public.seeker_profiles where user_id = a));
  perform pg_temp.record('undo is not replayable', pg_temp.refused(format('select public.undo_helper_preference(%L,%L)',a,edit->>'id')));

  insert into public.applications(job_id,seeker_id,applied_at) values (job.id,a,clock_timestamp() - interval '15 days') returning id into application;
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = clock_timestamp() - interval '15 days' where application_id = application;
  set local session_replication_role = origin;
  perform public.prepare_helper_nudges();
  perform public.prepare_helper_nudges();
  perform pg_temp.record('unchanged application is nudged once',
    (select count(*) = 1 from public.notifications where user_id = a and kind = 'helper_nudge'));
  perform public.set_job_helper_settings(a,false,false,true);
  delete from public.notifications where user_id = a and kind = 'helper_nudge';
  perform public.prepare_helper_nudges();
  perform pg_temp.record('paused helper cannot nudge', not exists(select 1 from public.notifications where user_id = a and kind = 'helper_nudge'));
  perform public.set_job_helper_settings(a,true,false,true);
  update public.applications set status = 'withdrawn' where id = application;
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = clock_timestamp() - interval '15 days' where application_id = application;
  set local session_replication_role = origin;
  delete from public.notifications where user_id = a and kind = 'helper_nudge';
  perform public.prepare_helper_nudges();
  perform pg_temp.record('withdrawn application is not nudged', not exists(select 1 from public.notifications where user_id = a and kind = 'helper_nudge'));
  update public.applications set status = 'hired' where id = application;
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = clock_timestamp() - interval '15 days' where application_id = application;
  set local session_replication_role = origin;
  perform public.prepare_helper_nudges();
  perform pg_temp.record('final status is not nudged', not exists(select 1 from public.notifications where user_id = a and kind = 'helper_nudge'));
  update public.applications set status = 'rejected', rejection_reason = 'skills' where id = application;
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = clock_timestamp() - interval '8 days'
    where application_id = application and to_status = 'rejected';
  set local session_replication_role = origin;
  perform pg_temp.record('older rejection has no advice', public.read_helper_today(a)->'advice' = '[]'::jsonb);
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = clock_timestamp() where application_id = application and to_status = 'rejected';
  set local session_replication_role = origin;
  payload := public.read_helper_today(a);
  perform pg_temp.record('recent rejection advice is surfaced once', jsonb_array_length(payload->'advice') = 1
    and public.read_helper_today(a)->'advice' = '[]'::jsonb);
  perform pg_temp.record('oversight refuses non admins', pg_temp.refused(format('select public.helper_oversight(%L)',a)));
  perform pg_temp.record('oversight contains only structural counts', public.helper_oversight(admin) ?& array['queued','failed','drafts','digests','unknown_digest_mail']);

  update public.agent_tasks set created_at = clock_timestamp() - interval '4 days' where id = task.id;
  update public.helper_notice_items set state = 'pending' where task_id = task.id;
  update public.user_agent_settings set daily_alert_limit = 0 where user_id = a;
  perform public.publish_helper_notice(a,gen_random_uuid());
  perform pg_temp.record('old pending items expire even with zero allowance',
    (select state = 'cancelled' from public.helper_notice_items where task_id = task.id));

  update public.user_agent_settings set daily_alert_limit = 20 where user_id = a;
  for n in 1..7 loop
    insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills,scout_version)
      values (company,'Synthetic grouped role ' || n,'full_time','remote','entry','published',array['python'],1) returning id into new_job;
    insert into public.domain_events(type,entity_id,scout_version) values ('job_published',new_job,1) returning id into new_event;
    insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
      values (new_event,a,'scout',1,new_job,'completed',clock_timestamp(),private.scout_result(a,new_job)) returning id into new_task;
    insert into public.helper_notice_items(task_id,owner_id,job_id,source_version) values (new_task,a,new_job,1);
  end loop;
  perform pg_temp.record('group of seven is delivered', public.publish_helper_notice(a,gen_random_uuid()));
  select body into notice_body from public.notifications where user_id = a and kind = 'job_helper' order by created_at desc limit 1;
  perform pg_temp.record('grouped notice has five lines then remaining count and link',
    cardinality(string_to_array(notice_body,E'\n')) = 6 and notice_body like '%and 2 more: /seeker/jobs');

  insert into public.admin_standing_rules(id,version,scope,enabled,allowed_action_ids,expires_at,approved_by,approved_at)
    values (rule,1,'prep_late',true,array['create_incident'],clock_timestamp() + interval '1 day',admin,clock_timestamp());
  update public.agent_tasks set state = 'pending', finished_at = null, output = null,
    next_at = clock_timestamp() - interval '44 minutes' where id = task.id;
  perform pg_temp.record('patrol does not act before forty five minutes', not public.apply_admin_rule(rule,1,task.id,task.attempts,'prep_late'));
  update public.agent_tasks set next_at = clock_timestamp() - interval '46 minutes' where id = task.id;
  update public.admin_standing_rules set enabled = false where id = rule;
  perform pg_temp.record('patrol cannot mutate without an enabled rule', not public.apply_admin_rule(rule,1,task.id,task.attempts,'prep_late'));
  update public.admin_standing_rules set enabled = true where id = rule;
  perform pg_temp.record('patrol acts after threshold with a rule', public.apply_admin_rule(rule,1,task.id,task.attempts,'prep_late'));
  perform pg_temp.record('browser cannot invoke helper mutations',
    not has_function_privilege('authenticated','public.prepare_helper_digests(integer)','execute')
    and not has_function_privilege('authenticated','public.edit_helper_preference(uuid,text,integer,boolean)','execute')
    and not has_function_privilege('anon','public.claim_helper_digest_mail(uuid)','execute'));
  perform pg_temp.record('helper tables have rls and no browser access',
    (select bool_and(relrowsecurity) from pg_class where oid in ('public.helper_digests'::regclass,'public.helper_digest_mail'::regclass))
    and not has_table_privilege('authenticated','public.helper_digests','select'));
end;
$$;
-- Check Today suggestions and digest cap
do $$
declare
  actor uuid := gen_random_uuid(); member uuid := gen_random_uuid(); company uuid := gen_random_uuid();
  job uuid; event uuid; task uuid; application uuid; digest uuid; payload jsonb; n integer; prepared boolean;
  at_time timestamptz := date_trunc('day',clock_timestamp() at time zone 'UTC') at time zone 'UTC';
begin
  insert into auth.users(id,email,raw_user_meta_data) values
    (actor,'polish-today@example.test','{}'), (member,'polish-digest-member@example.test','{"role":"recruiter"}');
  insert into public.companies(id,name) values (company,'Synthetic catch up company');
  insert into public.company_members(company_id,user_id) values (company,member);
  update public.seeker_profiles set skills = array['sql'] where user_id = actor;
  perform public.set_job_helper_settings(actor,true,false,false);
  update public.user_agent_settings set daily_alert_limit = 2 where user_id = actor;
  for n in 1..25 loop
    insert into public.jobs(company_id,title,work_type,work_mode,experience_level,status,required_skills,scout_version)
      values (company,'Synthetic catch up role ' || n,'full_time','remote','entry','published',array['sql'],1) returning id into job;
    insert into public.domain_events(type,entity_id,scout_version) values ('job_published',job,1) returning id into event;
    insert into public.agent_tasks(event_id,owner_id,action,source_version,job_id,state,finished_at,output)
      values (event,actor,'scout',1,job,'completed',clock_timestamp(),private.scout_result(actor,job)) returning id into task;
    insert into public.helper_notice_items(task_id,owner_id,job_id,source_version) values (task,actor,job,1);
  end loop;
  perform pg_temp.record('daytime scout uses the first of two slots',public.publish_helper_notice(actor,gen_random_uuid()));
  perform pg_temp.record('announced useful suggestions stay in Today',jsonb_array_length(public.read_helper_today(actor)->'suggestions') = 25);
  update public.helper_notice_items set state = 'pending' where owner_id = actor;
  perform pg_temp.record('daytime scout reserves the last slot',not public.publish_helper_notice(actor,gen_random_uuid()));
  perform pg_temp.record('evening digest still runs after daytime scout',private.prepare_helper_digest(actor,at_time + interval '23 hours'));
  select id,content into digest,payload from public.helper_digests where owner_id = actor;
  perform pg_temp.record('digest is capped with an honest remaining count',
    jsonb_array_length(payload->'suggestions') = 20 and (payload->>'more')::integer = 5);
  perform pg_temp.record('digest history does not cap Today',jsonb_array_length(public.read_helper_today(actor)->'suggestions') = 25);
  update public.jobs set status = 'closed' where id = job;
  perform pg_temp.record('closed jobs disappear from Today despite digest history',jsonb_array_length(public.read_helper_today(actor)->'suggestions') = 24);
  perform public.set_job_helper_settings(actor,false,false,false);
  perform pg_temp.record('helper off returns no Today content', public.read_helper_today(actor)->'suggestions' = '[]'::jsonb);
  perform public.set_job_helper_settings(actor,true,false,false);
  update public.user_agent_settings set daily_alert_limit = 1 where user_id = actor;
  insert into public.notifications(user_id,kind,title,body,created_at)
    values (actor,'job_helper','Synthetic daytime notice','Open the app.',at_time + interval '4 days 12 hours');
  insert into public.applications(job_id,seeker_id) select id,actor from public.jobs
    where company_id = company and status = 'published' limit 1 returning id into application;
  set local session_replication_role = replica;
  update public.application_status_history set changed_at = at_time + interval '2 days' where application_id = application;
  set local session_replication_role = origin;
  prepared := private.prepare_helper_digest(actor,at_time + interval '4 days 23 hours');
  perform pg_temp.record('one slot digest replaces the daytime notice after a multi day gap',
    prepared
    and (select count(*) = 0 from public.notifications where user_id = actor and kind = 'job_helper'
      and created_at >= at_time + interval '4 days'));
  perform pg_temp.record('catch up includes updates older than one day',exists(
    select 1 from public.helper_digests d,jsonb_array_elements(d.content->'updates') u
      where d.owner_id = actor and d.day = (at_time at time zone 'UTC')::date + 4
        and u->>'id' = application::text));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from digest_results;
rollback;
