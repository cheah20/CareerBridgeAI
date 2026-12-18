-- Proves alert state changes are backend-only, audited and safe from stale replays.
-- Run this check only on a disposable migration replay.
begin;
create temporary table alert_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into alert_results values(test, coalesce(passed, false));
end;
$$;

do $$
declare
  admin uuid := gen_random_uuid(); seeker uuid := gen_random_uuid(); alert uuid := gen_random_uuid();
  observed timestamptz := clock_timestamp();
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (admin, 'alerts-admin@example.test', '{}'), (seeker, 'alerts-seeker@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;

  begin
    set local role service_role;
    perform public.change_admin_alert(seeker, alert, 'prep_late', observed, 'open', 'investigating', null);
    reset role;
    perform pg_temp.record('seeker cannot change alerts', false);
  exception when insufficient_privilege then
    perform pg_temp.record('seeker cannot change alerts', true);
  end;

  set local role service_role;
  perform public.change_admin_alert(admin, alert, 'prep_late', observed, 'open', 'investigating', null);
  perform public.change_admin_alert(admin, alert, 'prep_late', observed, 'investigating', 'resolved', 'fixed');
  reset role;

  begin
    set local role service_role;
    perform public.change_admin_alert(admin, alert, 'prep_late', observed, 'investigating', 'resolved', 'fixed');
    reset role;
    perform pg_temp.record('stale resolution cannot be replayed', false);
  exception when serialization_failure then
    perform pg_temp.record('stale resolution cannot be replayed', true);
  end;

  perform pg_temp.record('alert state and category persist', exists (
    select 1 from public.admin_alert_states where id = alert and status = 'resolved'
      and observed_at = observed and resolution_category = 'fixed'));
  perform pg_temp.record('one audit event per transition', (
    select count(*) = 2 and count(distinct event) = 2
    from public.admin_audit_events where actor_id = admin and target_id = alert));
  perform pg_temp.record('browser cannot read alert state', not has_table_privilege(
    'authenticated', 'public.admin_alert_states', 'select'));
  perform pg_temp.record('browser cannot mutate alerts', not has_function_privilege(
    'authenticated', 'public.change_admin_alert(uuid,uuid,text,timestamptz,text,text,text)', 'execute'));
end;
$$;
select test, case when passed then 'ok' else 'WRONG' end as result from alert_results order by test;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from alert_results;
rollback;
