alter table public.reporting_cycles add column closure_configuration_links jsonb check(closure_configuration_links is null or jsonb_typeof(closure_configuration_links)='array');
CREATE OR REPLACE FUNCTION private.guard_reporting_cycle_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if new.status in ('closed','snapshotted') or new.closed_at is not null or new.closure_snapshot is not null or new.closure_configuration_links is not null then
    raise exception 'A reporting cycle must be created before it can be closed';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.guard_reporting_cycle_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if tg_op = 'DELETE' then
    if exists (select 1 from public.portfolio_snapshots ps where ps.reporting_cycle_id = old.id) then
      raise exception 'A reporting cycle linked to a snapshot cannot be deleted';
    end if;
    return old;
  end if;

  if old.closed_at is not null and
     (new.closed_at,new.closure_snapshot,new.closure_configuration_links,new.cycle_code,new.period_start,new.period_end,new.cutoff_at,new.as_of_date,new.timezone,new.created_by,new.created_at) is distinct from
     (old.closed_at,old.closure_snapshot,old.closure_configuration_links,old.cycle_code,old.period_start,old.period_end,old.cutoff_at,old.as_of_date,old.timezone,old.created_by,old.created_at) then
    raise exception 'A reporting cycle closure boundary is immutable';
  end if;

  if new.status = 'closed' and old.status <> 'closed' then
    if old.status in ('snapshotted','cancelled') then
      raise exception 'A snapshotted or cancelled reporting cycle cannot be closed';
    end if;
    -- Select the versions and visibility boundary in one SQL statement.
    with boundary as materialized (select clock_timestamp() closed_at,pg_current_snapshot() snap),
    effective as (
      select distinct on (s.id) v.id version_id,s.scope_type,s.project_id
      from public.reporting_configuration_sets s join public.reporting_configuration_versions v on v.configuration_set_id=s.id cross join boundary b
      where v.status='published' and v.published_transaction_id is not null
       and pg_visible_in_snapshot(v.published_transaction_id,b.snap)
       and v.created_at<=b.closed_at and v.published_at<=b.closed_at and v.effective_from<=b.closed_at
       and (v.effective_to is null or v.effective_to>b.closed_at)
      order by s.id,v.effective_from desc,v.version_number desc
    )
    select b.closed_at,b.snap::text,coalesce((select jsonb_agg(jsonb_build_object('configuration_version_id',e.version_id,'scope_type',e.scope_type,'scope_entity_id',e.project_id) order by e.scope_type,e.version_id) from effective e),'[]'::jsonb)
    into new.closed_at,new.closure_snapshot,new.closure_configuration_links from boundary b;
  elsif new.status = 'snapshotted' then
    if old.status <> 'closed' or old.closed_at is null or old.closure_snapshot is null then
      raise exception 'Only a closed cycle with a captured visibility boundary can be snapshotted';
    end if;
  elsif old.status = 'closed' and new.status <> 'closed' then
    raise exception 'A closed reporting cycle can only transition to snapshotted';
  end if;

  if old.closed_at is null and new.status<>'closed' and new.closure_configuration_links is distinct from old.closure_configuration_links then raise exception 'Configuration lineage can only be captured at closure';end if;
  if exists (select 1 from public.portfolio_snapshots ps where ps.reporting_cycle_id = old.id) then
    if old.status <> 'closed' or new.status <> 'snapshotted'
       or (to_jsonb(new) - 'status' - 'updated_at') <> (to_jsonb(old) - 'status' - 'updated_at') then
      raise exception 'A snapshotted reporting cycle is immutable; only closed-to-snapshotted is permitted';
    end if;
  end if;

  new.updated_at := clock_timestamp();
  return new;
end;
$function$;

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

  if v_cycle.closure_configuration_links is null then raise exception 'Reporting cycle has no captured configuration lineage; a new governed cycle is required';end if;
  select count(*) into v_global_count from jsonb_to_recordset(v_cycle.closure_configuration_links) as l(configuration_version_id uuid,scope_type text,scope_entity_id uuid) where l.scope_type='global';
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
  select v_snapshot_id,l.configuration_version_id,l.scope_type,l.scope_entity_id
  from jsonb_to_recordset(v_cycle.closure_configuration_links) as l(configuration_version_id uuid,scope_type text,scope_entity_id uuid)
  where l.scope_type='global' or (l.scope_type='project' and exists(
    select 1 from (select distinct on (h.record_id) h.record_id,h.operation from private.operational_record_history h where h.source_table='projects' and pg_visible_in_snapshot(h.transaction_id::xid8,v_cycle.closure_snapshot::pg_snapshot) order by h.record_id,h.recorded_at desc,h.history_id desc) historical_project
    where historical_project.record_id=l.scope_entity_id and historical_project.operation<>'delete'));
  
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
