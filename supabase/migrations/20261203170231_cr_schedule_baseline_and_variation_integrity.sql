alter table public.project_change_request_schedule_changes add column expected_start_date date,add column expected_due_date date;
create unique index cr_schedule_activity_once on public.project_change_request_schedule_changes(change_request_id,activity_id) where activity_id is not null;
create unique index cr_schedule_milestone_once on public.project_change_request_schedule_changes(change_request_id,milestone_id) where milestone_id is not null;
create or replace function private.guard_cr_schedule_change_mutation() returns trigger language plpgsql security definer set search_path='' as $$
declare cr public.project_change_requests%rowtype; u uuid:=auth.uid(); st date; du date; actual date;
begin
 if tg_op='DELETE' then raise exception 'Schedule changes retained for audit';end if;
 if u is null or not private.ppm_active_profile() then raise exception 'Active application profile required';end if;
 select * into cr from public.project_change_requests where id=new.change_request_id and project_id=new.project_id for update;
 if not found then raise exception 'Change Request not found';end if;
 if tg_op='UPDATE' and cr.status='accepted' and coalesce(current_setting('app.ppm_cr_apply',true),'')='on' then
   if old.applied_at is not null or new.applied_by is distinct from cr.decided_by or new.applied_at is null or (to_jsonb(new)-array['previous_approved_revised_start_date','previous_approved_revised_due_date','applied_by','applied_at']) is distinct from (to_jsonb(old)-array['previous_approved_revised_start_date','previous_approved_revised_due_date','applied_by','applied_at']) then raise exception 'Invalid schedule application metadata';end if;return new;
 end if;
 if cr.status<>'draft' then raise exception 'Schedule proposals locked after submission';end if;
 if not (exists(select 1 from public.project_memberships m where m.project_id=cr.project_id and m.user_id=u and m.project_role='project_manager' and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())) or exists(select 1 from public.user_global_role_assignments r where r.user_id=u and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now()))) then raise exception 'PM or administrator required';end if;
 if tg_op='UPDATE' and (new.id,new.change_request_id,new.project_id,new.target_type,new.activity_id,new.milestone_id,new.created_by,new.created_at) is distinct from (old.id,old.change_request_id,old.project_id,old.target_type,old.activity_id,old.milestone_id,old.created_by,old.created_at) then raise exception 'Schedule proposal identity is immutable';end if;
 if new.applied_at is not null or new.applied_by is not null or new.previous_approved_revised_start_date is not null or new.previous_approved_revised_due_date is not null then raise exception 'Application metadata is server managed';end if;
 if new.change_reason is null or length(btrim(new.change_reason)) not between 8 and 1000 then raise exception 'Change reason must be 8-1000 characters';end if;
 if new.target_type='activity' then select coalesce(approved_revised_start_date,baseline_start_date),coalesce(approved_revised_due_date,baseline_due_date),actual_due_date into st,du,actual from public.project_activities where id=new.activity_id and project_id=new.project_id for share;
 elsif new.target_type='milestone' then select coalesce(approved_revised_start_date,baseline_start_date),coalesce(approved_revised_due_date,baseline_due_date),actual_due_date into st,du,actual from public.project_milestones where id=new.milestone_id and project_id=new.project_id for share;
 else raise exception 'Invalid schedule target';end if;
 if not found or actual is not null then raise exception 'Schedule target unavailable or completed';end if;
 if coalesce(new.proposed_start_date,st)>coalesce(new.proposed_due_date,du) then raise exception 'Proposed effective start exceeds due date';end if;
 new.expected_start_date:=st;new.expected_due_date:=du;
 if tg_op='INSERT' then new.created_by:=u;new.created_at:=now();end if;
 return new;
