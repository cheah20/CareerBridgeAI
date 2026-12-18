-- Proves company proof uploads are private, validated, reviewed and audited.
-- Run this check only on a disposable migration replay.
begin;
-- Let the policy counterexample reach row security in the replay stub.
grant select on storage.objects to anon, authenticated;
create temporary table proof_results(test text, passed boolean) on commit drop;
create function pg_temp.record(test text, passed boolean) returns void language plpgsql as $$
begin
  insert into proof_results values (test, coalesce(passed, false));
  raise notice '%: %', case when coalesce(passed, false) then 'ok' else 'WRONG' end, test;
end;
$$;
create function pg_temp.refused(statement text) returns boolean language plpgsql as $$
begin
  set local role service_role;
  execute statement;
  reset role;
  return false;
exception when insufficient_privilege or check_violation then
  reset role;
  return true;
end;
$$;
create policy "proof check permissive counterexample" on storage.objects for select to anon, authenticated
  using (bucket_id = 'company-documents');
do $$
declare
  recruiter uuid := gen_random_uuid(); other uuid := gen_random_uuid();
  seeker uuid := gen_random_uuid(); admin uuid := gen_random_uuid();
  company uuid := gen_random_uuid(); foreign_company uuid := gen_random_uuid();
  path text; second_path text; previous text; actor uuid; n integer;
begin
  insert into auth.users(id, email, raw_user_meta_data) values
    (recruiter, 'proof-recruiter@example.test', '{"role":"recruiter"}'),
    (other, 'proof-other@example.test', '{"role":"recruiter"}'),
    (seeker, 'proof-seeker@example.test', '{}'), (admin, 'proof-admin@example.test', '{}');
  update public.profiles set role = 'admin' where id = admin;
  insert into public.companies(id, name) values (company, 'Synthetic proof company'), (foreign_company, 'Synthetic other company');
  insert into public.company_members(company_id, user_id) values (company, recruiter), (foreign_company, other);
  path := company::text || '/' || gen_random_uuid()::text || '.pdf';
  second_path := company::text || '/' || gen_random_uuid()::text || '.png';
  perform pg_temp.record('proof bucket is private and bounded', exists (
    select 1 from storage.buckets where id = 'company-documents' and not public and file_size_limit = 5242880
      and allowed_mime_types = array['application/pdf', 'image/png', 'image/jpeg']));
  perform pg_temp.record('foreign recruiter cannot attach proof', pg_temp.refused(format('select public.set_company_proof(%L,%L,%L)', other, company, path)));
  perform pg_temp.record('seeker cannot attach proof', pg_temp.refused(format('select public.set_company_proof(%L,%L,%L)', seeker, company, path)));
  perform pg_temp.record('wrong company path refused', pg_temp.refused(format('select public.set_company_proof(%L,%L,%L)', recruiter, company, foreign_company::text || '/' || gen_random_uuid()::text || '.pdf')));
  perform pg_temp.record('wrong file type refused', pg_temp.refused(format('select public.set_company_proof(%L,%L,%L)', recruiter, company, company::text || '/' || gen_random_uuid()::text || '.html')));
  perform pg_temp.record('profile save cannot set proof path', pg_temp.refused(format('select public.save_company_profile(%L,%L,%L)', recruiter, company, jsonb_build_object('proof_document_path', path))));
  set local role service_role;
  previous := public.set_company_proof(recruiter, company, path)->>'previous';
  reset role;
  perform pg_temp.record('first upload has no previous proof', previous is null);
  update public.companies set verification_status = 'verified' where id = company;
  set local role service_role;
  previous := public.set_company_proof(recruiter, company, second_path)->>'previous';
  perform public.record_company_proof_view(admin, company);
  reset role;
  perform pg_temp.record('replacement returns previous path', previous = path);
  perform pg_temp.record('replacement needs review', exists(select 1 from public.companies where id = company and proof_document_path = second_path and verification_status = 're_review'));
  perform pg_temp.record('admin view records minimal event', (select count(*) = 1 from public.company_proof_views where company_id = company));
  perform pg_temp.record('audit cannot be deleted', pg_temp.refused('delete from public.company_proof_views'));
  foreach actor in array array[recruiter, other, seeker] loop
    perform pg_temp.record('nonadmin view refused', pg_temp.refused(format('select public.record_company_proof_view(%L,%L)', actor, company)));
  end loop;
  insert into storage.objects(bucket_id, name) values ('company-documents', second_path);
  foreach actor in array array[recruiter, other, seeker, admin] loop
    perform set_config('request.jwt.claim.sub', actor::text, true);
    set local role authenticated;
    select count(*) into n from storage.objects where bucket_id = 'company-documents';
    reset role;
    perform pg_temp.record('direct proof storage read denied', n = 0);
  end loop;
  set local role anon;
  select count(*) into n from storage.objects where bucket_id = 'company-documents';
  reset role;
  perform pg_temp.record('anonymous storage read denied', n = 0);
  perform pg_temp.record('browser cannot call proof mutations',
    not has_function_privilege('authenticated', 'public.set_company_proof(uuid,uuid,text)', 'execute')
    and not has_function_privilege('anon', 'public.record_company_proof_view(uuid,uuid)', 'execute'));
  perform pg_temp.record('storage writes explicitly denied', exists(select 1 from pg_policies
    where schemaname = 'storage' and tablename = 'objects' and policyname = 'Company proof is backend only'
      and permissive = 'RESTRICTIVE' and cmd = 'ALL'));
end;
$$;
select case when bool_and(passed) then 'PASS' else 'FAIL' end as result from proof_results;
rollback;
