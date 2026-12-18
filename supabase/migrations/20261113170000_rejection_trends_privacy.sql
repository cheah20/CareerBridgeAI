-- Hide small rejection counts by showing a label when the total is below five.
-- Apply after 20261110230000_rejection_reasons.sql.
create or replace function public.rejection_trends(actor uuid)
returns table(month text, reason public.application_rejection_reason, count text)
language plpgsql security definer set search_path = '' as $$
begin
  perform private.require_actor(actor, 'admin');
  return query select to_char(date_trunc('month', h.changed_at at time zone 'UTC'), 'YYYY-MM'),
    a.rejection_reason, case when count(*) < 5 then 'Fewer than 5' else count(*)::text end
    from public.applications a join public.application_status_history h on h.application_id = a.id
    where h.to_status = 'rejected' and a.rejection_reason is not null
    group by date_trunc('month', h.changed_at at time zone 'UTC'), a.rejection_reason
    order by 1 desc, 2;
end;
$$;
