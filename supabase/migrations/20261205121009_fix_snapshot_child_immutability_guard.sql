create or replace function private.reject_snapshot_child_mutation()
returns trigger language plpgsql set search_path='' as $$
declare
 v_parent_status text;
 v_kpi_keys text[]:=array['kpi_calculation_status','kpi_count','kpi_not_reported_count','kpi_insufficient_data_count','kpi_not_reconstructable_count','dimension_results','calculated_health_status','calculated_health_reason','calculated_health_score','reported_health_reason','reported_health_week_end','health_configuration_version_id'];
 v_mutable_columns text[]:=array['snapshot_payload','calculated_health','reported_health'];
begin
 -- Evaluate relation-specific fields only for project_snapshots; SQL boolean expressions may reorder evaluation.
 if tg_table_name='project_snapshots' and tg_op='UPDATE' then
   if coalesce(current_setting('request.jwt.claims',true)::jsonb->>'role','')='service_role'
      and coalesce(current_setting('app.snapshot_kpi_calculation',true),'off')='on'
      and new.portfolio_snapshot_id=old.portfolio_snapshot_id
      and new.project_id=old.project_id
      and (to_jsonb(new)-v_mutable_columns)=(to_jsonb(old)-v_mutable_columns)
      and (new.snapshot_payload-v_kpi_keys)=(old.snapshot_payload-v_kpi_keys) then
     select snapshot_status into v_parent_status from public.portfolio_snapshots where id=new.portfolio_snapshot_id;
     if v_parent_status='building' then return new; end if;
   end if;
 end if;
 raise exception 'Snapshot records are immutable; create a replacement snapshot instead';
end;$$;
