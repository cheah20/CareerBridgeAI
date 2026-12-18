-- Hide removed resume files while still checking whether they exist.
-- Apply after 20261110200000_jobs_applications.sql.
create function private.resume_file_available(path text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.resumes r where r.storage_path = path
    and not coalesce((r.parsed_data->>'file_removed')::boolean, false)
    and (r.owner_id = auth.uid() or private.is_resume_shared_with_me(r.id)));
$$;
revoke all on function private.resume_file_available(text) from public, anon;
grant execute on function private.resume_file_available(text) to authenticated;

create policy "Removed resume files stay private" on storage.objects as restrictive
for select to authenticated using (bucket_id <> 'resumes' or private.resume_file_available(name));
