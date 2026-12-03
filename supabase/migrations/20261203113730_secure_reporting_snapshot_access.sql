-- Until individual snapshot metrics are classified, retain the existing read scope
-- but restrict metric values/lineage to active platform admins or finance-authorized project members.
alter policy snapshot_metric_values_read_authorized on public.snapshot_metric_values using (
 exists(select 1 from public.user_profiles u where u.user_id=auth.uid() and u.is_active)
 and (exists(select 1 from public.user_global_role_assignments r where r.user_id=auth.uid() and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now()))
 or exists(select 1 from public.project_snapshots ps join public.project_memberships m on m.project_id=ps.project_id where ps.id=snapshot_metric_values.project_snapshot_id and m.user_id=auth.uid() and m.project_role in ('project_manager','finance') and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())))
);
CREATE OR REPLACE FUNCTION public.build_weekly_portfolio_snapshot(p_reporting_cycle_id uuid, p_actor_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_cycle public.reporting_cycles%rowtype;
  v_snapshot_id uuid;
  v_global_count integer;
  v_project_count integer;
  v_post_cutoff_count integer;
  v_watermark timestamptz;
begin
  if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','') <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_actor_user_id is not null and not exists(select 1 from public.user_profiles u where u.user_id=p_actor_user_id and u.is_active) then raise exception 'Forbidden: active application profile required';end if;
  if p_actor_user_id is not null and not exists (
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=p_actor_user_id and ura.role_code='platform_admin'
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) then raise exception 'Forbidden: platform administrator permission required'; end if;

  select * into v_cycle from public.reporting_cycles where id=p_reporting_cycle_id for update;
  if not found then raise exception 'Reporting cycle not found'; end if;
  if v_cycle.status<>'closed' then raise exception 'Only closed reporting cycles can be snapshotted'; end if;
  if v_cycle.closed_at is null or v_cycle.closure_snapshot is null then
    raise exception 'Reporting cycle has no captured transaction-visibility boundary; close it again through the guarded workflow';
  end if;
  if v_cycle.cutoff_at>v_cycle.closed_at then raise exception 'Scheduled reporting cutoff is later than the actual closure boundary'; end if;
  v_watermark:=v_cycle.closed_at;
  if exists(select 1 from public.portfolio_snapshots where reporting_cycle_id=v_cycle.id) then
    raise exception 'A snapshot already exists for this reporting cycle';
  end if;

  select count(*) into v_global_count
  from (
    select distinct on (s.id) v.id
    from public.reporting_configuration_sets s
    join public.reporting_configuration_versions v on v.configuration_set_id=s.id
    where s.scope_type='global' and v.status='published' and v.published_transaction_id is not null and pg_visible_in_snapshot(v.published_transaction_id,v_cycle.closure_snapshot::pg_snapshot)
      and v.created_at<=v_cycle.closed_at
      and v.published_at<=v_cycle.closed_at
      and v.effective_from<=v_cycle.closed_at
      and (v.effective_to is null or v.effective_to>v_cycle.closed_at)
    order by s.id,v.effective_from desc,v.version_number desc
  ) effective_global;
  if v_global_count=0 then
    raise exception 'No published global reporting configuration is effective at the reporting cutoff; snapshot was not created';
  end if;

  insert into public.portfolio_snapshots(reporting_cycle_id,generated_by,snapshot_status,source_watermark,portfolio_summary)
  values(v_cycle.id,p_actor_user_id,'building',v_watermark,
    jsonb_build_object('reporting_cycle_code',v_cycle.cycle_code,'as_of_date',v_cycle.as_of_date,
      'period_start',v_cycle.period_start,'period_end',v_cycle.period_end,'timezone',v_cycle.timezone,
      'scheduled_cutoff_at',v_cycle.cutoff_at,
      'actual_closed_at',v_cycle.closed_at,
      'visibility_boundary_type','transaction_snapshot_at_closure',
      'kpi_calculation_status','pending_calculation','portfolio_health_status','not_reported',
      'data_completeness_status','operational_modules_pending'))
  returning id into v_snapshot_id;

  insert into public.snapshot_config_links(portfolio_snapshot_id,configuration_version_id,scope_type,scope_entity_id)
  select v_snapshot_id,effective_global.id,'global',null
  from (
    select distinct on (s.id) v.id
    from public.reporting_configuration_sets s
    join public.reporting_configuration_versions v on v.configuration_set_id=s.id
    where s.scope_type='global' and v.status='published' and v.published_transaction_id is not null and pg_visible_in_snapshot(v.published_transaction_id,v_cycle.closure_snapshot::pg_snapshot)
      and v.created_at<=v_cycle.closed_at
      and v.published_at<=v_cycle.closed_at
      and v.effective_from<=v_cycle.closed_at
      and (v.effective_to is null or v.effective_to>v_cycle.closed_at)
    order by s.id,v.effective_from desc,v.version_number desc
  ) effective_global;

  insert into public.snapshot_config_links(portfolio_snapshot_id,configuration_version_id,scope_type,scope_entity_id)
  select v_snapshot_id,effective_project.id,'project',effective_project.project_id
  from (
    select distinct on (s.id) s.project_id,v.id
    from public.reporting_configuration_sets s
    join public.reporting_configuration_versions v on v.configuration_set_id=s.id
    where s.scope_type='project' and v.status='published' and v.published_transaction_id is not null and pg_visible_in_snapshot(v.published_transaction_id,v_cycle.closure_snapshot::pg_snapshot)
      and v.created_at<=v_cycle.closed_at
      and v.published_at<=v_cycle.closed_at
      and v.effective_from<=v_cycle.closed_at
      and (v.effective_to is null or v.effective_to>v_cycle.closed_at)
      and exists(select 1 from (select distinct on (h.record_id) h.record_id,h.operation from private.operational_record_history h where h.source_table='projects' and pg_visible_in_snapshot(h.transaction_id::xid8,v_cycle.closure_snapshot::pg_snapshot) order by h.record_id,h.recorded_at desc,h.history_id desc) historical_project where historical_project.record_id=s.project_id and historical_project.operation<>'delete' )
    order by s.id,v.effective_from desc,v.version_number desc
  ) effective_project;

  insert into public.project_snapshots(portfolio_snapshot_id,project_id,source_updated_at,calculated_health,reported_health,snapshot_payload)
  select v_snapshot_id,p.id,(ph.row_data->>'updated_at')::timestamptz,null,null,
    jsonb_build_object(
      'project_record',ph.row_data,
      'reporting_configuration_version_ids',
        coalesce((
          select jsonb_agg(distinct scl.configuration_version_id order by scl.configuration_version_id)
          from public.snapshot_config_links scl
          where scl.portfolio_snapshot_id=v_snapshot_id
            and (scl.scope_type='global' or (scl.scope_type='project' and scl.scope_entity_id=p.id))
        ),'[]'::jsonb),
      'kpi_calculation_status','pending_calculation',
      'data_completeness_status','operational_modules_pending',
      'health_status','not_reported',
      'source_state_as_of_cutoff',(v_cycle.closed_at=v_cycle.cutoff_at),
      'source_state_as_of_closure',true,
      'source_state_captured_at',v_watermark
    )
  from (
    select distinct on (h.record_id) h.record_id,h.operation,h.row_data
    from private.operational_record_history h
    where h.source_table='projects'
      and pg_visible_in_snapshot(h.transaction_id::xid8,v_cycle.closure_snapshot::pg_snapshot)
    order by h.record_id,h.recorded_at desc,h.history_id desc
  ) ph
  join public.projects p on p.id=ph.record_id
  where ph.operation<>'delete';

  get diagnostics v_project_count = row_count;
  select count(*) into v_post_cutoff_count from (
    select distinct on (h.record_id) h.record_id,h.operation,h.row_data
    from private.operational_record_history h
    where h.source_table='projects'
      and pg_visible_in_snapshot(h.transaction_id::xid8,v_cycle.closure_snapshot::pg_snapshot)
    order by h.record_id,h.recorded_at desc,h.history_id desc
  ) historical_projects
  where operation<>'delete' and (row_data->>'updated_at')::timestamptz>v_cycle.cutoff_at;

  update public.portfolio_snapshots
  set portfolio_summary=portfolio_summary||jsonb_build_object(
    'project_count',v_project_count,
    'projects_changed_after_scheduled_cutoff',v_post_cutoff_count,
    'source_consistency_status','as_of_closure_visibility',
    'global_configuration_version_count',v_global_count,
    'project_configuration_link_count',(select count(*) from public.snapshot_config_links where portfolio_snapshot_id=v_snapshot_id and scope_type='project'),
    'snapshot_generated_at',v_watermark,
    'kpi_calculation_status',case when v_project_count=0 then 'not_reported'
      else coalesce(portfolio_summary->>'kpi_calculation_status','not_reported') end
  )
  where id=v_snapshot_id;

  perform private.refresh_portfolio_health_rollup_v1(v_snapshot_id);

  insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data)
  values(p_actor_user_id,'portfolio_snapshot_built','public','portfolio_snapshots',v_snapshot_id,
    'System-generated weekly reporting snapshot',
    jsonb_build_object('reporting_cycle_id',v_cycle.id,'project_count',v_project_count,'projects_changed_after_scheduled_cutoff',v_post_cutoff_count,'global_configuration_version_count',v_global_count));

  return jsonb_build_object('portfolio_snapshot_id',v_snapshot_id,'reporting_cycle_id',v_cycle.id,
    'snapshot_status','building','project_count',v_project_count,'global_configuration_version_count',v_global_count,
    'kpi_calculation_status',coalesce((select ps.portfolio_summary->>'kpi_calculation_status' from public.portfolio_snapshots ps where ps.id=v_snapshot_id),'not_reported'));