end;$$;
revoke all on function private.guard_cr_schedule_change_mutation() from public,anon,authenticated;
create policy cr_schedule_draft_update on public.project_change_request_schedule_changes for update to authenticated using (exists(select 1 from public.project_change_requests c where c.id=change_request_id and c.project_id=project_change_request_schedule_changes.project_id and c.status='draft') and (exists(select 1 from public.project_memberships m where m.project_id=project_change_request_schedule_changes.project_id and m.user_id=auth.uid() and m.project_role='project_manager' and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())) or exists(select 1 from public.user_global_role_assignments r where r.user_id=auth.uid() and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())))) with check (exists(select 1 from public.project_change_requests c where c.id=change_request_id and c.project_id=project_change_request_schedule_changes.project_id and c.status='draft'));
grant update(proposed_start_date,proposed_due_date,change_reason) on public.project_change_request_schedule_changes to authenticated;
create trigger cr_schedule_audit_changes after insert or update on public.project_change_request_schedule_changes for each row execute function private.audit_project_operational_change();
create function private.validate_cr_financial_link(p_id uuid) returns void language plpgsql set search_path='' as $$
declare c public.project_change_requests%rowtype; amount numeric; currencies integer; currency char(3);
begin
 select * into c from public.project_change_requests where id=p_id;
 select coalesce(sum(cost_delta),0),count(distinct currency_code),min(currency_code) into amount,currencies,currency from public.project_change_request_impacts where change_request_id=p_id and assessment_status='assessed' and cost_delta is not null;
 if amount=0 and c.contract_variation_id is not null then raise exception 'Zero net impact cannot retain a linked variation';end if;
 if amount<>0 and (currencies<>1 or not exists(select 1 from public.project_contract_variations v join public.project_contracts t on t.id=v.contract_id and t.project_id=v.project_id join public.project_financial_terms ft on ft.project_id=v.project_id where v.id=c.contract_variation_id and v.change_request_id=c.id and v.project_id=c.project_id and v.contract_id=c.contract_id and v.status='draft' and v.amount_delta=amount and v.currency_code=currency and t.currency_code=currency and ft.currency_code=currency)) then raise exception 'Synchronize a matching draft contract variation before submission';end if;
end;$$;
revoke all on function private.validate_cr_financial_link(uuid) from public,anon,authenticated;
CREATE OR REPLACE FUNCTION private.apply_pm_accepted_change_request()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_amount numeric(18,2);
  v_currency char(3);
  v_currency_count integer;
  v_schedule record;
  v_old_start date;
  v_old_due date;
  v_count integer := 0;
