CREATE OR REPLACE FUNCTION private.process_ppm_scheduled_notifications()
 RETURNS integer
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare e record; event text; rule public.ppm_notification_rules%rowtype; count_sent integer:=0;
begin
 if not pg_try_advisory_xact_lock(hashtextextended('ppm_scheduled_notifications',0)) then return 0;end if;
 if not exists(select 1 from public.ppm_notification_rules r where r.is_enabled and r.event_code in ('milestone_due','milestone_overdue','deliverable_submission_due','deliverable_submission_overdue','cr_decision_due','cr_decision_overdue') and (r.effective_from is null or r.effective_from<=now()) and (r.effective_to is null or r.effective_to>now())) then return 0;end if;
 for e in
 select 'milestones' module,'milestone' prefix,m.project_id,'project_milestones' source,m.id,m.name title,
 ((coalesce(m.approved_revised_due_date,m.baseline_due_date)+1)::timestamp at time zone p.timezone) deadline,array[m.owner_user_id] targets
 from public.project_milestones m join public.projects p on p.id=m.project_id where m.actual_due_date is null and coalesce(m.approved_revised_due_date,m.baseline_due_date) is not null and p.lifecycle_status='active'
 union all
 select 'deliverables','deliverable_submission',d.project_id,'contract_deliverables',d.id,d.name,
 ((coalesce(d.approved_revised_submission_date,d.baseline_submission_date)+1)::timestamp at time zone p.timezone),array[d.owner_user_id,d.reviewer_user_id]
 from public.contract_deliverables d join public.projects p on p.id=d.project_id where d.actual_submission_date is null and d.acceptance_status<>'accepted' and coalesce(d.approved_revised_submission_date,d.baseline_submission_date) is not null and p.lifecycle_status='active'
 union all
 select 'change_request','cr_decision',c.project_id,'project_change_requests',c.id,c.title,c.target_decision_at,array[c.assigned_to,c.requested_by]
 from public.project_change_requests c join public.projects p on p.id=c.project_id where c.status='submitted' and c.target_decision_at is not null and p.lifecycle_status='active'
 loop
   event:=e.prefix||case when e.deadline<=now() then '_overdue' else '_due' end;
   select * into rule from private.effective_notification_rules(e.module,event,e.project_id) where is_enabled;
   if not found or (e.deadline>now() and e.deadline>now()+make_interval(mins=>rule.lead_time_minutes)) then continue;end if;
   count_sent:=count_sent+private.emit_ppm_notification(e.module,event,e.project_id,e.source,e.id,to_char(e.deadline at time zone 'UTC','YYYY-MM-DD HH24:MI:SS.US'),
    case when e.deadline<=now() then 'Overdue commitment' else 'Upcoming commitment' end,
    e.title||' — commitment deadline '||to_char(e.deadline at time zone 'UTC','YYYY-MM-DD HH24:MI')||' UTC',null,e.targets,null);
 end loop;
 return count_sent;
end; $function$;

