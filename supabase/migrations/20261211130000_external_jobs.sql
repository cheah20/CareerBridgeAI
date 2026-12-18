-- Add outside job listings kept apart from verified jobs and a save mutation.
-- Apply after 20261015220000_initial_schema.sql.
create table public.external_jobs (
  id uuid primary key default gen_random_uuid(),
  source text not null check (source in ('jooble')),
  source_id text,
  url text not null unique check (url ~ '^https?://'),
  title text not null,
  company text,
  location text,
  snippet text,
  salary text,
  posted_at timestamptz,
  skills text[] not null default '{}',
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now()
);
create index external_jobs_last_seen on public.external_jobs(last_seen desc);

alter table public.external_jobs enable row level security;
revoke all on public.external_jobs from public, anon, authenticated, service_role;
grant select on public.external_jobs to authenticated, service_role;

create policy "Seekers read outside listings" on public.external_jobs for select to authenticated
  using (exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'job_seeker' and p.account_status = 'active'
  ));

create function public.save_external_jobs(rows jsonb, keep integer default 2000)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare saved integer; expired integer; trimmed integer;
begin
  insert into public.external_jobs(source, source_id, url, title, company, location, snippet, salary, posted_at, skills)
  select r->>'source', r->>'source_id', r->>'url', r->>'title', r->>'company', r->>'location', r->>'snippet',
    r->>'salary', (r->>'posted_at')::timestamptz, array(select jsonb_array_elements_text(coalesce(r->'skills', '[]')))
  from jsonb_array_elements(rows) r
  on conflict (url) do update set source_id = excluded.source_id, title = excluded.title,
    company = excluded.company, location = excluded.location, snippet = excluded.snippet, salary = excluded.salary,
    posted_at = excluded.posted_at, skills = excluded.skills, last_seen = now();
  get diagnostics saved = row_count;
  delete from public.external_jobs where last_seen < now() - interval '14 days';
  get diagnostics expired = row_count;
  delete from public.external_jobs where id in (
    select id from public.external_jobs order by last_seen desc, first_seen desc offset greatest(keep, 0));
  get diagnostics trimmed = row_count;
  return jsonb_build_object('saved', saved, 'expired', expired, 'trimmed', trimmed);
end;
$$;
revoke all on function public.save_external_jobs(jsonb, integer) from public, anon, authenticated;
grant execute on function public.save_external_jobs(jsonb, integer) to service_role;