begin
  if old.status='accepted' or new.status<>'accepted' then return new; end if;
  if exists (select 1 from public.project_change_request_applications a where a.change_request_id=new.id) then
    raise exception 'This Change Request has already been applied';
  end if;

  select coalesce(sum(i.cost_delta),0)::numeric(18,2),
    count(distinct upper(btrim(i.currency_code))),min(i.currency_code)
  into v_amount,v_currency_count,v_currency
  from public.project_change_request_impacts i
  where i.change_request_id=new.id and i.project_id=new.project_id
    and i.assessment_status='assessed' and i.cost_delta is not null;

  if v_amount<>0 and (new.contract_variation_id is null or v_currency_count<>1) then
    raise exception 'A linked contract variation and one currency are required for financial impact';
  end if;
  if v_amount=0 and new.contract_variation_id is not null then
    raise exception 'A contract variation is linked but the Change Request has no net financial impact';
  end if;

  perform set_config('app.ppm_cr_apply','on',true);
  if new.contract_variation_id is not null then
    update public.project_contract_variations
    set status='approved',updated_at=now()
    where id=new.contract_variation_id and change_request_id=new.id
      and project_id=new.project_id and status='draft';
    if not found then raise exception 'Linked draft contract variation could not be approved'; end if;
  end if;

  for v_schedule in
    select * from public.project_change_request_schedule_changes
    where change_request_id=new.id and project_id=new.project_id and applied_at is null
    order by id for update
  loop
    if v_schedule.target_type='activity' then
      select approved_revised_start_date,approved_revised_due_date into v_old_start,v_old_due
      from public.project_activities where id=v_schedule.activity_id and project_id=new.project_id for update;
      if not found then raise exception 'Target activity no longer exists'; end if;
      if not exists(select 1 from public.project_activities t where t.id=v_schedule.activity_id and t.project_id=new.project_id and t.actual_due_date is null and (coalesce(t.approved_revised_start_date,t.baseline_start_date),coalesce(t.approved_revised_due_date,t.baseline_due_date)) is not distinct from (v_schedule.expected_start_date,v_schedule.expected_due_date)) then raise exception 'Schedule target baseline changed or target completed; acceptance blocked';end if;
      update public.project_activities
      set approved_revised_start_date=coalesce(v_schedule.proposed_start_date,v_schedule.expected_start_date),
          approved_revised_due_date=coalesce(v_schedule.proposed_due_date,v_schedule.expected_due_date),
          updated_at=now()
      where id=v_schedule.activity_id and project_id=new.project_id;
    else
      select approved_revised_start_date,approved_revised_due_date into v_old_start,v_old_due
      from public.project_milestones where id=v_schedule.milestone_id and project_id=new.project_id for update;
      if not found then raise exception 'Target milestone no longer exists'; end if;
      if not exists(select 1 from public.project_milestones t where t.id=v_schedule.milestone_id and t.project_id=new.project_id and t.actual_due_date is null and (coalesce(t.approved_revised_start_date,t.baseline_start_date),coalesce(t.approved_revised_due_date,t.baseline_due_date)) is not distinct from (v_schedule.expected_start_date,v_schedule.expected_due_date)) then raise exception 'Schedule target baseline changed or target completed; acceptance blocked';end if;
      update public.project_milestones
      set approved_revised_start_date=coalesce(v_schedule.proposed_start_date,v_schedule.expected_start_date),
          approved_revised_due_date=coalesce(v_schedule.proposed_due_date,v_schedule.expected_due_date),
          updated_at=now()
      where id=v_schedule.milestone_id and project_id=new.project_id;
    end if;
    update public.project_change_request_schedule_changes
    set previous_approved_revised_start_date=v_old_start,
        previous_approved_revised_due_date=v_old_due,applied_by=new.decided_by,applied_at=now()
    where id=v_schedule.id;
    v_count:=v_count+1;
  end loop;

  insert into public.project_change_request_applications(
    change_request_id,project_id,contract_variation_id,applied_by,financial_amount,currency_code,
    schedule_change_count,application_data
  ) values (
    new.id,new.project_id,new.contract_variation_id,new.decided_by,v_amount,
    case when v_amount<>0 then v_currency else null end,v_count,
    jsonb_build_object('decision_model','project_manager_only','decision_outcome','accepted',
      'schedule_changes_applied',v_count)
  );

  insert into public.project_change_request_history(
    change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data
  ) values (
    new.id,new.project_id,'accepted_changes_applied',old.status,new.status,new.decided_by,
    'Accepted CR changes applied atomically',
    jsonb_build_object('contract_variation_id',new.contract_variation_id,
      'financial_amount',v_amount,'currency_code',v_currency,'schedule_change_count',v_count)
  );
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.submit_project_change_request(p_change_request_id uuid, p_reason text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_cr public.project_change_requests%rowtype;
  v_version public.ppm_workflow_template_versions%rowtype;
  v_pm uuid;
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if not exists (select 1 from public.user_profiles up where up.user_id=v_uid and up.is_active) then
    raise exception 'Active application profile required';
  end if;

  select cr.* into v_cr
  from public.project_change_requests cr
  where cr.id=p_change_request_id
  for update;
  if not found then raise exception 'Change Request not found'; end if;
  if v_cr.status <> 'draft' then raise exception 'Only draft Change Requests can be submitted'; end if;
  if v_cr.requested_by <> v_uid and not exists (
    select 1 from public.project_memberships pm
    where pm.project_id=v_cr.project_id and pm.user_id=v_uid
      and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now())
  ) then
    raise exception 'Only the requester or an active Project Manager may submit this Change Request';
  end if;

  if v_cr.assigned_to is null then raise exception 'Assign the responsible Project Manager before submission'; end if;
  if not exists (
    select 1 from public.project_memberships pm
    where pm.project_id=v_cr.project_id and pm.user_id=v_cr.assigned_to
      and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now())
  ) then
    raise exception 'The assigned decision-maker must be an active Project Manager for this project';
  end if;

  if v_cr.workflow_version_id is null then raise exception 'Select an impact-assessment configuration before submission'; end if;
  select v.* into v_version
  from public.ppm_workflow_template_versions v
  join public.ppm_workflow_templates t on t.id=v.template_id
  where v.id=v_cr.workflow_version_id and t.module_code='change_request' and t.is_active and (t.project_id=v_cr.project_id or (t.is_global and t.project_id is null))
    and v.status='published' and v.effective_from<=now()
    and (v.effective_to is null or v.effective_to>now());
  if not found then raise exception 'The selected impact-assessment configuration is not published and effective'; end if;

  if not exists (
    select 1 from public.ppm_workflow_impact_dimensions d
    where d.workflow_version_id=v_version.id and d.is_required
  ) then raise exception 'The impact-assessment configuration has no required dimensions'; end if;

  if exists (
    select 1 from public.ppm_workflow_impact_dimensions d
    left join public.project_change_request_impacts i
      on i.change_request_id=v_cr.id and i.project_id=v_cr.project_id
     and i.impact_dimension=d.dimension_code
    where d.workflow_version_id=v_version.id and d.is_required
      and (i.id is null or i.assessment_status='not_assessed'
        or (i.assessment_status='assessed' and
            (i.assessed_by is null or i.assessed_at is null or nullif(btrim(i.impact_summary),'') is null))
        or (i.assessment_status='not_applicable' and nullif(btrim(i.not_applicable_reason),'') is null))
  ) then raise exception 'Every required impact dimension must be assessed or marked not applicable with a reason'; end if;

  if exists (
    select 1 from public.project_change_request_impacts i
    left join public.ppm_workflow_impact_dimensions d
      on d.workflow_version_id=v_version.id and d.dimension_code=i.impact_dimension
    where i.change_request_id=v_cr.id and i.project_id=v_cr.project_id and d.id is null
  ) then raise exception 'Remove impact assessments outside the selected configuration'; end if;

  perform private.validate_cr_financial_link(v_cr.id);
  perform set_config('app.ppm_cr_transition','on',true);
  update public.project_change_requests
  set status='submitted', current_stage_id=null, submitted_at=now(), updated_at=now()
  where id=v_cr.id;

  insert into public.project_change_request_history(
    change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data
  ) values (
    v_cr.id,v_cr.project_id,'submitted',v_cr.status,'submitted',v_uid,
    nullif(btrim(p_reason),''),jsonb_build_object('assigned_project_manager',v_cr.assigned_to,
      'impact_configuration_version_id',v_version.id,'decision_model','project_manager_only')
  );

  return jsonb_build_object('change_request_id',v_cr.id,'status','submitted',
    'assigned_project_manager',v_cr.assigned_to,'submitted_at',now());
