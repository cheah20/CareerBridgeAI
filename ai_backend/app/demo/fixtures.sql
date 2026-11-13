do $$
declare
  seeker uuid := (select id from auth.users where email='seeker@example.test');
  recruiter uuid := (select id from auth.users where email='recruiter@example.test');
  admin_id uuid := (select id from auth.users where email='admin@example.test');
  company uuid := (select id from public.companies where created_by=recruiter limit 1);
  other_company uuid;
  resume uuid := (select id from public.resumes where owner_id=seeker limit 1);
  job uuid;
  application uuid;
  mission uuid;
  analysis uuid;
  n integer;
  target_status public.application_status;
begin
  if seeker is null or recruiter is null or admin_id is null or company is null or resume is null then
    raise exception 'baseline_required';
  end if;
  update public.companies set name='Fictional Lantern Workshop', registration_no='FICT-0001',
    industry='Fictional software training', location='Fictional Lantern District',
    website='https://lantern.example.test',
    description='Synthetic workshop company for local practice. No real business.',
    verification_status='verified', verified_by=admin_id, verified_at=now() where id=company;
  insert into public.companies(name, description, registration_no, industry, location, website, verification_status)
    values ('Fictional Cloudberry Studio', 'Synthetic studio for local review practice. No real business.',
      'FICT-0002', 'Fictional learning tools', 'Fictional Cloudberry Quarter',
      'https://cloudberry.example.test', 'pending') returning id into other_company;
  update public.jobs set title='Fictional Python Workshop', description='This fictional practice role builds small Python tools and SQL exercises for a synthetic workshop. A typical day includes reviewing sample requirements, writing tests, documenting results and discussing practice projects with the workshop team. No real vacancy is offered.',
    location='Fictional Lantern District', work_mode='remote', required_skills=array['Python','SQL'],
    application_deadline=current_date+30, status='published', published_at=now()
    where company_id=company;
  for n in 2..8 loop
    insert into public.jobs(company_id, created_by, title, description, required_skills,
      location, work_type, work_mode, experience_level, application_deadline, status, published_at)
    values (case when n=8 then other_company else company end, recruiter,
      'Fictional Workshop ' || n,
      case when n in (3,7) then 'Synthetic practice role. No real vacancy.'
        else 'This fictional practice role builds small Python tools and SQL exercises for a synthetic workshop. A typical day includes reviewing sample requirements, writing tests, documenting results and discussing practice projects with the workshop team. No real vacancy is offered.' end, array['Python','SQL'],
      case when n=8 then 'Fictional Cloudberry Quarter' else 'Fictional Lantern District' end,
      'full_time',(case when n=8 then 'hybrid' else 'remote' end)::public.work_mode,'entry',current_date+30,
      (case when n<=6 then 'published' when n=7 then 'pending_review' else 'draft' end)::public.job_status,
      case when n<=6 then now() else null end);
  end loop;
  n := 0;
  for job in select id from public.jobs where company_id=company and status='published' order by title loop
    n := n+1;
    target_status := (array['applied','under_review','shortlisted','interview','withdrawn','rejected'])[n]::public.application_status;
    insert into public.applications(job_id,seeker_id,resume_id,status,cover_note)
      values(job,seeker,resume,'applied','Fictional application history.')
      returning id into application;
    if target_status <> 'applied' then
      update public.applications set status=target_status,
        rejection_reason=case when target_status='rejected' then 'skills'::public.application_rejection_reason else null end
        where id=application;
    end if;
    if n<=2 then
      insert into public.application_requests(application_id,draft,shared_at)
        values(application,'Fictional question: which practice project used SQL?',case when n=1 then now() else null end);
    end if;
  end loop;
  insert into public.admin_standing_rules(version,enabled,scope,allowed_action_ids,expires_at,approved_by,approved_at)
    values(1,true,'approval',array['prepare_evidence_request'],now()+interval '7 days',admin_id,now()),
      (1,true,'stuck',array['create_incident'],now()-interval '1 day',admin_id,now()-interval '2 days');
  insert into public.bug_reports(owner_id,severity,description)
    values(seeker,'low','Fictional example: a practice label needs clarification.'),
      (recruiter,'medium','Fictional example: a workshop description is incomplete.');
  insert into public.missions(owner_id,goal,target_role,deadline)
    values(seeker,'Fictional SQL practice','Python Developer',current_date+7) returning id into mission;
  insert into public.mission_steps(mission_id,n,task,due)
    values(mission,1,'Write a fictional SQL practice example.',current_date-1),
      (mission,2,'Review your practice notes.',current_date);
  insert into public.notifications(user_id,kind,title,body,link)
    values(seeker,'demo','Fictional practice reminder','Prepared automatically. Your practice step is due.','/seeker'),
      (recruiter,'demo','Fictional workshop update','This is synthetic fixture history.','/recruiter');
  insert into public.resume_analyses(owner_id,resume_id,target_role,level,state,result)
    values(seeker,resume,'Python Developer','entry','completed',
      '{"format":2,"file":{"name":"fictional-resume.docx","kind":"docx","method":"docx","pages":1,"words":12,"warnings":[]},"role":{"id":"python-developer","title":"Python Developer","field":"Information & Communication Technology"},"level":"entry","level_label":"Entry","clean_markdown":"Fictional practice: Python and SQL.","markdown":"Fictional practice: Python and SQL.","profile":{"skills":["Python","SQL"],"experience":[],"education":[]},"assessment":{"score":0,"label":"Fictional fixture","skills_detail":[],"parts":{},"notes":[]},"directions":{"model_version":null,"items":[]},"feedback":[],"marker":"Prepared automatically"}')
    returning id into analysis;
  select id into job from public.jobs where company_id=company and status='published' order by title limit 1;
  insert into public.helper_drafts(owner_id,job_id,analysis_id,profile_version,job_version,draft,claims,marker)
    select seeker,job,analysis,p.version,j.draft_version,
      'I practised Python and SQL in a fictional workshop.',
      '[{"skill":"Python","evidence":"listed","source":"fictional fixture"}]', 'Prepared automatically'
      from public.seeker_profiles p join public.jobs j on j.id=job where p.user_id=seeker;
  insert into public.helper_digests(owner_id,day,content)
    values(seeker,current_date,private.helper_content(seeker,clock_timestamp()));
end $$;
