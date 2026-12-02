begin;
-- owner-run synthetic history uses explicit timestamps without editing immutable rows
alter table public.applications disable trigger log_application_status;
do $$
declare
  seeker uuid := (select id from auth.users where email='seeker@example.test');
  recruiter uuid := (select id from auth.users where email='recruiter@example.test');
  admin_id uuid := (select id from auth.users where email='admin@example.test');
  company uuid := (select id from public.companies where created_by=recruiter limit 1);
  companies uuid[];
  recruiters uuid[];
  seekers uuid[];
  jobs uuid[];
  resume uuid := (select id from public.resumes where owner_id=seeker limit 1);
  job uuid;
  application uuid;
  mission uuid;
  analysis uuid;
  run uuid;
  task uuid;
  event uuid;
  n integer;
  org integer;
  arrival integer;
  day_offset integer;
  within_day integer;
  applicant uuid;
  reviewer uuid;
  submitted timestamptz;
  step_interval interval;
  target_status public.application_status;
  previous_status public.application_status;
  titles text[] := array['Python Developer','Junior Data Analyst','Customer Support Executive','Accounts Assistant','Graphic Designer','Human Resources Executive','Digital Marketing Executive'];
  locations text[] := array['Kuala Lumpur','George Town','Johor Bahru','Ipoh','Shah Alam','Kuching','Melaka','Kota Kinabalu'];
  industries text[] := array['Software','Analytics','Customer services','Accounting','Design','Recruitment','Marketing','Learning'];
  names text[] := array['Senjapucuk Byte Studio Sdn Bhd','Embunranting Analytics Sdn Bhd','Bayukenari Support Sdn Bhd','Nilamseruni Accounts Sdn Bhd','Melurawan Design Sdn Bhd','Cemarapagi Talent Sdn Bhd','Suteradahan Media Sdn Bhd','Delimaredup Learning Sdn Bhd'];
