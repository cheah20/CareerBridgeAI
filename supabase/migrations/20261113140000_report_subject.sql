-- Add a subject to bug reports and a mutation that stores it.
-- Apply after 20261110220000_admin_backend.sql.
alter table public.bug_reports add column subject text check (char_length(trim(subject)) between 1 and 160);

create function public.file_bug_report_with_subject(actor uuid, severity text, description text, subject text)
returns public.bug_reports language plpgsql security definer set search_path = '' as $$
declare report public.bug_reports;
begin
  perform private.require_active_account(actor);
  insert into public.bug_reports(owner_id, severity, description, subject)
    values (actor, severity, description, trim(subject)) returning * into report;
  return report;
end;
$$;

revoke all on function public.file_bug_report_with_subject(uuid, text, text, text) from public, anon, authenticated;
grant execute on function public.file_bug_report_with_subject(uuid, text, text, text) to service_role;
