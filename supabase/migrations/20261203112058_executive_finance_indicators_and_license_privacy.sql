-- Live financial ledger indicators. No conversion or cross-currency total.
create view public.project_executive_financial_indicators with (security_invoker=true) as
with eligible_invoices as (
 select i.id,i.project_id,i.currency_code,i.invoice_type,i.total_amount,i.due_date,i.status,
 (i.status='approved' and i.approved_by is not null and i.approved_at is not null) as approved
 from public.project_invoices i
), applied as (
 select a.invoice_id, sum(a.allocated_amount) as amount,
 sum(a.allocated_amount) filter(where c.transaction_type='payment') as payment_amount,
 sum(a.allocated_amount) filter(where c.transaction_type='credit_note') as credit_amount
 from public.invoice_payment_allocations a join public.project_cash_transactions c on c.id=a.cash_transaction_id and c.project_id=a.project_id
 where a.status='active' and c.status='confirmed' group by a.invoice_id
), inv as (
 select i.project_id,i.currency_code,
 count(*) filter(where i.approved and i.invoice_type='standard') as approved_invoice_count,
 count(*) filter(where i.status='draft') as draft_invoice_count,
 count(*) filter(where not i.approved and i.status<>'draft') as other_invoice_count,
 sum(i.total_amount) filter(where i.approved and i.invoice_type='standard') as invoiced_amount,
 sum(i.total_amount) filter(where i.approved and i.invoice_type='credit_note') as approved_credit_notes,
 sum(coalesce(a.payment_amount,0)) filter(where i.approved and i.invoice_type='standard') as applied_payments,
 sum(coalesce(a.credit_amount,0)) filter(where i.approved and i.invoice_type='standard') as applied_credits,
 sum(greatest(i.total_amount-coalesce(a.amount,0),0)) filter(where i.approved and i.invoice_type='standard') as outstanding_amount,
 sum(greatest(i.total_amount-coalesce(a.amount,0),0)) filter(where i.approved and i.invoice_type='standard' and i.due_date<(now() at time zone 'UTC')::date) as overdue_amount,
 count(*) filter(where i.approved and i.invoice_type='standard' and i.due_date is null and i.total_amount>coalesce(a.amount,0)) as outstanding_missing_due_count
 from eligible_invoices i left join applied a on a.invoice_id=i.id group by i.project_id,i.currency_code
), cash as (
 select c.project_id,c.currency_code,
 sum(c.amount) filter(where c.status='confirmed' and c.confirmed_by is not null and c.confirmed_at is not null and c.transaction_type='payment') as collected_payments,
 sum(c.amount) filter(where c.status='confirmed' and c.confirmed_by is not null and c.confirmed_at is not null and c.transaction_type='refund') as confirmed_refunds,
 sum(c.amount) filter(where c.status='confirmed' and c.confirmed_by is not null and c.confirmed_at is not null and c.transaction_type='adjustment') as confirmed_adjustments,
 count(*) filter(where c.status='pending') as pending_cash_count,
 count(*) filter(where c.status='confirmed' and (c.confirmed_by is null or c.confirmed_at is null)) as unverified_cash_count
 from public.project_cash_transactions c group by c.project_id,c.currency_code
), keys as (
 select project_id,currency_code from public.project_financial_terms union select project_id,currency_code from inv union select project_id,currency_code from cash
)
select k.project_id,k.currency_code,t.original_contract_value,t.approved_variations,t.revised_contract_value,
 coalesce(i.approved_invoice_count,0) approved_invoice_count,coalesce(i.draft_invoice_count,0) draft_invoice_count,coalesce(i.other_invoice_count,0) other_invoice_count,
 coalesce(i.invoiced_amount,0) invoiced_amount,coalesce(i.approved_credit_notes,0) approved_credit_notes,
 coalesce(c.collected_payments,0) collected_payments,coalesce(c.confirmed_refunds,0) confirmed_refunds,coalesce(c.confirmed_adjustments,0) confirmed_adjustments,
 coalesce(i.applied_payments,0) applied_payments,coalesce(i.applied_credits,0) applied_credits,
 coalesce(i.outstanding_amount,0) outstanding_amount,coalesce(i.overdue_amount,0) overdue_amount,coalesce(i.outstanding_missing_due_count,0) outstanding_missing_due_count,
 coalesce(c.pending_cash_count,0) pending_cash_count,coalesce(c.unverified_cash_count,0) unverified_cash_count,
 (t.id is not null) as terms_reported