end;
$function$;

CREATE OR REPLACE FUNCTION private.create_change_request_contract_variation(p_change_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_cr public.project_change_requests%rowtype;
  v_total numeric(18,2);
  v_currency_count integer;
  v_currency char(3);
  v_terms_currency char(3);
  v_contract_currency char(3);
  v_variation_id uuid;
  v_variation_ref text;
begin
  if v_uid is null or not exists(select 1 from public.user_profiles up where up.user_id=v_uid and up.is_active) then
    raise exception 'Active application profile required';
  end if;
  select cr.* into v_cr from public.project_change_requests cr
  where cr.id=p_change_request_id for update;
  if not found or v_cr.status<>'draft' then raise exception 'Only a draft Change Request can create a linked variation'; end if;
  if not (
    exists(select 1 from public.project_memberships pm where pm.project_id=v_cr.project_id
      and pm.user_id=v_uid and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()))
    or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=v_uid
      and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now()))
  ) then raise exception 'Active Project Manager or Platform Administrator access required'; end if;
  if v_cr.contract_id is null then raise exception 'Select a contract before creating a contract variation'; end if;

  select coalesce(sum(i.cost_delta),0)::numeric(18,2),
         count(distinct upper(btrim(i.currency_code))),min(i.currency_code)
  into v_total,v_currency_count,v_currency
  from public.project_change_request_impacts i
  where i.change_request_id=v_cr.id and i.project_id=v_cr.project_id
    and i.assessment_status='assessed' and i.cost_delta is not null;
  if v_total=0 then raise exception 'This Change Request has no net financial impact'; end if;
  if v_currency_count<>1 then raise exception 'Financial impacts must use one consistent currency'; end if;

  select currency_code into v_terms_currency from public.project_financial_terms where project_id=v_cr.project_id;
  select currency_code into v_contract_currency from public.project_contracts where id=v_cr.contract_id and project_id=v_cr.project_id;
  if v_terms_currency is null or v_contract_currency is null
     or upper(btrim(v_terms_currency))<>upper(btrim(v_currency))
     or upper(btrim(v_contract_currency))<>upper(btrim(v_currency)) then
    raise exception 'Financial impact currency must match the contract and project financial terms';
  end if;

  if v_cr.contract_variation_id is not null then
    select id into v_variation_id from public.project_contract_variations
    where id=v_cr.contract_variation_id and change_request_id=v_cr.id and status='draft';
    if not found then raise exception 'The Change Request already references a different variation'; end if;
    update public.project_contract_variations set amount_delta=v_total,updated_at=now() where id=v_variation_id and amount_delta is distinct from v_total;
    return jsonb_build_object('change_request_id',v_cr.id,'contract_variation_id',v_variation_id,'amount_delta',v_total,'currency_code',v_currency);
  end if;

  v_variation_ref:='CR-'||v_cr.cr_reference;
  if exists(select 1 from public.project_contract_variations where project_id=v_cr.project_id and variation_reference=v_variation_ref) then
    raise exception 'Variation reference % already exists in this project',v_variation_ref;
  end if;

  insert into public.project_contract_variations(
    project_id,contract_id,variation_reference,title,description,amount_delta,currency_code,
    status,requested_by,change_request_id
  ) values (
    v_cr.project_id,v_cr.contract_id,v_variation_ref,v_cr.title,
    'Linked to Change Request '||v_cr.cr_reference||': '||coalesce(v_cr.description,''),
    v_total,v_currency,'draft',v_uid,v_cr.id
  ) returning id into v_variation_id;

  update public.project_change_requests set contract_variation_id=v_variation_id,updated_at=now()
  where id=v_cr.id;

  return jsonb_build_object('change_request_id',v_cr.id,'contract_variation_id',v_variation_id,
    'variation_reference',v_variation_ref,'amount_delta',v_total,'currency_code',v_currency);
