-- Add private company proof uploads, view records and proof setting actions.
-- Apply after 20261110200000_jobs_applications.sql.
create policy "Company proof is backend only" on storage.objects as restrictive
  for all to anon, authenticated
  using (bucket_id <> 'company-documents')
  with check (bucket_id <> 'company-documents');

create table public.company_proof_views (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null,
  created_at timestamptz not null default clock_timestamp()
);
alter table public.company_proof_views enable row level security;
revoke all on public.company_proof_views from public, anon, authenticated, service_role;
grant select, insert on public.company_proof_views to service_role;
create trigger immutable_company_proof_view before update or delete on public.company_proof_views
  for each row execute function private.immutable_admin_event();

create function public.set_company_proof(actor uuid, company uuid, path text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare previous text;
begin
  perform private.require_recruiter(actor, company);
  if path is null or path !~ ('^' || company::text || '/[0-9a-f-]{36}\.(pdf|png|jpeg|webp)$') then
    raise exception 'invalid_proof_path' using errcode = '23514';
  end if;
  select proof_document_path into previous from public.companies where id = company for update;
  if not found then raise exception 'company_missing' using errcode = '42501'; end if;
  update public.companies set proof_document_path = path,
    verification_status = case when verification_status in ('verified', 'rejected')
      then 're_review'::public.verification_status else verification_status end,
    verified_by = null, verified_at = null, rejection_reason = null where id = company;
  return jsonb_build_object('previous', previous);
end;
$$;

create function public.record_company_proof_view(actor uuid, company uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  perform 1 from public.companies where id = company and proof_document_path is not null;
  if not found then raise exception 'proof_missing' using errcode = '42501'; end if;
  insert into public.company_proof_views(company_id) values (company);
  return jsonb_build_object('recorded', true);
end;
$$;
revoke all on function public.set_company_proof(uuid, uuid, text), public.record_company_proof_view(uuid, uuid)
  from public, anon, authenticated;
grant execute on function public.set_company_proof(uuid, uuid, text), public.record_company_proof_view(uuid, uuid)
  to service_role;

create or replace function public.save_company_profile(actor uuid, company uuid, fields jsonb)
returns public.companies language plpgsql security definer set search_path = '' as $$
declare c public.companies;
begin
  perform private.require_recruiter(actor, company);
  if fields is null or jsonb_typeof(fields) <> 'object' or fields - array[
    'name', 'registration_no', 'industry', 'website', 'description', 'location', 'logo_path'] <> '{}'::jsonb then
    raise exception 'invalid_fields' using errcode = '23514';
  end if;
  select * into c from public.companies where id = company for update;
  c := jsonb_populate_record(c, fields);
  update public.companies set name = c.name, registration_no = c.registration_no,
    industry = c.industry, website = c.website, description = c.description, location = c.location,
    logo_path = c.logo_path,
    verification_status = case when verification_status in ('verified', 'rejected')
      then 're_review'::public.verification_status else verification_status end,
    verified_by = null, verified_at = null, rejection_reason = null
    where id = company returning * into c;
  return c;
end;
$$;