from keys k left join public.project_financial_terms t using(project_id,currency_code)
left join inv i using(project_id,currency_code) left join cash c using(project_id,currency_code)
where exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active);
revoke all on public.project_executive_financial_indicators from public,anon;
grant select on public.project_executive_financial_indicators to authenticated;
create view public.portfolio_executive_financial_indicators with (security_invoker=true) as
select currency_code,count(*) project_count,count(*) filter(where terms_reported) terms_reported_count,
 sum(original_contract_value) original_contract_value,sum(approved_variations) approved_variations,sum(revised_contract_value) revised_contract_value,
 sum(approved_invoice_count) approved_invoice_count,sum(draft_invoice_count) draft_invoice_count,sum(other_invoice_count) other_invoice_count,
 sum(invoiced_amount) invoiced_amount,sum(approved_credit_notes) approved_credit_notes,sum(collected_payments) collected_payments,sum(confirmed_refunds) confirmed_refunds,sum(confirmed_adjustments) confirmed_adjustments,
 sum(applied_payments) applied_payments,sum(applied_credits) applied_credits,sum(outstanding_amount) outstanding_amount,sum(overdue_amount) overdue_amount,
 sum(outstanding_missing_due_count) outstanding_missing_due_count,sum(pending_cash_count) pending_cash_count,sum(unverified_cash_count) unverified_cash_count
from public.project_executive_financial_indicators group by currency_code;
revoke all on public.portfolio_executive_financial_indicators from public,anon;
grant select on public.portfolio_executive_financial_indicators to authenticated;

-- Do not expose license financial columns via the general license register or schedule.
create or replace view public.project_master_schedule_timeline_core with (security_invoker=true) as SELECT ('activity:'::text || a.id::text) || ':baseline'::text AS event_id,
    a.project_id,
    'activity'::text AS source_entity_type,
    a.id AS source_record_id,
    'activity'::text AS event_category,
    a.name AS event_name,
    a.baseline_start_date AS event_start_date,
    a.baseline_due_date AS event_end_date,
    'baseline'::text AS date_basis,
    a.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    a.assigned_to_user_id AS owner_user_id,
    a.activity_code AS source_reference,
    jsonb_build_object('milestone_id', a.milestone_id, 'workstream', a.workstream, 'progress_percent', a.progress_percent, 'verification_status', a.verification_status) AS metadata
   FROM project_activities a
  WHERE a.baseline_start_date IS NOT NULL OR a.baseline_due_date IS NOT NULL
UNION ALL
 SELECT ('activity:'::text || a.id::text) || ':approved_revised'::text AS event_id,
    a.project_id,
    'activity'::text AS source_entity_type,
    a.id AS source_record_id,
    'activity'::text AS event_category,
    a.name AS event_name,
    a.approved_revised_start_date AS event_start_date,
    a.approved_revised_due_date AS event_end_date,
    'approved_revised'::text AS date_basis,
    a.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    a.assigned_to_user_id AS owner_user_id,
    a.activity_code AS source_reference,
    jsonb_build_object('milestone_id', a.milestone_id, 'workstream', a.workstream, 'progress_percent', a.progress_percent, 'verification_status', a.verification_status) AS metadata
   FROM project_activities a
  WHERE a.approved_revised_start_date IS NOT NULL OR a.approved_revised_due_date IS NOT NULL