end;
$function$;

CREATE OR REPLACE FUNCTION private.enforce_contract_variation_workflow()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare
  v_is_pm boolean;
  v_is_finance boolean;
  v_cr public.project_change_requests%rowtype;
  v_finance_approver uuid;
  v_total numeric(18,2);
  v_currency char(3);
begin
  select exists(
    select 1 from public.project_memberships pm
    where pm.project_id=new.project_id and pm.user_id=(select auth.uid())
      and pm.status='active' and pm.effective_from<=now()
      and (pm.effective_to is null or pm.effective_to>now())
      and pm.project_role='project_manager'
  ) or exists(
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=(select auth.uid()) and ura.role_code='platform_admin'
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) into v_is_pm;

  select exists(
    select 1 from public.project_memberships pm
    where pm.project_id=new.project_id and pm.user_id=(select auth.uid())
      and pm.status='active' and pm.effective_from<=now()
      and (pm.effective_to is null or pm.effective_to>now())
      and pm.project_role='finance'
  ) or exists(
    select 1 from public.user_global_role_assignments ura
    where ura.user_id=(select auth.uid())
      and ura.role_code in ('platform_admin','finance_admin')
      and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now())
  ) into v_is_finance;

  if tg_op='INSERT' then
    if not v_is_pm or new.status<>'draft' or new.requested_by is distinct from auth.uid() then
      raise exception 'Only an authorized project manager may create a draft variation';
    end if;
    if new.change_request_id is not null then
      select * into v_cr from public.project_change_requests cr
      where cr.id=new.change_request_id and cr.project_id=new.project_id
        and cr.contract_id=new.contract_id and cr.status='draft';
      if not found then raise exception 'A CR-linked variation must reference a matching draft Change Request'; end if;
    end if;
    return new;
  end if;

  if old.change_request_id is not null then
    if new.change_request_id is distinct from old.change_request_id then
      raise exception 'A contract variation cannot be detached from its Change Request';
    end if;
    if old.status='draft' and new.status='draft' and v_is_pm then
      select * into v_cr from public.project_change_requests cr where cr.id=old.change_request_id and cr.project_id=old.project_id and cr.contract_id=old.contract_id and cr.contract_variation_id=old.id and cr.status='draft' for update;
      if not found then raise exception 'Linked draft Change Request required';end if;
      if (to_jsonb(new)-array['amount_delta','updated_at']) is distinct from (to_jsonb(old)-array['amount_delta','updated_at']) then raise exception 'Only assessed amount may be synchronized';end if;
      select coalesce(sum(i.cost_delta),0),min(i.currency_code) into v_total,v_currency from public.project_change_request_impacts i where i.change_request_id=v_cr.id and i.assessment_status='assessed' and i.cost_delta is not null;
      if v_total=0 or v_total<>new.amount_delta or v_currency is distinct from new.currency_code or exists(select 1 from public.project_change_request_impacts i where i.change_request_id=v_cr.id and i.assessment_status='assessed' and i.cost_delta<>0 and i.currency_code is distinct from new.currency_code) then raise exception 'Variation must match current assessed net amount and currency';end if;
      return new;
    end if;
    if coalesce(current_setting('app.ppm_cr_apply',true),'')='on'
       and old.status='draft' and new.status='approved' then
      select cr.* into v_cr
      from public.project_change_requests cr
      where cr.id=new.change_request_id and cr.project_id=new.project_id
        and cr.contract_id=new.contract_id and cr.contract_variation_id=new.id
        and cr.status='accepted' and cr.decided_by is not null
      for update;
      if not found then raise exception 'Only an accepted Change Request decided by its assigned Project Manager may approve this variation'; end if;

      select coalesce(sum(i.cost_delta),0)::numeric(18,2),min(i.currency_code)
      into v_total,v_currency
      from public.project_change_request_impacts i
      where i.change_request_id=v_cr.id and i.project_id=v_cr.project_id
        and i.assessment_status='assessed' and i.cost_delta is not null;
      if v_total<>new.amount_delta or upper(btrim(v_currency))<>upper(btrim(new.currency_code)) then
        raise exception 'Contract variation no longer matches the accepted CR financial impact';
      end if;

      if (new.project_id,new.contract_id,new.change_request_id,new.variation_reference,
          new.title,new.description,new.amount_delta,new.currency_code,new.requested_by,new.effective_date)
         is distinct from
         (old.project_id,old.contract_id,old.change_request_id,old.variation_reference,
          old.title,old.description,old.amount_delta,old.currency_code,old.requested_by,old.effective_date) then
        raise exception 'CR-linked variation terms are immutable during PM decision application';
      end if;
      new.submitted_at:=coalesce(new.submitted_at,v_cr.submitted_at);
      new.decided_by:=v_cr.decided_by;
      new.decided_at:=v_cr.decided_at;
      new.decision_reason:='Accepted through Change Request '||v_cr.cr_reference||' by assigned Project Manager';
      return new;
    end if;
    raise exception 'CR-linked variations can only be approved through their Change Request';
  end if;

  if old.status='draft' and new.status='submitted' then
    if not v_is_pm
       or (to_jsonb(new)-array['status','submitted_at','updated_at']) is distinct from
          (to_jsonb(old)-array['status','submitted_at','updated_at']) then
      raise exception 'Only a project manager may submit an unchanged draft variation';
    end if;
    new.submitted_at:=now();
    return new;
  end if;

  if old.status='submitted' and new.status in ('approved','rejected') then
    if not v_is_finance
       or (to_jsonb(new)-array['status','decided_by','decided_at','decision_reason','updated_at']) is distinct from
          (to_jsonb(old)-array['status','decided_by','decided_at','decision_reason','updated_at'])
       or new.decision_reason is null or length(btrim(new.decision_reason))<8 then
      raise exception 'Only finance approvers may decide a submitted variation with a reason';
    end if;
    new.decided_by:=auth.uid();
    new.decided_at:=now();
    return new;
  end if;

  raise exception 'Invalid contract variation state transition';
