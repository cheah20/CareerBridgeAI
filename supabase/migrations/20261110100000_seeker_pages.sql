-- Add profile saving and mission step completion mutations.
-- Track mission step versions so finished steps cannot be overwritten.
-- Apply after 20261109110000_seeker_mutations.sql.
alter table public.missions add column steps_version integer not null default 1 check (steps_version > 0);

create function public.save_seeker_profile(actor uuid, changes jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_seeker(actor);
  if jsonb_typeof(changes) <> 'object' or changes - array[
    'headline', 'summary', 'skills', 'education', 'experience', 'years_experience', 'preferred_locations'] <> '{}'::jsonb then
    raise exception 'invalid_profile' using errcode = '23514';
  end if;
  insert into public.seeker_profiles(user_id) values (actor) on conflict do nothing;
  update public.seeker_profiles p set
    headline = case when changes ? 'headline' then changes->>'headline' else p.headline end,
    summary = case when changes ? 'summary' then changes->>'summary' else p.summary end,
    skills = case when changes ? 'skills' then array(select jsonb_array_elements_text(changes->'skills')) else p.skills end,
    education = coalesce(changes->'education', p.education),
    experience = coalesce(changes->'experience', p.experience),
    years_experience = case when changes ? 'years_experience' then (changes->>'years_experience')::numeric else p.years_experience end,
    preferred_locations = case when changes ? 'preferred_locations' then array(select jsonb_array_elements_text(changes->'preferred_locations')) else p.preferred_locations end
    where p.user_id = actor;
  return true;
end;
$$;

create function public.complete_mission_step(actor uuid, mission uuid, step integer, expected_version integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare m public.missions;
begin
  perform private.require_seeker(actor);
  select * into m from public.missions where id = mission and owner_id = actor for update;
  if not found then raise exception 'mission_not_owned' using errcode = '42501'; end if;
  if m.steps_version <> expected_version or m.status <> 'active' then
    raise exception 'stale_mission' using errcode = '40001';
  end if;
  update public.mission_steps set status = 'done', done_at = coalesce(done_at, clock_timestamp())
    where mission_id = mission and n = step;
  if not found then raise exception 'unknown_step' using errcode = '23514'; end if;
  update public.missions set steps_version = steps_version + 1 where id = mission;
  return true;
end;
$$;

revoke all on function public.save_seeker_profile(uuid, jsonb),
  public.complete_mission_step(uuid, uuid, integer, integer) from public, anon, authenticated;
grant execute on function public.save_seeker_profile(uuid, jsonb),
  public.complete_mission_step(uuid, uuid, integer, integer) to service_role;