UNION ALL
 SELECT ('activity:'::text || a.id::text) || ':forecast'::text AS event_id,
    a.project_id,
    'activity'::text AS source_entity_type,
    a.id AS source_record_id,
    'activity'::text AS event_category,
    a.name AS event_name,
    a.forecast_start_date AS event_start_date,
    a.forecast_due_date AS event_end_date,
    'forecast'::text AS date_basis,
    a.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    a.assigned_to_user_id AS owner_user_id,
    a.activity_code AS source_reference,
    jsonb_build_object('milestone_id', a.milestone_id, 'workstream', a.workstream, 'progress_percent', a.progress_percent, 'verification_status', a.verification_status) AS metadata
   FROM project_activities a
  WHERE a.forecast_start_date IS NOT NULL OR a.forecast_due_date IS NOT NULL
UNION ALL
 SELECT ('activity:'::text || a.id::text) || ':actual'::text AS event_id,
    a.project_id,
    'activity'::text AS source_entity_type,
    a.id AS source_record_id,
    'activity'::text AS event_category,
    a.name AS event_name,
    a.actual_start_date AS event_start_date,
    a.actual_due_date AS event_end_date,
    'actual'::text AS date_basis,
    a.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    a.assigned_to_user_id AS owner_user_id,
    a.activity_code AS source_reference,
    jsonb_build_object('milestone_id', a.milestone_id, 'workstream', a.workstream, 'progress_percent', a.progress_percent, 'verification_status', a.verification_status) AS metadata
   FROM project_activities a
  WHERE a.actual_start_date IS NOT NULL OR a.actual_due_date IS NOT NULL
UNION ALL
 SELECT ('milestone:'::text || m.id::text) || ':baseline'::text AS event_id,
    m.project_id,
    'milestone'::text AS source_entity_type,
    m.id AS source_record_id,
    'milestone'::text AS event_category,
    m.name AS event_name,
    m.baseline_start_date AS event_start_date,
    m.baseline_due_date AS event_end_date,
    'baseline'::text AS date_basis,
    m.status AS record_status,
        CASE
            WHEN m.is_critical THEN 'critical'::text
            ELSE NULL::text
        END AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    m.owner_user_id,
    m.milestone_code AS source_reference,
    jsonb_build_object('milestone_type', m.milestone_type, 'is_critical', m.is_critical, 'progress_percent', m.progress_percent) AS metadata
   FROM project_milestones m
  WHERE m.baseline_start_date IS NOT NULL OR m.baseline_due_date IS NOT NULL
UNION ALL
 SELECT ('milestone:'::text || m.id::text) || ':approved_revised'::text AS event_id,
    m.project_id,
    'milestone'::text AS source_entity_type,
    m.id AS source_record_id,
    'milestone'::text AS event_category,
    m.name AS event_name,
    m.approved_revised_start_date AS event_start_date,
    m.approved_revised_due_date AS event_end_date,
    'approved_revised'::text AS date_basis,
    m.status AS record_status,
        CASE
            WHEN m.is_critical THEN 'critical'::text
            ELSE NULL::text
        END AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    m.owner_user_id,
    m.milestone_code AS source_reference,
    jsonb_build_object('milestone_type', m.milestone_type, 'is_critical', m.is_critical, 'progress_percent', m.progress_percent) AS metadata
   FROM project_milestones m
  WHERE m.approved_revised_start_date IS NOT NULL OR m.approved_revised_due_date IS NOT NULL
UNION ALL
 SELECT ('milestone:'::text || m.id::text) || ':forecast'::text AS event_id,
    m.project_id,
    'milestone'::text AS source_entity_type,
    m.id AS source_record_id,
    'milestone'::text AS event_category,
    m.name AS event_name,
    m.forecast_start_date AS event_start_date,
    m.forecast_due_date AS event_end_date,
    'forecast'::text AS date_basis,
    m.status AS record_status,
        CASE
            WHEN m.is_critical THEN 'critical'::text
            ELSE NULL::text
        END AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    m.owner_user_id,
    m.milestone_code AS source_reference,
    jsonb_build_object('milestone_type', m.milestone_type, 'is_critical', m.is_critical, 'progress_percent', m.progress_percent) AS metadata
   FROM project_milestones m
  WHERE m.forecast_start_date IS NOT NULL OR m.forecast_due_date IS NOT NULL