end;
$function$;

CREATE OR REPLACE FUNCTION private.guard_project_change_request_workflow_fields()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
begin
  if (new.id,new.project_id,new.cr_reference,new.requested_by) is distinct from (old.id,old.project_id,old.cr_reference,old.requested_by) then raise exception 'Change Request identity and requester fields are immutable'; end if;
  if coalesce(current_setting('app.ppm_cr_transition',true),'') <> 'on' then
    if (new.status,new.current_stage_id,new.submitted_at,new.decided_at,new.decided_by,new.closed_at,new.decision_reason,new.verified_by,new.verified_at,new.closure_evidence,new.implementation_status) is distinct from (old.status,old.current_stage_id,old.submitted_at,old.decided_at,old.decided_by,old.closed_at,old.decision_reason,old.verified_by,old.verified_at,old.closure_evidence,old.implementation_status) then raise exception 'Change Request lifecycle fields can only be changed through PM-only CR actions'; end if;
  end if;
  if old.contract_variation_id is not null and (new.contract_id,new.contract_variation_id) is distinct from (old.contract_id,old.contract_variation_id) then raise exception 'Linked variation and contract are immutable';end if;
  if coalesce(current_setting('app.ppm_cr_transition',true),'')<>'on' and (new.implementation_owner_id,new.implementation_due_date) is distinct from (old.implementation_owner_id,old.implementation_due_date) then raise exception 'Use the implementation workflow to assign owner and due date';end if;
  if old.status <> 'draft' and new.assigned_to is distinct from old.assigned_to then raise exception 'The assigned Project Manager is immutable after submission'; end if;
  if old.status <> 'draft' and new.workflow_version_id is distinct from old.workflow_version_id then raise exception 'Impact-assessment configuration is fixed after submission'; end if;
  if old.status <> 'draft' and (new.title,new.description,new.justification,new.request_type,new.category,new.priority,new.contract_id,new.contract_variation_id) is distinct from (old.title,old.description,old.justification,old.request_type,old.category,old.priority,old.contract_id,old.contract_variation_id) then raise exception 'Submitted Change Request details are immutable'; end if;
  return new;
end;
$function$;
