-- Proves only active admins read standing rules and only the backend writes them.
-- Run this check only on a disposable migration replay.
\set ON_ERROR_STOP on
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@example.com', '{}'),
  ('00000000-0000-0000-0000-0000000000a2', 'old-admin@example.com', '{}'),
  ('00000000-0000-0000-0000-0000000000a3', 'seeker@example.com', '{}');
update public.profiles set role = 'admin' where id in ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a2');
update public.profiles set account_status = 'disabled' where id = '00000000-0000-0000-0000-0000000000a2';
insert into public.admin_standing_rules (id, scope) values ('00000000-0000-0000-0000-0000000000b1', 'stuck');
create temp table result (name text, got int, want int);
grant insert on result to authenticated;
set role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
insert into result values ('active admin reads rules', (select count(*) from public.admin_standing_rules), 1);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a2', false);
insert into result values ('disabled admin reads rules', (select count(*) from public.admin_standing_rules), 0);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a3', false);
insert into result values ('seeker reads rules', (select count(*) from public.admin_standing_rules), 0);
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-0000000000a1', false);
do $$ begin
  begin
    insert into public.admin_standing_rules (scope) values ('failed');
    insert into result values ('admin writes a rule directly', 1, 0);
  exception when insufficient_privilege then
    insert into result values ('admin writes a rule directly', 0, 0);
  end;
end $$;
reset role;
do $$ begin
  begin
    insert into public.admin_standing_rules (scope, enabled) values ('failed', true);
    insert into result values ('enabled rule without expiry', 1, 0);
  exception when check_violation then
    insert into result values ('enabled rule without expiry', 0, 0);
  end;
end $$;
do $$ begin
  insert into public.admin_standing_rules (scope, enabled) values ('prep_late', false);
  insert into result values ('late report scope allowed', 1, 1);
exception when check_violation then
  insert into result values ('late report scope allowed', 0, 1);
end $$;
do $$ begin
  begin
    insert into public.admin_standing_rules (scope, enabled) values ('anything', false);
    insert into result values ('unknown scope', 1, 0);
  exception when check_violation then
    insert into result values ('unknown scope', 0, 0);
  end;
end $$;
select name, got, want, case when got = want then 'ok' else 'WRONG' end as check from result;
select case when bool_and(got = want) then 'PASS' else 'FAIL' end as admin_rules from result;