begin
  if to_regclass('demo.passwords') is null then
    raise exception 'local_demo_required';
  end if;
  if seeker is null or recruiter is null or admin_id is null or company is null or resume is null then
    raise exception 'baseline_required';
  end if;
  select array_agg(id order by email='recruiter@example.test' desc,email) into recruiters from public.profiles where role='recruiter';
  select array_agg(id order by email='seeker@example.test' desc,email) into seekers from public.profiles where role='job_seeker';
  companies := array[company];
  for n in 1..8 loop
    if n>1 then
      insert into public.companies(name) values(names[n]) returning id into company;
      companies := array_append(companies,company);
    end if;
    update public.companies set name=names[n], registration_no='DEMO-202401-' || lpad(n::text,4,'0'),
      industry=industries[n], location=locations[n], website='https://company-' || n || '.example.test',
      description=names[n] || ' is a fictional ' || lower(industries[n]) || ' team based in ' || locations[n] || '. Our small team develops useful services, supports customers and learns together. This is synthetic demonstration data.',
      verification_status=(case when n<=5 then 'verified' when n<=7 then 'pending' else 'rejected' end)::public.verification_status,
      verified_by=case when n<=5 then admin_id end, verified_at=case when n<=5 then current_date-34 end,
      rejection_reason=case when n=8 then 'The synthetic proof does not show the complete registration details.' end,
      proof_document_path=case when n in (6,7) then company::text || '/demo-proof.pdf' end,
      created_at=case when n<=5 then current_date-35 else current_date-14+n end where id=company;
  end loop;
  update public.seeker_profiles set preferred_locations = array[]::text[]
    where user_id in (seekers[8], seekers[15], seekers[29]);
  company := companies[1];
  for n in 2..6 loop
    insert into public.company_members(company_id,user_id,member_role)
      values(companies[case when n=6 then 1 else n end],recruiters[n],'recruiter');
  end loop;
  for n in 1..35 loop
    org := case when n<=14 then 1 else 2+(n%4) end;
    if n=1 then
      select id into job from public.jobs where company_id=company limit 1;
    else
      insert into public.jobs(company_id,title,work_type,work_mode,experience_level)
        values(companies[org],titles[1+(n-1)%7],'full_time','hybrid','entry') returning id into job;
    end if;
    jobs := array_append(jobs,job);
    update public.jobs set company_id=companies[org],created_by=recruiters[case when org=1 then 1 else org end],
      title=titles[1+(n-1)%7],
      description=case when n in (3,17,27) then 'Help our team with daily work.' else
        (array[
          'Build Python services, write SQL queries and maintain automated tests. Work with designers and support colleagues to turn small requirements into reliable tools.',
          'Clean spreadsheet data, write SQL queries and prepare weekly summaries. Discuss patterns with colleagues and explain the limits of the available data.',
          'Answer customer questions, investigate reported problems and maintain clear support notes. Work with the product team to improve common help articles.',
          'Maintain bookkeeping records, reconcile entries and prepare supporting documents. Check spreadsheet formulas and work with colleagues to resolve missing details.',
          'Create illustrations and layouts for learning materials. Discuss briefs, prepare drafts, organise source files and incorporate feedback from the project team.',
          'Coordinate interview schedules, maintain recruitment records and answer process questions. Help colleagues prepare clear role descriptions and onboarding checklists.',
          'Draft useful articles, prepare content calendars and review campaign analytics. Work with designers and support colleagues to explain services in plain language.'
        ])[1+(n-1)%7] || ' We provide a structured induction, weekly feedback and time to learn. Please bring examples of relevant practice or work. This is a synthetic demonstration vacancy.'  end,
      required_skills=case (n-1)%7 when 0 then array['Python','SQL'] when 1 then array['SQL','Excel']
        when 2 then array['Communication','Customer Service'] when 3 then array['Excel','Bookkeeping']
        when 4 then array['Design','Illustration'] when 5 then array['Communication','Recruitment'] else array['Content Writing','Analytics'] end,
      experience_level=(case when (n-1)%7=1 then 'junior' when n%5=0 then 'mid' else 'entry' end)::public.experience_level,
      location=locations[org],work_mode=(case when n%3=0 then 'remote' when n%3=1 then 'hybrid' else 'on_site' end)::public.work_mode,
      industry=industries[org], salary_min=2200+n*150, salary_max=3400+n*150,
      application_deadline=current_date+14+(n%15),
      status=(case when n<=23 then 'published' when n<=27 then 'pending_review' when n<=30 then 'draft' when n<=34 then 'closed' else 'rejected' end)::public.job_status,
      review_note=case when n=35 then 'Please describe the duties and required skills more clearly.' end,
      published_at=case when n<=23 or n between 31 and 34 then current_date-30-(n%4) end,
      closed_at=case when n between 31 and 34 then current_date-2 end,
      created_at=current_date-30-(n%4) where id=job;
    if n<=23 or n>=31 then
      update public.jobs set status='pending_review' where id=job;
      perform public.review_company_job(admin_id,job,
        (case when n=35 then 'rejected' else 'published' end)::public.job_status,
        case when n=35 then 'Please describe the duties and required skills more clearly.'
          else 'Checked this synthetic posting.' end);
      update public.jobs set published_at=case when n<>35 then current_date-30-(n%4) end,
        status=(case when n between 31 and 34 then 'closed' when n=35 then 'rejected' else 'published' end)::public.job_status
        where id=job;
    end if;
  end loop;
  for n in 1..90 loop
    applicant := seekers[1+(n-1)%30];
    job := jobs[1+((n-1)%30 + ((n-1)/30)*7)%23];
    select created_by into reviewer from public.jobs where id=job;
    arrival := (n-1)%15;
    day_offset := case when arrival<1 then 0 when arrival<3 then 1 when arrival<7 then 2 when arrival<12 then 3 else 4 end;
    within_day := arrival-case day_offset when 0 then 0 when 1 then 1 when 2 then 3 when 3 then 7 else 12 end;
    submitted := current_date-30+(((n-1)/15)*5+day_offset)*interval '1 day'+(8+within_day*2)*interval '1 hour';
    target_status := (array['applied','under_review','shortlisted','interview','hired','rejected','withdrawn'])[1+(n%7)]::public.application_status;
    if submitted::date>current_date-7 and target_status in ('hired','rejected') then
      target_status := 'under_review';
    end if;
    step_interval := least(2,greatest(0,((current_date-submitted::date)-1)/4))*interval '1 day'+interval '1 hour';
    insert into public.applications(job_id,seeker_id,resume_id,status,cover_note,applied_at,withdrawn_at,rejection_reason,
      interview_at,interview_mode,interview_place,interview_link,interview_note)
      values(job,applicant,(select id from public.resumes where owner_id=applicant order by created_at limit 1),target_status,
        'Synthetic application: I would like to discuss my relevant practice projects.',submitted,
        case when target_status='withdrawn' then submitted+4*step_interval end,
        case when target_status='rejected' then 'skills'::public.application_rejection_reason end,
        case when target_status in ('interview','hired') then case when target_status='hired' then submitted+3*step_interval else current_date+3+interval '10 hours' end end,
        case when target_status in ('interview','hired') then 'video' end,
        null,case when target_status in ('interview','hired') then 'https://meeting.example.test/demo' end,
        case when target_status in ('interview','hired') then 'Discuss a synthetic project and ask questions about the role.' end)
      returning id into application;
    insert into public.application_status_history(application_id,to_status,changed_at)
      values(application,'applied',submitted);
    previous_status := 'applied';
    if target_status <> 'applied' then
      if target_status not in ('withdrawn') then
        insert into public.application_status_history(application_id,from_status,to_status,changed_by,changed_at)
          values(application,previous_status,'under_review',reviewer,submitted+1*step_interval);
        previous_status := 'under_review';
      end if;
      if target_status in ('shortlisted','interview','hired') then
        insert into public.application_status_history(application_id,from_status,to_status,changed_by,changed_at)
          values(application,previous_status,'shortlisted',reviewer,submitted+2*step_interval);
        previous_status := 'shortlisted';
      end if;
      if target_status in ('interview','hired') then
        insert into public.application_status_history(application_id,from_status,to_status,changed_by,changed_at)
          values(application,previous_status,'interview',reviewer,submitted+3*step_interval);
        previous_status := 'interview';
      end if;
      if target_status <> previous_status then
        insert into public.application_status_history(application_id,from_status,to_status,changed_by,changed_at)
          values(application,previous_status,target_status,case when target_status='withdrawn' then applicant else reviewer end,submitted+4*step_interval);
      end if;
    end if;
    if n<=10 and target_status not in ('hired','rejected','withdrawn') then
      insert into public.application_requests(application_id,draft,shared_at,reply,replied_at)
        values(application,'Which practice project best demonstrates your skills?',
          case when n%3<>0 then submitted+interval '5 hours' end,
          case when n%3=1 then 'My synthetic team project included planning, checking and documenting the work.' end,
          case when n%3=1 then submitted+interval '6 hours' end);
    end if;
  end loop;
  insert into public.request_approvals(request_id,recruiter_id,draft,version,expires_at,consumed_at)
    select r.id,j.created_by,r.draft,r.version,r.shared_at+interval '10 minutes',r.shared_at
      from public.application_requests r join public.applications a on a.id=r.application_id
      join public.jobs j on j.id=a.job_id where r.shared_at is not null;
  insert into public.admin_standing_rules(version,enabled,scope,allowed_action_ids,expires_at,approved_by,approved_at)
    values(1,true,'approval',array['prepare_evidence_request'],now()+interval '7 days',admin_id,current_date-34),
      (1,true,'stuck',array['create_incident'],now()-interval '1 day',admin_id,now()-interval '25 days'),
      (2,false,'failed',array['create_incident'],now()+interval '3 days',admin_id,now()-interval '10 days');
  insert into public.admin_rule_events(rule_id,version,event,actor_id,snapshot)
    select id,version,case when not enabled then 'revoked' else 'enabled' end,admin_id,
      jsonb_build_object('version',version,'enabled',enabled,'scope',scope,'allowed_action_ids',allowed_action_ids,'expires_at',expires_at)
      from public.admin_standing_rules;
  for n in 1..4 loop
    insert into public.bug_reports(owner_id,severity,description,status,created_at)
      values(seeker,(array['low','medium','high','low'])[n],
        (array['The profile hint needs a clearer example.','A job description is missing daily duties.','The application history label is difficult to read.','The digest link should open the current plan.'])[n],
        (array['open','investigating','resolved','closed'])[n],current_date-12+n);
  end loop;
  insert into public.user_agent_settings(user_id,coach_on,job_alerts,reminders_on,job_helper,helper_drafts)
    values(seeker,true,true,true,true,true) on conflict(user_id) do update set
      coach_on=true,job_alerts=true,reminders_on=true,job_helper=true,helper_drafts=true;
  for n in 1..3 loop
    insert into public.agent_runs(agent,owner_id,goal,status,steps_used,tokens_used,started_at,finished_at)
      values('career_coach',seeker,'Synthetic historical practice preparation',
        (case when n=3 then 'failed' else 'done' end)::public.run_status,1,0,current_date-n,current_date-n+interval '1 second') returning id into run;
    insert into public.agent_steps(run_id,n,tool,input_summary,result_summary,status,created_at)
      values(run,1,'read_resume', '',case when n=3 then 'analysis_missing' else '2 skills found' end,
        (case when n=3 then 'failed' else 'ok' end)::public.step_status,current_date-n);
  end loop;
  insert into public.notifications(user_id,kind,title,body,link)
    values(admin_id,'demo','Review queue ready','Two companies and four jobs are waiting for review.','/admin/companies');
  insert into public.missions(owner_id,goal,target_role,deadline)
    values(seeker,'Build a SQL project portfolio','Python Developer',current_date+7) returning id into mission;
  insert into public.mission_steps(mission_id,n,task,due)
    values(mission,1,'Write a fictional SQL practice example.',current_date-1),
      (mission,2,'Review your practice notes.',current_date);
  insert into public.notifications(user_id,kind,title,body,link)
    values(seeker,'demo','Your practice step is due','Prepared automatically. Your practice step is due.','/seeker'),
      (recruiter,'demo','New applications to review','This is synthetic fixture history.','/recruiter');
  insert into public.resume_analyses(owner_id,resume_id,target_role,level,state,result)
    values(seeker,resume,'Python Developer','entry','completed',
      '{"format":2,"file":{"name":"fictional-resume.docx","kind":"docx","method":"docx","pages":1,"words":12,"warnings":[]},"role":{"id":"python-developer","title":"Python Developer","field":"Information & Communication Technology"},"level":"entry","level_label":"Entry","clean_markdown":"Fictional practice: Python and SQL.","markdown":"Fictional practice: Python and SQL.","profile":{"skills":["Python","SQL"],"experience":[],"education":[]},"assessment":{"score":0,"label":"Fictional fixture","skills_detail":[],"parts":{},"notes":[]},"directions":{"model_version":null,"items":[]},"feedback":[],"marker":"Prepared automatically"}')
    returning id into analysis;
  select id into job from public.jobs where status='published' and title='Python Developer'
    and private.scout_result(seeker,id)->>'suggested'='true' order by created_at,id limit 1;
  select id into event from public.domain_events where type='job_published' and entity_id=job
    and scout_version=(select scout_version from public.jobs where id=job);
  insert into public.agent_tasks(event_id,owner_id,action,job_id,source_version,state,attempts,created_at,finished_at,output)
    select event,seeker,'scout',job,scout_version,'completed',1,current_date,clock_timestamp(),private.scout_result(seeker,job)
      from public.jobs where id=job returning id into task;
  insert into public.helper_notice_items(task_id,owner_id,job_id,source_version)
    select task,seeker,job,scout_version from public.jobs where id=job;
  insert into public.helper_drafts(owner_id,job_id,analysis_id,profile_version,job_version,draft,claims,marker)
    select seeker,job,analysis,p.version,j.scout_version,
      'I practised Python and SQL in a fictional workshop.',
      '[{"skill":"Python","evidence":"listed","source":"fictional fixture"}]', 'Prepared automatically'
      from public.seeker_profiles p join public.jobs j on j.id=job where p.user_id=seeker;
  insert into public.helper_digests(owner_id,day,content)
    values(seeker,current_date,private.helper_content(seeker,clock_timestamp()));
  insert into public.resume_analyses(owner_id,resume_id,target_role,level,state,result)
    select r.owner_id,r.id,p.headline,'entry','completed',a.result || jsonb_build_object(
        'role',jsonb_build_object('id',lower(replace(p.headline,' ','-')),'title',p.headline),
        'profile',jsonb_build_object('skills',to_jsonb(p.skills),'experience',p.experience,'education',p.education),
        'clean_markdown','Synthetic practice: ' || array_to_string(p.skills,', '),
        'markdown','Synthetic practice: ' || array_to_string(p.skills,', '))
      from public.resumes r join public.seeker_profiles p on p.user_id=r.owner_id
      cross join public.resume_analyses a where a.id=analysis and r.owner_id<>seeker;
end $$;
alter table public.applications enable trigger log_application_status;

commit;