CREATE OR REPLACE FUNCTION private.validate_notification_rule_configuration()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_key text; v_allowed text[]:=array['project_roles','global_roles','include_target_users','exclude_actor'];
begin
  if auth.uid() is null or not exists(select 1 from public.user_profiles u join public.user_global_role_assignments r on r.user_id=u.user_id where u.user_id=auth.uid() and u.is_active and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())) then raise exception 'Active platform administrator required';end if;
  if tg_op='INSERT' then new.created_by:=auth.uid();new.created_at:=now();else
    if (new.id,new.project_id,new.rule_code,new.module_code,new.event_code,new.created_by,new.created_at) is distinct from (old.id,old.project_id,old.rule_code,old.module_code,old.event_code,old.created_by,old.created_at) then raise exception 'Notification rule identity and scope are immutable';end if;
  end if;
  if length(btrim(new.rule_code))=0 or length(btrim(new.rule_name))=0 then raise exception 'Rule code and name required';end if;
  if not ((new.module_code='change_request' and new.event_code in ('cr_submitted','cr_accepted','cr_rejected','cr_decision_due','cr_decision_overdue'))
       or (new.module_code='deliverables' and new.event_code in ('deliverable_submitted','deliverable_review_accepted','deliverable_changes_required','deliverable_rejected','deliverable_accepted','deliverable_submission_due','deliverable_submission_overdue'))
       or (new.module_code='milestones' and new.event_code in ('milestone_rebaseline_submitted','milestone_rebaseline_approved','milestone_rebaseline_rejected','milestone_due','milestone_overdue'))) then raise exception 'Unsupported operational event';end if;
  if new.timezone_mode<>'project' then raise exception 'Project timezone required';end if;
  if jsonb_typeof(new.recipient_rules)<>'object' then raise exception 'Recipient rules must be a JSON object'; end if;
  for v_key in select jsonb_object_keys(new.recipient_rules) loop
    if not v_key=any(v_allowed) then raise exception 'Unsupported recipient rule key: %',v_key; end if;
  end loop;
  if new.recipient_rules ? 'project_roles' and jsonb_typeof(new.recipient_rules->'project_roles')<>'array' then raise exception 'recipient_rules.project_roles must be an array'; end if;
  if new.recipient_rules ? 'global_roles' and jsonb_typeof(new.recipient_rules->'global_roles')<>'array' then raise exception 'recipient_rules.global_roles must be an array'; end if;
  if new.recipient_rules ? 'include_target_users' and jsonb_typeof(new.recipient_rules->'include_target_users')<>'boolean' then raise exception 'recipient_rules.include_target_users must be boolean'; end if;
  if new.recipient_rules ? 'exclude_actor' and jsonb_typeof(new.recipient_rules->'exclude_actor')<>'boolean' then raise exception 'recipient_rules.exclude_actor must be boolean'; end if;
  if jsonb_typeof(new.trigger_conditions)<>'object' or new.trigger_conditions<>'{}'::jsonb then
    raise exception 'This release supports immediate event rules only; trigger conditions are not yet evaluated';
  end if;
  if jsonb_typeof(new.escalation_rules)<>'object' or new.escalation_rules<>'{}'::jsonb
     or jsonb_typeof(new.quiet_hours)<>'object' or new.quiet_hours<>'{}'::jsonb
     or (new.lead_time_minutes<>0 and new.event_code not in ('milestone_due','deliverable_submission_due','cr_decision_due')) or new.repeat_interval_minutes is not null then
    raise exception 'Repeat intervals, quiet hours and custom escalation expressions are not supported; configure separate overdue event rules';
  end if;
  if exists(select 1 from jsonb_array_elements_text(coalesce(new.recipient_rules->'project_roles','[]'::jsonb)) r(v) where v is null or v not in ('project_manager','team_lead','finance','project_viewer')) or exists(select 1 from jsonb_array_elements_text(coalesce(new.recipient_rules->'global_roles','[]'::jsonb)) r(v) where v is null or v not in ('platform_admin','executive_viewer')) then raise exception 'Unsupported notification recipient role';end if;
  if new.is_enabled and coalesce(jsonb_array_length(new.recipient_rules->'project_roles'),0)=0 and coalesce(jsonb_array_length(new.recipient_rules->'global_roles'),0)=0 and not coalesce((new.recipient_rules->>'include_target_users')::boolean,false) then raise exception 'Enabled rule requires recipients';end if;
  if new.is_enabled and new.event_code in ('milestone_due','deliverable_submission_due','cr_decision_due') and new.lead_time_minutes<=0 then raise exception 'Enabled upcoming reminders require a positive lead time';end if;
  if new.severity not in ('info','normal','warning','critical') then raise exception 'Unsupported notification severity'; end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.guard_ppm_workflow_version_mutation()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  perform private.require_workflow_admin();
  if tg_op='DELETE' then
    if old.status <> 'draft' then
      raise exception 'Published workflow versions cannot be deleted';
    end if;
    return old;
  end if;

  if old.status='draft' and new.status='published' then
    if coalesce(current_setting('app.ppm_publish_workflow',true),'') <> 'on' then
      raise exception 'Publish workflow versions through the publication action';
    end if;
    return new;
  end if;

  if old.status='published' and new.status='retired' then
    if (to_jsonb(new)-array['status','effective_to'])
       is distinct from (to_jsonb(old)-array['status','effective_to'])
       or new.effective_to is null or new.effective_to > now() then
      raise exception 'Retirement may only close the effective period of a published version';
    end if;
    return new;
  end if;

  raise exception 'Workflow version is immutable; create a new draft version';
end;
$function$;
