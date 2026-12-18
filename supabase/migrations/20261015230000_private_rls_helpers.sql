-- Move row security helper functions into the private schema so the public API cannot call them.
-- Existing policies keep working because they still point at the same function.
-- Apply after 20261015220000_initial_schema.sql.

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated, service_role;

alter function public.is_admin() set schema private;
alter function public.is_company_member(uuid) set schema private;
alter function public.is_applicant_of_my_company(uuid) set schema private;
alter function public.is_resume_shared_with_me(uuid) set schema private;

do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;
