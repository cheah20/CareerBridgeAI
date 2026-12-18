-- Add languages to seeker profiles and save them through the profile mutation.
-- Apply after 20261110100000_seeker_pages.sql.
alter table public.seeker_profiles
  add column languages text[] not null default '{}';

create or replace function public.save_seeker_profile(actor uuid, changes jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_seeker(actor);
  if jsonb_typeof(changes) <> 'object' or changes - array[
    'headline', 'summary', 'skills', 'languages', 'education', 'experience', 'years_experience', 'preferred_locations'] <> '{}'::jsonb then
    raise exception 'invalid_profile' using errcode = '23514';
  end if;
  insert into public.seeker_profiles(user_id) values (actor) on conflict do nothing;
  update public.seeker_profiles p set
    headline = case when changes ? 'headline' then changes->>'headline' else p.headline end,
    summary = case when changes ? 'summary' then changes->>'summary' else p.summary end,
    skills = case when changes ? 'skills' then array(select jsonb_array_elements_text(changes->'skills')) else p.skills end,
    languages = case when changes ? 'languages' then array(select jsonb_array_elements_text(changes->'languages')) else p.languages end,
    education = coalesce(changes->'education', p.education),
    experience = coalesce(changes->'experience', p.experience),
    years_experience = case when changes ? 'years_experience' then (changes->>'years_experience')::numeric else p.years_experience end,
    preferred_locations = case when changes ? 'preferred_locations' then array(select jsonb_array_elements_text(changes->'preferred_locations')) else p.preferred_locations end
    where p.user_id = actor;
  return true;
end;
$$;
