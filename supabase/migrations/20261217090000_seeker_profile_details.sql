-- Add language levels, certifications and open to work to seeker profiles.
-- Apply after 20261113200000_seeker_profile_languages.sql.
alter table public.seeker_profiles
  add column language_levels jsonb not null default '[]'::jsonb,
  add column certifications jsonb not null default '[]'::jsonb,
  add column open_to_work boolean not null default false;

create or replace function public.save_seeker_profile(actor uuid, changes jsonb)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_seeker(actor);
  if jsonb_typeof(changes) <> 'object' or changes - array[
    'headline', 'summary', 'skills', 'languages', 'language_levels', 'education', 'experience',
    'certifications', 'open_to_work', 'years_experience', 'preferred_locations'] <> '{}'::jsonb
    or (changes ? 'language_levels' and jsonb_typeof(changes->'language_levels') <> 'array')
    or (changes ? 'certifications' and jsonb_typeof(changes->'certifications') <> 'array') then
    raise exception 'invalid_profile' using errcode = '23514';
  end if;
  insert into public.seeker_profiles(user_id) values (actor) on conflict do nothing;
  update public.seeker_profiles p set
    headline = case when changes ? 'headline' then changes->>'headline' else p.headline end,
    summary = case when changes ? 'summary' then changes->>'summary' else p.summary end,
    skills = case when changes ? 'skills' then array(select jsonb_array_elements_text(changes->'skills')) else p.skills end,
    languages = case
      when changes ? 'language_levels' then array(select item->>'name'
        from jsonb_array_elements(changes->'language_levels') item
        where coalesce(item->>'name', '') <> '')
      when changes ? 'languages' then array(select jsonb_array_elements_text(changes->'languages'))
      else p.languages end,
    language_levels = case
      when changes ? 'language_levels' then changes->'language_levels'
      when changes ? 'languages' then coalesce((
        select jsonb_agg(item) from jsonb_array_elements(p.language_levels) item
        where item->>'name' in (select jsonb_array_elements_text(changes->'languages'))), '[]'::jsonb)
      else p.language_levels end,
    education = coalesce(changes->'education', p.education),
    experience = coalesce(changes->'experience', p.experience),
    certifications = coalesce(changes->'certifications', p.certifications),
    open_to_work = case when changes ? 'open_to_work' then (changes->>'open_to_work')::boolean else p.open_to_work end,
    years_experience = case when changes ? 'years_experience' then (changes->>'years_experience')::numeric else p.years_experience end,
    preferred_locations = case when changes ? 'preferred_locations' then array(select jsonb_array_elements_text(changes->'preferred_locations')) else p.preferred_locations end
    where p.user_id = actor;
  return true;
end;
$$;

revoke all on function public.save_seeker_profile(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.save_seeker_profile(uuid, jsonb) to service_role;
