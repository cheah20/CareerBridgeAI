-- Add breakdowns to the talent pool result while hiding small counts.
-- Counts of 1 to 4 are shown as 1 so small numbers stay hidden.
-- Apply after 20261113130000_job_fit_talent_pool.sql.
create or replace function public.talent_pool(actor uuid, company uuid, skills text[] default '{}',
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
  ), lacking as (
    select user_id, count(*) as misses, min(position) as only_position from excluded group by user_id
  ), fit as (
    select (select count(*) from pool) - (select count(*) from lacking) as total
  ), steps as (
    select r.kind, r.value, r.position,
      (select count(*) from excluded e where e.position = r.position) as shut_out,
      (select count(*) from lacking l where l.misses = 1 and l.only_position = r.position) as freed
    from requirements r
  ), shown as (
    select s.kind, s.value, s.position, s.shut_out,
      case when f.total between 1 and 4 or s.freed between 1 and 4 then 1 else s.freed end as unlocked,
      case when f.total between 1 and 4 or s.freed between 1 and 4 then 1 else f.total + s.freed end as fit_without
    from steps s cross join fit f
  )
  select jsonb_build_object(
    'pool', private.pool_count((select count(*) from pool)),
    'matching', private.pool_count((select total from fit)),
    'per_requirement', coalesce((select jsonb_agg(
      jsonb_build_object('kind', r.kind, 'value', r.value) ||
      private.pool_count((select count(*) from excluded e where e.position = r.position))
      order by r.position) from requirements r), '[]'::jsonb),
    'breakdown', coalesce((select jsonb_agg(jsonb_build_object(
      'kind', s.kind, 'value', s.value,
      'shut_out_alone', private.pool_count(s.shut_out),
      'fit_without', private.pool_count(s.fit_without),
      'unlocked', private.pool_count(s.unlocked))
      order by s.position) from shown s), '[]'::jsonb)
  ) into result;
  return result;
end;
$$;

revoke all on function public.talent_pool(uuid, uuid, text[], public.experience_level, text)
  from public, anon, authenticated;
grant execute on function public.talent_pool(uuid, uuid, text[], public.experience_level, text)
  to service_role;