end;
$function$;

CREATE OR REPLACE FUNCTION public.close_reporting_cycle(p_actor_user_id uuid, p_reporting_cycle_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_cycle public.reporting_cycles%rowtype;
begin
  if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','') <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_actor_user_id is not null and not exists(select 1 from public.user_profiles u where u.user_id=p_actor_user_id and u.is_active) then raise exception 'Forbidden: active application profile required';end if;
  if p_actor_user_id is null then raise exception 'Actor is required'; end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'A reason of 8–1000 characters is required'; end if;
  if not exists (
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=p_actor_user_id and ura.role_code='platform_admin'
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) then raise exception 'Forbidden: platform administrator permission required'; end if;

  select * into v_cycle from public.reporting_cycles where id=p_reporting_cycle_id for update;
  if not found then raise exception 'Reporting cycle not found'; end if;
  if v_cycle.status<>'open' then raise exception 'Only open reporting cycles can be closed'; end if;
  if v_cycle.cutoff_at>now() then raise exception 'Reporting cutoff has not been reached'; end if;

  update public.reporting_cycles set status='closed' where id=v_cycle.id;
  insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,before_data,after_data)
  values(p_actor_user_id,'reporting_cycle_closed','public','reporting_cycles',v_cycle.id,btrim(p_reason),
    jsonb_build_object('status','open'),jsonb_build_object('status','closed','cutoff_at',v_cycle.cutoff_at));
  return jsonb_build_object('reporting_cycle_id',v_cycle.id,'status','closed');
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_reporting_cycle(p_actor_user_id uuid, p_cycle_code text, p_period_start date, p_period_end date, p_cutoff_at timestamp with time zone, p_as_of_date date, p_timezone text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_cycle public.reporting_cycles%rowtype;
begin
  if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','') <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_actor_user_id is not null and not exists(select 1 from public.user_profiles u where u.user_id=p_actor_user_id and u.is_active) then raise exception 'Forbidden: active application profile required';end if;
  if p_actor_user_id is null then raise exception 'Actor is required'; end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'A reason of 8–1000 characters is required'; end if;
  if not exists (
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=p_actor_user_id and ura.role_code='platform_admin'
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) then raise exception 'Forbidden: platform administrator permission required'; end if;
  if p_period_start is null or p_period_end is null or p_period_end<p_period_start then
    raise exception 'A valid reporting period is required';
  end if;
  if p_as_of_date is null or p_as_of_date not between p_period_start and p_period_end then
    raise exception 'as_of_date must fall within the reporting period';
  end if;
  if p_cutoff_at is null then raise exception 'cutoff_at is required'; end if;
  if nullif(btrim(p_cycle_code),'') is null then raise exception 'cycle_code is required'; end if;
  if not exists(select 1 from pg_catalog.pg_timezone_names where name=p_timezone) then
    raise exception 'A valid IANA timezone is required';
  end if;

  insert into public.reporting_cycles(cycle_code,period_start,period_end,cutoff_at,as_of_date,timezone,status,created_by)
  values(btrim(p_cycle_code),p_period_start,p_period_end,p_cutoff_at,p_as_of_date,p_timezone,'open',p_actor_user_id)
  returning * into v_cycle;

  insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data)
  values(p_actor_user_id,'reporting_cycle_created','public','reporting_cycles',v_cycle.id,btrim(p_reason),
    jsonb_build_object('cycle_code',v_cycle.cycle_code,'period_start',v_cycle.period_start,'period_end',v_cycle.period_end,
      'cutoff_at',v_cycle.cutoff_at,'as_of_date',v_cycle.as_of_date,'timezone',v_cycle.timezone,'status',v_cycle.status));

  return jsonb_build_object('reporting_cycle_id',v_cycle.id,'cycle_code',v_cycle.cycle_code,'status',v_cycle.status);
