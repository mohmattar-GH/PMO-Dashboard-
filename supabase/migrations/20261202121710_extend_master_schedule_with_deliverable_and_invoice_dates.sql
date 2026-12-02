-- Reuse source records; do not duplicate operational dates.
create or replace view public.project_master_schedule_timeline with (security_invoker=true) as
SELECT project_master_schedule_timeline_core.event_id,
    project_master_schedule_timeline_core.project_id,
    project_master_schedule_timeline_core.source_entity_type,
    project_master_schedule_timeline_core.source_record_id,
    project_master_schedule_timeline_core.event_category,
    project_master_schedule_timeline_core.event_name,
    project_master_schedule_timeline_core.event_start_date,
    project_master_schedule_timeline_core.event_end_date,
    project_master_schedule_timeline_core.date_basis,
    project_master_schedule_timeline_core.record_status,
    project_master_schedule_timeline_core.severity,
    project_master_schedule_timeline_core.amount,
    project_master_schedule_timeline_core.currency_code,
    project_master_schedule_timeline_core.owner_user_id,
    project_master_schedule_timeline_core.source_reference,
    project_master_schedule_timeline_core.metadata
   FROM project_master_schedule_timeline_core
UNION ALL
 SELECT ('custom_event:'::text || e.id::text) || ':current'::text AS event_id,
    e.project_id,
    'custom_timeline_event'::text AS source_entity_type,
    e.id AS source_record_id,
    'custom_event'::text AS event_category,
    e.event_name,
    e.start_date AS event_start_date,
    e.end_date AS event_end_date,
    e.date_basis,
    e.status AS record_status,
    e.severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    e.owner_user_id,
    e.event_code AS source_reference,
    jsonb_build_object('event_subtype', e.event_subtype, 'event_description', e.event_description, 'version_no', e.version_no) AS metadata
   FROM project_custom_timeline_events e
  WHERE e.is_active
union all
select 'deliverable:'||d.id::text||':'||x.event_type||':'||x.date_basis,
 d.project_id,'deliverable',d.id,'deliverable',d.name,x.event_date,x.event_date,x.date_basis,
 d.status,null::text,null::numeric,null::character(3),d.owner_user_id,d.deliverable_code,
 jsonb_build_object('deliverable_event',x.event_type,'acceptance_status',d.acceptance_status)
from public.contract_deliverables d
cross join lateral (values
 ('submission','baseline',d.baseline_submission_date),
 ('submission','approved_revised',d.approved_revised_submission_date),
 ('submission','forecast',d.forecast_submission_date),
 ('submission','actual',d.actual_submission_date),
 ('acceptance','baseline',d.baseline_acceptance_date),
 ('acceptance','approved_revised',d.approved_revised_acceptance_date),
 ('acceptance','forecast',d.forecast_acceptance_date),
 ('acceptance','actual',d.accepted_at::date)
) x(event_type,date_basis,event_date)
where x.event_date is not null
union all
select 'invoice:'||i.id::text||':due',i.project_id,'invoice',i.id,'payment',i.invoice_reference,
 i.due_date,i.due_date,'contractual',i.status,null::text,i.total_amount,i.currency_code,null::uuid,i.invoice_reference,
 jsonb_build_object('invoice_event','due','invoice_type',i.invoice_type)
from public.project_invoices i where i.due_date is not null;