UNION ALL
 SELECT ('milestone:'::text || m.id::text) || ':actual'::text AS event_id,
    m.project_id,
    'milestone'::text AS source_entity_type,
    m.id AS source_record_id,
    'milestone'::text AS event_category,
    m.name AS event_name,
    m.actual_start_date AS event_start_date,
    m.actual_due_date AS event_end_date,
    'actual'::text AS date_basis,
    m.status AS record_status,
        CASE
            WHEN m.is_critical THEN 'critical'::text
            ELSE NULL::text
        END AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    m.owner_user_id,
    m.milestone_code AS source_reference,
    jsonb_build_object('milestone_type', m.milestone_type, 'is_critical', m.is_critical, 'progress_percent', m.progress_percent) AS metadata
   FROM project_milestones m
  WHERE m.actual_start_date IS NOT NULL OR m.actual_due_date IS NOT NULL
UNION ALL
 SELECT ('contract:'::text || c.id::text) || ':commencement'::text AS event_id,
    c.project_id,
    'contract'::text AS source_entity_type,
    c.id AS source_record_id,
    'contract'::text AS event_category,
    c.contract_title AS event_name,
    c.commencement_date AS event_start_date,
    c.commencement_date AS event_end_date,
    'contractual'::text AS date_basis,
    c.status AS record_status,
    NULL::text AS severity,
    c.original_contract_value AS amount,
    c.currency_code,
    NULL::uuid AS owner_user_id,
    c.contract_reference AS source_reference,
    jsonb_build_object('contract_event', 'commencement') AS metadata
   FROM project_contracts c
  WHERE c.commencement_date IS NOT NULL
UNION ALL
 SELECT ('contract:'::text || c.id::text) || ':end'::text AS event_id,
    c.project_id,
    'contract'::text AS source_entity_type,
    c.id AS source_record_id,
    'contract'::text AS event_category,
    c.contract_title AS event_name,
    c.contractual_end_date AS event_start_date,
    c.contractual_end_date AS event_end_date,
    'contractual'::text AS date_basis,
    c.status AS record_status,
    NULL::text AS severity,
    c.original_contract_value AS amount,
    c.currency_code,
    NULL::uuid AS owner_user_id,
    c.contract_reference AS source_reference,
    jsonb_build_object('contract_event', 'contractual_end') AS metadata
   FROM project_contracts c
  WHERE c.contractual_end_date IS NOT NULL
UNION ALL
 SELECT ('license:'::text || l.id::text) || ':expiry'::text AS event_id,
    l.project_id,
    'license'::text AS source_entity_type,
    l.id AS source_record_id,
    'license'::text AS event_category,
    l.license_name AS event_name,
    l.expiry_date AS event_start_date,
    l.expiry_date AS event_end_date,
    'contractual'::text AS date_basis,
    l.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    l.owner_user_id,
    l.license_reference AS source_reference,
    jsonb_build_object('license_type', l.license_type, 'provider', l.provider, 'license_event', 'expiry') AS metadata
   FROM project_licenses l
  WHERE l.expiry_date IS NOT NULL
UNION ALL
 SELECT ('license:'::text || l.id::text) || ':renewal'::text AS event_id,
    l.project_id,
    'license'::text AS source_entity_type,
    l.id AS source_record_id,
    'license'::text AS event_category,
    l.license_name AS event_name,
    l.renewal_notice_date AS event_start_date,
    l.renewal_notice_date AS event_end_date,
    'contractual'::text AS date_basis,
    l.status AS record_status,
    NULL::text AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    l.owner_user_id,
    l.license_reference AS source_reference,
    jsonb_build_object('license_type', l.license_type, 'provider', l.provider, 'license_event', 'renewal_notice') AS metadata
   FROM project_licenses l
  WHERE l.renewal_notice_date IS NOT NULL