end;
$function$;

CREATE OR REPLACE FUNCTION public.finalize_weekly_portfolio_snapshot(p_portfolio_snapshot_id uuid, p_actor_user_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_snapshot public.portfolio_snapshots%rowtype;
  v_cycle public.reporting_cycles%rowtype;
  v_expected_projects integer;
  v_actual_projects integer;
begin
  if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','') <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_actor_user_id is not null and not exists(select 1 from public.user_profiles u where u.user_id=p_actor_user_id and u.is_active) then raise exception 'Forbidden: active application profile required';end if;
  if p_actor_user_id is not null and not exists (
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=p_actor_user_id and ura.role_code='platform_admin'
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) then raise exception 'Forbidden: platform administrator permission required'; end if;

  select * into v_snapshot from public.portfolio_snapshots where id=p_portfolio_snapshot_id for update;
  if not found then raise exception 'Portfolio snapshot not found'; end if;
  if v_snapshot.snapshot_status<>'building' then raise exception 'Only building snapshots can be finalized'; end if;
  select * into v_cycle from public.reporting_cycles where id=v_snapshot.reporting_cycle_id for update;
  if not found or v_cycle.status<>'closed' then raise exception 'Reporting cycle must remain closed during snapshot finalization'; end if;
  if v_cycle.closed_at is null or v_cycle.closure_snapshot is null then raise exception 'Reporting cycle closure boundary is missing'; end if;

  if not exists(select 1 from public.snapshot_config_links where portfolio_snapshot_id=v_snapshot.id and scope_type='global') then
    raise exception 'Snapshot is missing its global configuration version link';
  end if;
  select count(*) into v_expected_projects from (
    select distinct on (h.record_id) h.record_id,h.operation
    from private.operational_record_history h
    where h.source_table='projects'
      and pg_visible_in_snapshot(h.transaction_id::xid8,v_cycle.closure_snapshot::pg_snapshot)
    order by h.record_id,h.recorded_at desc,h.history_id desc
  ) historical_projects where operation<>'delete';
  select count(*) into v_actual_projects from public.project_snapshots where portfolio_snapshot_id=v_snapshot.id;
  if v_expected_projects<>v_actual_projects then
    raise exception 'Snapshot project count mismatch: expected %, captured %',v_expected_projects,v_actual_projects;
  end if;

  if not (v_snapshot.portfolio_summary ? 'portfolio_health_status')
     or not (v_snapshot.portfolio_summary ? 'calculated_health_status_counts')
     or not (v_snapshot.portfolio_summary ? 'projects_with_calculated_health')
     or not (v_snapshot.portfolio_summary ? 'projects_with_reported_health') then
    raise exception 'Portfolio health rollup is incomplete; snapshot cannot be finalized';
  end if;

  if exists (select 1 from public.project_snapshots p
    where p.portfolio_snapshot_id=v_snapshot.id
      and (p.calculated_health is null
        or not (p.snapshot_payload ? 'kpi_calculation_status')
        or not (p.snapshot_payload ? 'calculated_health_status'))) then
    raise exception 'One or more project snapshots have incomplete KPI/health calculations';
  end if;

  update public.portfolio_snapshots set snapshot_status='finalized' where id=v_snapshot.id;
  update public.reporting_cycles set status='snapshotted' where id=v_cycle.id;

  insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data)
  values(p_actor_user_id,'portfolio_snapshot_finalized','public','portfolio_snapshots',v_snapshot.id,
    'System finalized immutable weekly reporting snapshot',
    jsonb_build_object('reporting_cycle_id',v_cycle.id,'project_count',v_actual_projects,'kpi_calculation_status',coalesce(v_snapshot.portfolio_summary->>'kpi_calculation_status','not_reported')));

  return jsonb_build_object('portfolio_snapshot_id',v_snapshot.id,'reporting_cycle_id',v_cycle.id,
    'snapshot_status','finalized','project_count',v_actual_projects,'kpi_calculation_status',coalesce(v_snapshot.portfolio_summary->>'kpi_calculation_status','not_reported'));
