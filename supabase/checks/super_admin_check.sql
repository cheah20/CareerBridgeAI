-- Proves admin account lifecycle, super admin powers, locking and direct read limits.
-- Run this check only on a disposable migration replay.
begin;
create temporary table super_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into super_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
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
create function pg_temp.act_as(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', uid, 'role', 'authenticated')::text, true);
  perform set_config('request.jwt.claim.sub', uid::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;
create function pg_temp.count_as(uid uuid, statement text) returns bigint language plpgsql as $$
declare n bigint;
begin
  perform pg_temp.act_as(uid);
  execute statement into n;
  perform set_config('role', 'none', true);
  return n;
end;
$$;
create function pg_temp.flag_as(uid uuid, statement text) returns boolean language plpgsql as $$
declare value boolean;
begin
  perform pg_temp.act_as(uid);
  execute statement into value;
  perform set_config('role', 'none', true);
  return value;
end;
$$;
do $$
declare
  sa uuid := gen_random_uuid(); second_super uuid := gen_random_uuid();
  plain uuid := gen_random_uuid(); invited uuid := gen_random_uuid();
  locked_admin uuid := gen_random_uuid(); pending_admin uuid := gen_random_uuid();
  seeker uuid := gen_random_uuid(); applicant uuid := gen_random_uuid();
  rule uuid; domain_event uuid; application uuid := gen_random_uuid();
  hidden_company uuid := gen_random_uuid(); hidden_job uuid := gen_random_uuid();
  result jsonb; rows jsonb; expiry timestamptz := clock_timestamp() + interval '7 days'; f record;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (sa, 'super-check-a@example.test', '{}'),
    (second_super, 'super-check-b@example.test', '{}'),
    (plain, 'super-check-plain@example.test', '{}'),
    (invited, 'super-check-invited@example.test', '{}'),
    (locked_admin, 'super-check-locked@example.test', '{}'),
    (pending_admin, 'super-check-pending@example.test', '{}'),
    (seeker, 'super-check-seeker@example.test', '{}'),
    (applicant, 'super-check-applicant@example.test', '{"full_name":"Check Applicant"}');
  update public.profiles set role = 'admin', is_super_admin = true where id in (sa, second_super);
  update public.profiles set role = 'admin' where id = plain;
  update public.profiles set role = 'admin', admin_state = 'pending', temp_password_expires_at = expiry
    where id = pending_admin;

  perform pg_temp.record('super flag requires the admin role', pg_temp.refused(format(
    'update public.profiles set is_super_admin = true where id = %L', seeker)));

  perform pg_temp.record('plain admin cannot change roles', pg_temp.refused(format(
    'select public.admin_change_user(%L,%L,''role'',''recruiter'')', plain, seeker)));
  perform pg_temp.record('plain admin cannot disable another admin', pg_temp.refused(format(
    'select public.admin_change_user(%L,%L,''disable'')', plain, sa)));
  set local role service_role;
  result := public.admin_change_user(sa, seeker, 'role', 'recruiter');
  reset role;
  perform pg_temp.record('super admin changes roles and audits it', result->>'saved' = 'true'
    and exists (select 1 from public.profiles where id = seeker and role = 'recruiter')
    and exists (select 1 from public.admin_audit_events where actor_id = sa and target_id = seeker
      and event = 'role_changed'));
  perform pg_temp.record('nobody raises their own role', pg_temp.refused(format(
    'select public.admin_change_user(%L,%L,''role'',''recruiter'')', sa, sa)));

  set local role service_role;
  result := public.provision_admin(sa, invited, 'Invited Admin', 'invite@example.test', expiry);
  reset role;
  perform pg_temp.record('super admin creates a pending admin', result->>'admin_state' = 'pending'
    and exists (select 1 from public.profiles where id = invited and role = 'admin'
      and admin_state = 'pending' and not is_super_admin
      and notification_email = 'invite@example.test' and admin_created_by = sa)
    and exists (select 1 from public.admin_audit_events where actor_id = sa and target_id = invited
      and event = 'admin_created'));
  set local role service_role;
  perform public.provision_admin(sa, locked_admin, 'Locked Admin', 'locked@example.test', expiry);
  reset role;
  perform pg_temp.record('plain admin cannot create an admin', pg_temp.refused(format(
    'select public.provision_admin(%L,%L,''Blocked'',''blocked@example.test'',%L)',
    plain, seeker, expiry)));

  set local role service_role;
  result := public.complete_admin_onboarding(invited, 'Invited Admin', 'notices@example.test');
  reset role;
  perform pg_temp.record('first login activates the admin', result->>'admin_state' = 'active'
    and exists (select 1 from public.profiles where id = invited and admin_state = 'active'
      and notification_email = 'notices@example.test' and temp_password_expires_at is null)
    and exists (select 1 from public.admin_audit_events where target_id = invited and event = 'admin_onboarded'));

  set local role service_role;
  result := public.reset_admin_account(sa, invited, 'reset', expiry);
  reset role;
  perform pg_temp.record('reset issues another temporary password state', result->>'admin_state' = 'pending'
    and exists (select 1 from public.profiles where id = invited and admin_state = 'pending'
      and account_status = 'active')
    and exists (select 1 from public.admin_audit_events where target_id = invited and event = 'admin_reset'));
  perform pg_temp.record('plain admin cannot reset an admin', pg_temp.refused(format(
    'select public.reset_admin_account(%L,%L,''reset'',%L)', plain, invited, expiry)));
  perform pg_temp.record('unlock needs a locked account', pg_temp.refused(format(
    'select public.reset_admin_account(%L,%L,''unlock'',%L)', sa, invited, expiry)));

  update public.profiles set account_status = 'locked', admin_state = 'locked' where id = invited;
  set local role service_role;
  result := public.reset_admin_account(sa, invited, 'unlock', expiry);
  reset role;
  perform pg_temp.record('unlock returns a locked admin to first login', result->>'admin_state' = 'pending'
    and exists (select 1 from public.profiles where id = invited and admin_state = 'pending'
      and account_status = 'active')
    and exists (select 1 from public.admin_audit_events where target_id = invited and event = 'admin_unlocked'));

  update public.profiles set admin_state = 'pending', account_status = 'active',
    temp_password_expires_at = clock_timestamp() - interval '1 second' where id = invited;
  set local role service_role;
  result := public.complete_admin_onboarding(invited, 'Invited Admin', 'late@example.test');
  reset role;
  perform pg_temp.record('expired first login locks and audits', result->>'locked' = 'true'
    and exists (select 1 from public.profiles where id = invited and admin_state = 'locked'
      and account_status = 'locked')
    and exists (select 1 from public.admin_audit_events where target_id = invited and event = 'admin_locked'));

  update public.profiles set admin_state = 'pending', account_status = 'active',
    temp_password_expires_at = clock_timestamp() - interval '1 second' where id = locked_admin;
  set local role service_role;
  result := public.expire_admin_account(locked_admin);
  reset role;
  perform pg_temp.record('lazy expiry locks a pending admin', result->>'locked' = 'true'
    and exists (select 1 from public.profiles where id = locked_admin and admin_state = 'locked'));

  perform pg_temp.record('pending admin is not an admin', not pg_temp.flag_as(pending_admin,
    'select private.is_admin()'));
  perform pg_temp.record('locked admin is not an admin', not pg_temp.flag_as(locked_admin,
    'select private.is_admin()'));
  perform pg_temp.record('active admin is an admin', pg_temp.flag_as(plain,
    'select private.is_admin()'));
  perform pg_temp.record('super admin is an admin', pg_temp.flag_as(sa,
    'select private.is_admin()'));
  perform pg_temp.record('plain admin is not a super admin', not pg_temp.flag_as(plain,
    'select private.is_super_admin()'));
  perform pg_temp.record('super admin is a super admin', pg_temp.flag_as(sa,
    'select private.is_super_admin()'));

  insert into public.admin_audit_events(actor_id, target_id, event)
    values (sa, applicant, 'request_failed');
  insert into public.admin_standing_rules(scope) values ('stuck') returning id into rule;
  insert into public.admin_rule_events(rule_id, version, event, actor_id, snapshot)
    values (rule, 1, 'created', sa, '{}');
  insert into public.domain_events(type) values ('check_event') returning id into domain_event;
  insert into public.agent_actions(event_id, user_id, action) values (domain_event, applicant, 'check');
  insert into public.agent_runs(agent, owner_id, status) values ('career_coach', applicant, 'done');
  insert into public.missions(owner_id, goal, target_role) values (applicant, 'Check', 'Data Analyst');
  insert into public.companies(id, name, verification_status, created_by)
    values (hidden_company, 'Hidden Company', 'pending', applicant);
  insert into public.company_members(company_id, user_id) values (hidden_company, applicant);
  insert into public.jobs(id, company_id, title, work_type, work_mode, experience_level, status)
    values (hidden_job, hidden_company, 'Hidden Job', 'full_time', 'on_site', 'junior', 'draft');
  insert into public.applications(id, job_id, seeker_id) values (application, hidden_job, applicant);
  insert into public.candidate_evidence(application_id, skill, question)
    values (application, 'SQL', 'Check?');
  insert into public.bug_reports(owner_id, severity, description)
    values (applicant, 'low', 'Check report');

  perform pg_temp.record('plain admin cannot read technical audit rows directly', pg_temp.count_as(plain,
    'select count(*) from public.admin_audit_events') = 0);
  perform pg_temp.record('plain admin cannot read standing rules directly', pg_temp.count_as(plain,
    'select count(*) from public.admin_standing_rules') = 0);
  perform pg_temp.record('plain admin cannot read rule events directly', pg_temp.count_as(plain,
    'select count(*) from public.admin_rule_events') = 0);
  perform pg_temp.record('plain admin cannot read domain events directly', pg_temp.count_as(plain,
    'select count(*) from public.domain_events') = 0);
  perform pg_temp.record('plain admin cannot read agent actions directly', pg_temp.count_as(plain,
    'select count(*) from public.agent_actions') = 0);
  perform pg_temp.record('plain admin cannot read agent runs directly', pg_temp.count_as(plain,
    'select count(*) from public.agent_runs') = 0);
  perform pg_temp.record('plain admin cannot read missions directly', pg_temp.count_as(plain,
    'select count(*) from public.missions') = 0);
  perform pg_temp.record('plain admin cannot read preparation evidence directly', pg_temp.count_as(plain,
    'select count(*) from public.candidate_evidence') = 0);
  perform pg_temp.record('plain admin cannot read other profiles directly', pg_temp.count_as(plain,
    format('select count(*) from public.profiles where id = %L', applicant)) = 0);
  perform pg_temp.record('plain admin cannot read all applications directly', pg_temp.count_as(plain,
    'select count(*) from public.applications') = 0);

  perform pg_temp.record('super admin reads technical audit rows directly', pg_temp.count_as(sa,
    'select count(*) from public.admin_audit_events') > 0);
  perform pg_temp.record('super admin reads standing rules directly', pg_temp.count_as(sa,
    'select count(*) from public.admin_standing_rules') > 0);
  perform pg_temp.record('super admin reads rule events directly', pg_temp.count_as(sa,
    'select count(*) from public.admin_rule_events') > 0);
  perform pg_temp.record('super admin reads domain events directly', pg_temp.count_as(sa,
    'select count(*) from public.domain_events') > 0);
  perform pg_temp.record('super admin reads agent actions directly', pg_temp.count_as(sa,
    'select count(*) from public.agent_actions') > 0);
  perform pg_temp.record('super admin reads agent runs directly', pg_temp.count_as(sa,
    'select count(*) from public.agent_runs') > 0);
  perform pg_temp.record('super admin reads missions directly', pg_temp.count_as(sa,
    'select count(*) from public.missions') > 0);
  perform pg_temp.record('super admin reads preparation evidence directly', pg_temp.count_as(sa,
    'select count(*) from public.candidate_evidence') > 0);
  perform pg_temp.record('super admin reads all profiles directly', pg_temp.count_as(sa,
    format('select count(*) from public.profiles where id = %L', applicant)) = 1);
  perform pg_temp.record('super admin reads all applications directly', pg_temp.count_as(sa,
    'select count(*) from public.applications') > 0);
  perform pg_temp.record('seekers still read their own run and mission', pg_temp.count_as(applicant,
    'select count(*) from public.agent_runs') = 1 and pg_temp.count_as(applicant,
    'select count(*) from public.missions') = 1);

  perform pg_temp.record('plain admin keeps bug reports', pg_temp.count_as(plain,
    'select count(*) from public.bug_reports') > 0);
  perform pg_temp.record('plain admin keeps companies', pg_temp.count_as(plain,
    format('select count(*) from public.companies where id = %L', hidden_company)) = 1);
  perform pg_temp.record('plain admin keeps jobs', pg_temp.count_as(plain,
    format('select count(*) from public.jobs where id = %L', hidden_job)) = 1);
  perform pg_temp.record('plain admin keeps company members', pg_temp.count_as(plain,
    format('select count(*) from public.company_members where company_id = %L', hidden_company)) = 1);
  perform pg_temp.record('pending admin reads no staff tables', pg_temp.count_as(pending_admin,
    'select count(*) from public.bug_reports') = 0 and pg_temp.count_as(pending_admin,
    format('select count(*) from public.companies where id = %L', hidden_company)) = 0);
  perform pg_temp.record('locked admin reads no staff tables', pg_temp.count_as(locked_admin,
    'select count(*) from public.bug_reports') = 0);

  set local role service_role;
  rows := public.list_admin_accounts(sa, 50, 0);
  reset role;
  perform pg_temp.record('super admin lists admin accounts without passwords',
    jsonb_array_length(rows) >= 4 and not (rows->0 ? 'temporary_password'));
  perform pg_temp.record('admin list shows who created the account', exists (
    select 1 from jsonb_array_elements(rows) r
    where r->>'id' = invited::text and r->>'admin_created_by' = sa::text));
  perform pg_temp.record('plain admin cannot list admin accounts', pg_temp.refused(format(
    'select public.list_admin_accounts(%L, 50, 0)', plain)));

  set local role service_role;
  rows := public.search_admin_users(plain, 100, 0, null, null);
  reset role;
  perform pg_temp.record('plain admin search hides admin rows',
    exists (select 1 from jsonb_array_elements(rows) r where r->>'id' = seeker::text)
    and not exists (select 1 from jsonb_array_elements(rows) r where r->>'id' = sa::text));
  set local role service_role;
  rows := public.search_admin_users(sa, 100, 0, null, null);
  reset role;
  perform pg_temp.record('super admin search includes admin state',
    exists (select 1 from jsonb_array_elements(rows) r where r->>'id' = sa::text
      and r->>'is_super_admin' = 'true' and r ? 'admin_state'));

  perform pg_temp.record('plain admin cannot read rules or audit', pg_temp.refused(format(
    'select public.admin_read(%L,''rules'')', plain)) and pg_temp.refused(format(
    'select public.admin_read(%L,''audit'')', plain)));
  insert into public.admin_audit_events(actor_id, target_id, event) values (sa, seeker, 'rule_used');
  set local role service_role;
  result := public.admin_read(plain, 'reviews');
  reset role;
  perform pg_temp.record('plain admin review list hides patrol notices', result->'incidents' = '[]'::jsonb);
  set local role service_role;
  result := public.admin_read(sa, 'reviews');
  reset role;
  perform pg_temp.record('super admin review list keeps patrol notices',
    jsonb_array_length(result->'incidents') >= 1);

  update public.profiles set is_super_admin = false where id = second_super;
  perform pg_temp.record('last super admin cannot request deletion', pg_temp.refused(format(
    'select public.request_account_deletion(%L,false)', sa)));
  update public.profiles set is_super_admin = true where id = second_super;
  set local role service_role;
  result := public.admin_change_user(sa, second_super, 'role', 'recruiter');
  reset role;
  perform pg_temp.record('a super admin can be demoted while another remains', result->>'saved' = 'true'
    and exists (select 1 from public.profiles where id = second_super and role = 'recruiter'
      and not is_super_admin));

  for f in select p.oid::regprocedure as signature from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in ('list_admin_accounts', 'provision_admin',
      'reset_admin_account', 'complete_admin_onboarding', 'expire_admin_account') loop
    perform pg_temp.record('backend-only function ' || f.signature::text,
      not has_function_privilege('authenticated', f.signature, 'execute')
      and not has_function_privilege('anon', f.signature, 'execute'));
  end loop;
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from super_results;
do $$ begin
  if exists (select 1 from super_results where not passed) then raise exception 'FAIL: super admin'; end if;
end; $$;
rollback;
