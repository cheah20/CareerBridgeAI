-- Add job fit scoring to recommended jobs and a recruiter talent pool search.
-- Apply after 20261110210000_recruiter_backend.sql.
create or replace function public.save_company_job(actor uuid, company uuid, job uuid, fields jsonb)
returns public.jobs language plpgsql security definer set search_path = '' as $$
declare j public.jobs;
begin
  perform private.require_recruiter(actor, company);
  if fields is null or jsonb_typeof(fields) <> 'object' or fields - array['title', 'description',
    'location', 'work_type', 'work_mode', 'experience_level', 'required_skills',
    'education_requirement', 'industry', 'vacancy_count', 'application_deadline', 'salary_min', 'salary_max', 'currency'] <> '{}'::jsonb then
    raise exception 'invalid_fields' using errcode = '23514';
  end if;
  if job is null then
    insert into public.jobs(company_id, created_by, title, work_type, work_mode, experience_level)
      values (company, actor, coalesce(fields->>'title', ''),
        (fields->>'work_type')::public.work_type, (fields->>'work_mode')::public.work_mode,
        (fields->>'experience_level')::public.experience_level) returning * into j;
  else
    select * into j from public.jobs where id = job and company_id = company for update;
    if not found then raise exception 'job_missing' using errcode = '42501'; end if;
    if j.status not in ('draft', 'rejected') then
      raise exception 'job_not_editable' using errcode = '23514';
    end if;
  end if;
  j := jsonb_populate_record(j, fields);
  update public.jobs set title = j.title, description = j.description, location = j.location,
    work_type = j.work_type, work_mode = j.work_mode, experience_level = j.experience_level,
    required_skills = j.required_skills, education_requirement = j.education_requirement,
    industry = j.industry, vacancy_count = j.vacancy_count, application_deadline = j.application_deadline,
    salary_min = j.salary_min, salary_max = j.salary_max, currency = j.currency,
    status = 'draft', reviewed_by = null, reviewed_at = null, review_note = null
    where id = j.id returning * into j;
  return j;
end;
$$;

create function private.has_term(terms text[], term text)
returns boolean language sql immutable set search_path = '' as $$
  select exists (select 1 from unnest(terms) item where lower(trim(item)) = lower(trim(term)))
$$;

drop function public.recommended_jobs(uuid, integer, integer);
create function public.recommended_jobs(actor uuid, page_size integer, page_offset integer,
  location text default null, work_type public.work_type default null,
  experience_level public.experience_level default null, industry text default null,
  min_salary numeric default null, job_id uuid default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_seeker(actor);
  if page_size is null or page_size not between 1 and 100 or page_offset is null or page_offset not between 0 and 10000 then
    raise exception 'invalid_page' using errcode = '23514';
  end if;
  select coalesce(jsonb_agg(to_jsonb(r) order by r.coverage desc, r.published_at desc, r.id), '[]'::jsonb)
  into result from (
    select j.id, j.company_id, c.name as company_name, j.title, j.description, j.location,
      j.work_type, j.work_mode, j.experience_level, j.required_skills, j.education_requirement,
      j.industry, j.vacancy_count, j.application_deadline, j.status, j.published_at,
      j.salary_min, j.salary_max, j.currency, fit.matched_skills, fit.missing_skills,
      cardinality(fit.matched_skills)::float / greatest(cardinality(j.required_skills), 1) as coverage,
      exists (select 1 from public.applications a where a.job_id = j.id and a.seeker_id = actor) as applied
    from public.jobs j
    join public.companies c on c.id = j.company_id
    left join public.seeker_profiles p on p.user_id = actor
    cross join lateral (
      select coalesce(array_agg(skill order by position) filter (where matched), '{}') as matched_skills,
        coalesce(array_agg(skill order by position) filter (where not matched), '{}') as missing_skills
      from (
        select skill, position, private.has_term(p.skills, skill) as matched
        from unnest(j.required_skills) with ordinality as required(skill, position)
      ) requirements
    ) fit
    where j.status = 'published'
      and (recommended_jobs.job_id is null or j.id = recommended_jobs.job_id)
      and (recommended_jobs.location is null or j.location = recommended_jobs.location)
      and (recommended_jobs.work_type is null or j.work_type = recommended_jobs.work_type)
      and (recommended_jobs.experience_level is null or j.experience_level = recommended_jobs.experience_level)
      and (recommended_jobs.industry is null or j.industry = recommended_jobs.industry)
      and (min_salary is null or coalesce(j.salary_max, j.salary_min) >= min_salary)
    order by coverage desc, j.published_at desc, j.id
    limit page_size offset page_offset
  ) r;
  return result;
end;
$$;

create function private.pool_count(total bigint)
returns jsonb language sql immutable set search_path = '' as $$
  select jsonb_build_object('count', case when total not between 1 and 4 then total end,
    'hidden', total between 1 and 4)
$$;

create function public.talent_pool(actor uuid, company uuid, skills text[] default '{}',
  experience_level public.experience_level default null, location text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  perform private.require_recruiter(actor, company);
  if cardinality(skills) > 30 or exists (
    select 1 from unnest(skills) item where item is null or length(trim(item)) not between 1 and 100
  ) then
    raise exception 'invalid_skills' using errcode = '23514';
  end if;
  with requirements as (
    select 'skill'::text as kind, item as value, position
    from unnest(skills) with ordinality as requested(item, position)
    union all
    select 'experience', experience_level::text, 31 where experience_level is not null
    union all
    select 'location', location, 32 where location is not null
  ), pool as (
    select p.user_id, p.skills, p.years_experience, p.preferred_locations
    from public.seeker_profiles p join public.profiles a on a.id = p.user_id
    where a.role = 'job_seeker' and a.account_status = 'active'
  ), excluded as (
    select p.user_id, r.position from pool p cross join requirements r
    where not case r.kind
      when 'skill' then private.has_term(p.skills, r.value)
      when 'location' then cardinality(p.preferred_locations) = 0
        or private.has_term(p.preferred_locations, r.value)
      else coalesce(p.years_experience, 0) >= case r.value
        when 'entry' then 0 when 'junior' then 1 when 'mid' then 3 when 'senior' then 5 else 8 end
    end
  )
  select jsonb_build_object(
    'pool', private.pool_count((select count(*) from pool)),
    'matching', private.pool_count((select count(*) from pool
      where not exists (select 1 from excluded e where e.user_id = pool.user_id))),
    'per_requirement', coalesce((select jsonb_agg(
      jsonb_build_object('kind', r.kind, 'value', r.value) ||
      private.pool_count((select count(*) from excluded e where e.position = r.position))
      order by r.position) from requirements r), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

revoke all on function private.has_term(text[], text), private.pool_count(bigint) from public, anon, authenticated;
revoke all on function public.talent_pool(uuid, uuid, text[], public.experience_level, text),
  public.recommended_jobs(uuid, integer, integer, text, public.work_type, public.experience_level, text, numeric, uuid)
  from public, anon, authenticated;
grant execute on function public.talent_pool(uuid, uuid, text[], public.experience_level, text),
  public.recommended_jobs(uuid, integer, integer, text, public.work_type, public.experience_level, text, numeric, uuid)
  to service_role;
