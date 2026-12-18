-- Proves error incidents need a live rule, stay immutable and hide from browsers and seekers.
-- Run this check only on a disposable migration replay.
begin;
create temporary table review_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into review_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
do $$
declare
  admin uuid := gen_random_uuid(); seeker uuid := gen_random_uuid(); rule uuid := gen_random_uuid();
  failed uuid := gen_random_uuid(); refused uuid := gen_random_uuid(); stale uuid := gen_random_uuid();
  policy public.admin_standing_rules; permitted boolean; blocked boolean;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (admin, 'review-admin@example.test', '{}'), (seeker, 'review-seeker@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  set local role service_role;
  insert into public.admin_audit_events(id, event) values (failed, 'request_failed'), (refused, 'request_refused');
  insert into public.admin_audit_events(id, event, created_at) values
    (stale, 'request_failed', clock_timestamp() - interval '11 minutes');
  policy := public.edit_admin_rule(admin, rule, 0, 'request_errors', false, array['create_incident'], null);
  permitted := public.apply_admin_rule(rule, 1, failed, 1, 'request_errors');
  reset role;
  perform pg_temp.record('disabled rule refuses error incident', not permitted);
  set local role service_role;
  policy := public.edit_admin_rule(admin, rule, 1, 'request_errors', true, array['create_incident'], clock_timestamp() + interval '1 hour');
  permitted := public.apply_admin_rule(rule, 2, refused, 1, 'request_errors');
  reset role;
  perform pg_temp.record('refused request does not become server error incident', not permitted);
  set local role service_role;
  permitted := public.apply_admin_rule(rule, 2, stale, 1, 'request_errors');
  reset role;
  perform pg_temp.record('old server error is outside alert window', not permitted);
  set local role service_role;
  permitted := public.apply_admin_rule(rule, 2, failed, 2, 'request_errors');
  reset role;
  perform pg_temp.record('wrong source version refuses error incident', not permitted);
  set local role service_role;
  permitted := public.apply_admin_rule(rule, 2, failed, 1, 'request_errors');
  reset role;
  perform pg_temp.record('active rule records server error incident', permitted and exists (
    select 1 from public.admin_audit_events where event = 'rule_used' and target_id = failed and rule_version = 2));
  set local role service_role;
  permitted := public.apply_admin_rule(rule, 2, failed, 1, 'request_errors');
  reset role;
  perform pg_temp.record('error incident cannot replay', not permitted);
  perform pg_temp.record('error record contains structural metadata only', exists (
    select 1 from public.admin_audit_events where id = failed and actor_id is null and target_id is null
      and rule_id is null and rule_version is null and source_version is null));
  begin
    update public.admin_audit_events set event = 'request_refused' where id = failed;
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  perform pg_temp.record('error events cannot change', blocked);
  begin
    delete from public.admin_audit_events where id = failed;
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  perform pg_temp.record('error events cannot be deleted', blocked);
  perform set_config('request.jwt.claim.sub', seeker::text, true);
  set local role authenticated;
  select not exists (select 1 from public.admin_audit_events) into blocked;
  reset role;
  perform pg_temp.record('seeker cannot read server error audit', blocked);
  begin
    set local role authenticated;
    insert into public.admin_audit_events(event) values ('request_failed');
    blocked := false;
  exception when insufficient_privilege then blocked := true; end;
  reset role;
  perform pg_temp.record('browser cannot forge error events', blocked);
end;
$$;
do $$
declare failed integer; total integer;
begin
  select count(*) filter (where not passed), count(*) into failed, total from review_results;
  if failed > 0 then raise exception 'FAIL: % of % checks WRONG', failed, total; end if;
  raise notice 'PASS: % checks ok; rolling back fixtures', total;
end;
$$;
rollback;
