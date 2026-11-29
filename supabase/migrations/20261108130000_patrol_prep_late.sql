-- standing rules may also watch late application reports
alter table public.admin_standing_rules drop constraint admin_standing_rules_scope_check;
alter table public.admin_standing_rules add constraint admin_standing_rules_scope_check
  check (scope in ('stuck', 'failed', 'approval', 'candidate', 'role_guard', 'request_errors', 'data_size', 'prep_late'));
