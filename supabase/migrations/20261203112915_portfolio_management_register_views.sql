-- All views are read-only projections of existing records and honor underlying RLS.
create view public.ppm_portfolio_comparison with (security_invoker=true) as
select p.id,p.project_code,p.name,p.portfolio_id,po.name portfolio_name,p.lifecycle_status,p.start_date,p.target_end_date,
 ph.phase_name,ph.phase_code,ph.progress_percent phase_progress_percent,
 w.week_end reported_week_end,w.overall_progress_percent reported_progress_percent,w.reported_health_status,w.reported_health_reason,w.status weekly_update_status,
 m.milestone_count,m.milestones_with_actual_date,d.deliverable_count,d.accepted_deliverable_count,
 cr.open_change_request_count,r.escalated_unresolved_risk_count
from public.projects p
left join public.portfolios po on po.id=p.portfolio_id
left join public.project_current_phase ph on ph.project_id=p.id
left join lateral (select week_end,overall_progress_percent,reported_health_status,reported_health_reason,status from public.project_weekly_updates w
 where w.project_id=p.id and w.status in ('submitted','reviewed') order by week_end desc,week_start desc,id limit 1) w on true
left join lateral (select count(*) milestone_count,count(*) filter(where actual_due_date is not null) milestones_with_actual_date from public.project_milestones m where m.project_id=p.id having count(*)>0) m on true
left join lateral (select count(*) deliverable_count,count(*) filter(where acceptance_status='accepted') accepted_deliverable_count from public.contract_deliverables d where d.project_id=p.id having count(*)>0) d on true
left join lateral (select count(*) filter(where status not in ('closed','cancelled','rejected')) open_change_request_count from public.project_change_requests cr where cr.project_id=p.id having count(*)>0) cr on true
left join lateral (select count(*) filter(where is_escalated and resolved_date is null) escalated_unresolved_risk_count from public.project_risks r where r.project_id=p.id having count(*)>0) r on true
where exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active);
create view public.ppm_portfolio_change_requests with (security_invoker=true) as
select r.id,r.project_id,p.project_code,p.name project_name,p.portfolio_id,po.name portfolio_name,r.cr_reference,r.title,r.priority,r.status,r.submitted_at,r.target_decision_at,r.implementation_status,r.implementation_due_date,r.decided_at,r.updated_at
from public.project_change_requests r join public.projects p on p.id=r.project_id left join public.portfolios po on po.id=p.portfolio_id
where exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active);
create view public.ppm_portfolio_deliverables with (security_invoker=true) as
select d.id,d.project_id,p.project_code,p.name project_name,p.portfolio_id,po.name portfolio_name,d.deliverable_code,d.name,d.status,d.acceptance_status,d.baseline_submission_date,d.approved_revised_submission_date,d.forecast_submission_date,d.actual_submission_date,d.baseline_acceptance_date,d.approved_revised_acceptance_date,d.forecast_acceptance_date,d.accepted_at,d.due_date,d.updated_at
from public.contract_deliverables d join public.projects p on p.id=d.project_id left join public.portfolios po on po.id=p.portfolio_id
where exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active);
create view public.ppm_portfolio_milestones with (security_invoker=true) as
select m.id,m.project_id,p.project_code,p.name project_name,p.portfolio_id,po.name portfolio_name,m.milestone_code,m.name,m.status,m.baseline_due_date,m.approved_revised_due_date,m.forecast_due_date,m.actual_due_date,m.progress_percent,m.is_critical,m.updated_at
from public.project_milestones m join public.projects p on p.id=m.project_id left join public.portfolios po on po.id=p.portfolio_id
where exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active);
revoke all on public.ppm_portfolio_comparison,public.ppm_portfolio_change_requests,public.ppm_portfolio_deliverables,public.ppm_portfolio_milestones from public,anon,authenticated;
grant select on public.ppm_portfolio_comparison,public.ppm_portfolio_change_requests,public.ppm_portfolio_deliverables,public.ppm_portfolio_milestones to authenticated;
