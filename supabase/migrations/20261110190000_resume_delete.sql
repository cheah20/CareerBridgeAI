-- keep preparation protected by its existing foreign keys
create function public.delete_seeker_resume(actor uuid, resume uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_seeker(actor);
  delete from public.resumes where id = resume and owner_id = actor;
  return found;
exception when foreign_key_violation then
  raise exception 'resume_in_use' using errcode = '23503';
end;
$$;
revoke execute on function public.delete_seeker_resume(uuid, uuid) from public, anon, authenticated;
grant execute on function public.delete_seeker_resume(uuid, uuid) to service_role;