end;
$function$;

CREATE OR REPLACE FUNCTION public.record_snapshot_correction(p_actor_user_id uuid, p_original_snapshot_id uuid, p_replacement_snapshot_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_original public.portfolio_snapshots%rowtype;
  v_replacement public.portfolio_snapshots%rowtype;
  v_original_cycle public.reporting_cycles%rowtype;
  v_replacement_cycle public.reporting_cycles%rowtype;
  v_correction_id uuid;
begin
  if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','') <> 'service_role' then
    raise exception 'Service role required';
  end if;
  if p_actor_user_id is not null and not exists(select 1 from public.user_profiles u where u.user_id=p_actor_user_id and u.is_active) then raise exception 'Forbidden: active application profile required';end if;
  if p_actor_user_id is null then raise exception 'Approver is required'; end if;
  if p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'A correction reason of 8–1000 characters is required'; end if;
  if not exists (
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=p_actor_user_id and ura.role_code in ('platform_admin','configuration_approver')
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) then raise exception 'Forbidden: snapshot correction approver permission required'; end if;

  select * into v_original from public.portfolio_snapshots where id=p_original_snapshot_id for update;
  if not found or v_original.snapshot_status<>'finalized' then raise exception 'Original snapshot must exist and be finalized'; end if;
  select * into v_replacement from public.portfolio_snapshots where id=p_replacement_snapshot_id for update;
  if not found or v_replacement.snapshot_status<>'finalized' then raise exception 'Replacement snapshot must exist and be finalized'; end if;
  if v_original.id=v_replacement.id then raise exception 'Replacement snapshot must differ from original'; end if;

  select * into v_original_cycle from public.reporting_cycles where id=v_original.reporting_cycle_id;
  select * into v_replacement_cycle from public.reporting_cycles where id=v_replacement.reporting_cycle_id;
  if v_original_cycle.period_start<>v_replacement_cycle.period_start
    or v_original_cycle.period_end<>v_replacement_cycle.period_end
    or v_original_cycle.as_of_date<>v_replacement_cycle.as_of_date
    or v_original_cycle.timezone<>v_replacement_cycle.timezone then
    raise exception 'Correction snapshot must cover the same reporting period, as-of date and timezone';
  end if;

  insert into public.snapshot_corrections(original_snapshot_id,replacement_snapshot_id,reason,approved_by)
  values(v_original.id,v_replacement.id,btrim(p_reason),p_actor_user_id)
  returning id into v_correction_id;

  insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,before_data,after_data)
  values(p_actor_user_id,'portfolio_snapshot_corrected','public','snapshot_corrections',v_correction_id,btrim(p_reason),
    jsonb_build_object('original_snapshot_id',v_original.id),
    jsonb_build_object('replacement_snapshot_id',v_replacement.id));

  return jsonb_build_object('correction_id',v_correction_id,'original_snapshot_id',v_original.id,
    'replacement_snapshot_id',v_replacement.id,'status','recorded');
end;
$function$;
