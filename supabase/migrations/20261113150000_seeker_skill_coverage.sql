-- Add a backend query listing matched and missing required seeker skills.
-- Apply after 20261113130000_job_fit_talent_pool.sql.
create function public.seeker_skill_coverage(actor uuid, required text[])
returns jsonb language plpgsql security definer set search_path = '' as $$
declare owned text[];
begin
  perform private.require_seeker(actor);
  select p.skills into owned from public.seeker_profiles p where p.user_id = actor;
  return (
    select jsonb_build_object(
      'matched', coalesce(jsonb_agg(skill order by position) filter (where matched), '[]'::jsonb),
      'missing', coalesce(jsonb_agg(skill order by position) filter (where not matched), '[]'::jsonb))
    from (
      select skill, position, private.has_term(owned, skill) as matched
      from unnest(required) with ordinality as requirements(skill, position)
    ) coverage
  );
end;
$$;

revoke all on function public.seeker_skill_coverage(uuid, text[]) from public, anon, authenticated;
grant execute on function public.seeker_skill_coverage(uuid, text[]) to service_role;