UNION ALL
 SELECT ('decision:'::text || d.id::text) || ':required_by'::text AS event_id,
    d.project_id,
    'management_decision'::text AS source_entity_type,
    d.id AS source_record_id,
    'management_decision'::text AS event_category,
    d.title AS event_name,
    d.required_by_date AS event_start_date,
    d.required_by_date AS event_end_date,
    'forecast'::text AS date_basis,
    d.status AS record_status,
    d.priority AS severity,
    NULL::numeric AS amount,
    NULL::character(3) AS currency_code,
    d.owner_user_id,
    d.decision_reference AS source_reference,
    jsonb_build_object('decision_type', d.decision_type, 'requested_date', d.requested_date) AS metadata
   FROM project_management_decisions d
  WHERE d.required_by_date IS NOT NULL;
revoke select on public.project_licenses from authenticated;
grant select(id,project_id,license_reference,license_name,license_type,provider,quantity,unit_of_measure,start_date,expiry_date,renewal_notice_date,owner_user_id,status,notes,created_by,created_at,updated_at) on public.project_licenses to authenticated;
revoke select(renewal_cost,currency_code) on public.project_licenses from authenticated,anon,public;

-- Extend existing admin-only, versioned layout while preserving current visibility.
CREATE OR REPLACE FUNCTION private.guard_ppm_dashboard_layout()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_allowed text[] := array[
    'portfolio_summary',
    'project_health',
    'project_phase',
    'project_register',
    'data_quality', 'financial_performance'
  ];
  v_visible text[];
  v_order text[];
begin
  if jsonb_typeof(new.layout_config->'visible_widgets') <> 'array'
     or jsonb_typeof(new.layout_config->'widget_order') <> 'array' then
    raise exception 'Dashboard layout requires visible_widgets and widget_order arrays';
  end if;

  v_visible := array(select jsonb_array_elements_text(new.layout_config->'visible_widgets'));
  v_order := array(select jsonb_array_elements_text(new.layout_config->'widget_order'));

  if cardinality(v_visible) < 1
     or cardinality(v_visible) <> (select count(distinct x) from unnest(v_visible) as x)
     or cardinality(v_order) <> cardinality(v_allowed)
     or cardinality(v_order) <> (select count(distinct x) from unnest(v_order) as x)
     or not (v_visible <@ v_allowed)
     or not (v_order @> v_allowed and v_allowed @> v_order)
     or not (v_visible <@ v_order) then
    raise exception 'Dashboard layout contains invalid, duplicate or missing widget identifiers';
  end if;

  if tg_op = 'INSERT' then
    if new.version_no <> 1 then
      raise exception 'New dashboard layouts must start at version 1';
    end if;
    new.created_by := coalesce(new.created_by, auth.uid());
    new.updated_by := coalesce(new.updated_by, auth.uid());
    new.updated_at := now();
  else
    if new.id is distinct from old.id
       or new.layout_code is distinct from old.layout_code
       or new.created_by is distinct from old.created_by
       or new.created_at is distinct from old.created_at then
      raise exception 'Dashboard layout identity and creator are immutable';
    end if;
    if new.layout_config is distinct from old.layout_config
       or new.layout_name is distinct from old.layout_name then
      new.version_no := old.version_no + 1;
    else
      new.version_no := old.version_no;
    end if;
    new.updated_by := auth.uid();
    new.updated_at := now();
  end if;
  return new;
end;
$function$;
CREATE OR REPLACE FUNCTION private.guard_dashboard_widget_widths()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.layout_config ? 'widget_widths' then
    if jsonb_typeof(new.layout_config->'widget_widths') is distinct from 'object' then raise exception 'Widget widths must be an object'; end if;
    if exists(select 1 from jsonb_each_text(new.layout_config->'widget_widths') w where w.key not in ('portfolio_summary','project_health','project_phase','project_register','data_quality','financial_performance') or w.value is null or w.value not in ('full','half')) then raise exception 'Unsupported dashboard widget width'; end if;
  end if;
  return new;
end; $function$;
update public.ppm_dashboard_layouts set layout_config=jsonb_set(layout_config,'{widget_order}',(layout_config->'widget_order')||'["financial_performance"]'::jsonb) where layout_code='executive_overview' and not ((layout_config->'widget_order') ? 'financial_performance');
