alter table public.ppm_workflow_template_versions add column execution_mode text not null default 'impact_only' check(execution_mode in ('impact_only','staged_review'));
alter table public.project_change_request_approvals add column activated_at timestamptz,add column due_at timestamptz,add column delegated_from_user_id uuid references auth.users(id),add column delegate_user_id uuid references auth.users(id),add column delegated_by uuid references auth.users(id),add column delegation_expires_at timestamptz,add column delegation_reason text,add column delegation_revoked_at timestamptz,add column decision_via_delegation boolean not null default false;
create unique index cr_review_slot_unique on public.project_change_request_approvals(change_request_id,stage_id,round_no,approval_sequence);
-- Role membership is evaluated live. All reviewers must already have CR read scope.
create function private.cr_review_reader(p_user uuid,p_project uuid) returns boolean language sql stable set search_path='' as $$
select exists(select 1 from public.user_profiles u where u.user_id=p_user and u.is_active) and
(exists(select 1 from public.project_memberships m where m.user_id=p_user and m.project_id=p_project and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now()))
or exists(select 1 from public.user_global_role_assignments r where r.user_id=p_user and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())));
$$;
create function private.cr_review_role(p_user uuid,p_project uuid,p_role text) returns boolean language sql stable set search_path='' as $$
select private.cr_review_reader(p_user,p_project) and
(exists(select 1 from public.project_memberships m where m.user_id=p_user and m.project_id=p_project and m.project_role=p_role and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now()))
or exists(select 1 from public.user_global_role_assignments r where r.user_id=p_user and r.role_code=p_role and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())));
$$;
revoke all on function private.cr_review_reader(uuid,uuid),private.cr_review_role(uuid,uuid,text) from public,anon,authenticated;
-- Deliberately support a linear stage graph, not arbitrary branches or silent ignored rules.
create function private.validate_cr_staged_definition(p_version uuid) returns void language plpgsql set search_path='' as $$
declare s record; n int; last_stage uuid;
begin
 select count(*) into n from public.ppm_workflow_stages where workflow_version_id=p_version;
 if n<2 then raise exception 'Staged review needs review stages and one approved terminal';end if;
 select id into last_stage from public.ppm_workflow_stages where workflow_version_id=p_version order by sequence_no desc limit 1;
 for s in select st.*,lead(id) over(order by sequence_no) next_id from public.ppm_workflow_stages st where workflow_version_id=p_version loop
   if s.id=last_stage then
     if not s.is_terminal or s.decision_outcome is distinct from 'approved' or cardinality(s.required_role_codes)<>0 or cardinality(s.required_fields)<>0 then raise exception 'Last stage must be an approved terminal without role or field requirements';end if;
   else
     if s.is_terminal or s.decision_outcome is not null or coalesce(cardinality(s.required_role_codes),0)=0 or s.sla_hours is null then raise exception 'Each review stage needs roles, positive SLA and no terminal outcome';end if;
     if cardinality(s.required_role_codes)<>(select count(distinct x) from unnest(s.required_role_codes) x) then raise exception 'Review stage roles must be distinct';end if;
     if exists(select 1 from unnest(s.required_fields) x where x not in ('title','description','justification','contract_id','category','priority','request_type','target_decision_at')) then raise exception 'Unsupported required field in executable CR stage';end if;
     if (select count(*) from public.ppm_workflow_transitions t where t.workflow_version_id=p_version and t.from_stage_id=s.id)<>1 or not exists(select 1 from public.ppm_workflow_transitions t where t.workflow_version_id=p_version and t.from_stage_id=s.id and t.to_stage_id=s.next_id and t.action_code in ('approve','accept') and t.requires_comment and t.prevents_self_approval and t.allowed_role_codes @> s.required_role_codes and s.required_role_codes @> t.allowed_role_codes) then raise exception 'Review stages require one forward approve/accept transition with matching roles, comment and no self-approval';end if;
   end if;
 end loop;
 if exists(select 1 from public.ppm_workflow_transitions where workflow_version_id=p_version and from_stage_id=last_stage) then raise exception 'Terminal stage cannot have transitions';end if;
end;$$;
revoke all on function private.validate_cr_staged_definition(uuid) from public,anon,authenticated;
create function private.initialize_cr_review_slots(p_cr uuid) returns void language plpgsql set search_path='' as $$
declare c public.project_change_requests%rowtype; s record; role_name text; seq integer;
begin
 select * into c from public.project_change_requests where id=p_cr;
 if not found or c.status<>'draft' then raise exception 'Draft CR required';end if;
 perform private.validate_cr_staged_definition(c.workflow_version_id);
 for s in select * from public.ppm_workflow_stages where workflow_version_id=c.workflow_version_id and not is_terminal order by sequence_no loop
   if exists(select 1 from unnest(s.required_fields) field where nullif(btrim(to_jsonb(c)->>field),'') is null) then raise exception 'Required workflow fields missing in stage %',s.stage_name;end if;
   seq:=0;
   foreach role_name in array s.required_role_codes loop
     seq:=seq+1;
     if not exists(select 1 from public.user_profiles u where u.user_id<>c.requested_by and private.cr_review_role(u.user_id,c.project_id,role_name)) then raise exception 'No independent eligible reviewer for role %',role_name;end if;
     insert into public.project_change_request_approvals(change_request_id,project_id,stage_id,approval_sequence,approver_role_code) values(c.id,c.project_id,s.id,seq,role_name);
   end loop;
 end loop;
end;$$;
create function private.advance_cr_review_slots(p_cr uuid) returns void language plpgsql set search_path='' as $$
declare st uuid; mode text; sla integer; next_slot uuid;
begin
 if exists(select 1 from public.project_change_request_approvals where change_request_id=p_cr and status='rejected') then return;end if;
 select s.id,s.approval_mode,s.sla_hours into st,mode,sla from public.ppm_workflow_stages s where exists(select 1 from public.project_change_request_approvals a where a.change_request_id=p_cr and a.stage_id=s.id and a.status='pending') order by s.sequence_no limit 1;
 if not found then return;end if;
 if mode='sequential' then
   select id into next_slot from public.project_change_request_approvals where change_request_id=p_cr and stage_id=st and status='pending' order by approval_sequence limit 1;
 end if;
 update public.project_change_request_approvals set activated_at=now(),due_at=now()+make_interval(hours=>sla)
 where change_request_id=p_cr and stage_id=st and status='pending' and activated_at is null and (mode='parallel' or id=next_slot);
end;$$;
revoke all on function private.initialize_cr_review_slots(uuid),private.advance_cr_review_slots(uuid) from public,anon,authenticated;
-- Runtime writes only through authorized private RPC, no client table write grants.
create function private.review_cr_stage_approval(p_approval_id uuid,p_decision text,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); a public.project_change_request_approvals%rowtype;c public.project_change_requests%rowtype; delegated boolean;
begin
 if u is null or not private.ppm_active_profile() then raise exception 'Active application profile required';end if;
 if p_decision not in ('approved','rejected') or p_reason is null or length(btrim(p_reason)) not between 8 and 2000 then raise exception 'Valid review decision and reason required';end if;
 select * into c from public.project_change_requests where id=(select change_request_id from public.project_change_request_approvals where id=p_approval_id) for update;
 if not found or c.status<>'submitted' then raise exception 'Submitted CR review required';end if;
 select * into a from public.project_change_request_approvals where id=p_approval_id and change_request_id=c.id for update;
 if not found or a.status<>'pending' or a.activated_at is null then raise exception 'Review slot is not active';end if;
 if u=c.requested_by then raise exception 'Requester cannot review own CR';end if;
 delegated:=coalesce(a.delegate_user_id=u and a.delegation_revoked_at is null and a.delegation_expires_at>now() and private.cr_review_role(a.delegated_from_user_id,c.project_id,a.approver_role_code) and private.cr_review_reader(u,c.project_id),false);
 if not (private.cr_review_role(u,c.project_id,a.approver_role_code) or delegated) then raise exception 'Current role or valid scoped delegation required';end if;
 if exists(select 1 from public.project_change_request_approvals x where x.change_request_id=c.id and x.stage_id=a.stage_id and x.status='approved' and x.decided_by=u) then raise exception 'Independent reviewer required for each role in a stage';end if;
 update public.project_change_request_approvals set status=p_decision,decision=p_decision,decision_reason=btrim(p_reason),decided_at=now(),decided_by=u,decision_via_delegation=delegated and not private.cr_review_role(u,c.project_id,a.approver_role_code) where id=a.id;
 if p_decision='rejected' then update public.project_change_request_approvals set status='cancelled' where change_request_id=c.id and status='pending';else perform private.advance_cr_review_slots(c.id);end if;
 insert into public.project_change_request_history(change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data) values(c.id,c.project_id,'stage_review_'||p_decision,'submitted','submitted',u,btrim(p_reason),jsonb_build_object('approval_id',a.id,'stage_id',a.stage_id,'role',a.approver_role_code,'delegated',delegated,'due_at',a.due_at,'late',now()>a.due_at));
 return a.id;
end;$$;
revoke all on function private.review_cr_stage_approval(uuid,text,text) from public,anon;
grant execute on function private.review_cr_stage_approval(uuid,text,text) to authenticated;
create function public.review_cr_stage_approval(p_approval_id uuid,p_decision text,p_reason text) returns uuid language sql security invoker set search_path='' as $$select private.review_cr_stage_approval(p_approval_id,p_decision,p_reason);$$;
revoke all on function public.review_cr_stage_approval(uuid,text,text) from public,anon;
grant execute on function public.review_cr_stage_approval(uuid,text,text) to authenticated;
-- Admin-authorized delegation for one review slot, never PM final decision or general role grants.
create function private.manage_cr_review_delegation(p_approval_id uuid,p_action text,p_from_user uuid,p_to_user uuid,p_expires_at timestamptz,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=private.require_ppm_administrator(); a public.project_change_request_approvals%rowtype; c public.project_change_requests%rowtype;
begin
 if p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'Delegation reason required';end if;
 select * into c from public.project_change_requests where id=(select change_request_id from public.project_change_request_approvals where id=p_approval_id) for update;
 if not found or c.status<>'submitted' then raise exception 'Submitted CR required';end if;
 select * into a from public.project_change_request_approvals where id=p_approval_id for update;
 if not found or a.status<>'pending' then raise exception 'Pending review slot required';end if;
 if p_action='grant' then
   if a.approver_role_code='project_manager' then raise exception 'Project Manager approval cannot be delegated';end if;
   if p_from_user is null or p_to_user is null or p_from_user=p_to_user or p_from_user=c.requested_by or p_to_user=c.requested_by or p_to_user=u or not private.cr_review_role(p_from_user,c.project_id,a.approver_role_code) or not private.cr_review_reader(p_to_user,c.project_id) then raise exception 'Eligible independent delegator and existing authorized recipient required';end if;
   if p_expires_at is null or p_expires_at<=now() then raise exception 'Future delegation expiry required';end if;
   if a.delegate_user_id is not null then raise exception 'Only one delegation per review slot; revoke or use original role';end if;
   update public.project_change_request_approvals set delegated_from_user_id=p_from_user,delegate_user_id=p_to_user,delegated_by=u,delegation_expires_at=p_expires_at,delegation_reason=btrim(p_reason) where id=a.id;
 elsif p_action='revoke' then
   if a.delegate_user_id is null or a.delegation_revoked_at is not null then raise exception 'No unrevoked delegation';end if;
   update public.project_change_request_approvals set delegation_revoked_at=now() where id=a.id;
 else raise exception 'Unsupported delegation action';end if;
 insert into public.project_change_request_history(change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data) values(c.id,c.project_id,'review_delegation_'||p_action,'submitted','submitted',u,btrim(p_reason),jsonb_build_object('approval_id',a.id,'from_user',coalesce(p_from_user,a.delegated_from_user_id),'to_user',coalesce(p_to_user,a.delegate_user_id),'expires_at',coalesce(p_expires_at,a.delegation_expires_at)));
 return a.id;
end;$$;
revoke all on function private.manage_cr_review_delegation(uuid,text,uuid,uuid,timestamptz,text) from public,anon;
grant execute on function private.manage_cr_review_delegation(uuid,text,uuid,uuid,timestamptz,text) to authenticated;
create function public.manage_cr_review_delegation(p_approval_id uuid,p_action text,p_from_user uuid,p_to_user uuid,p_expires_at timestamptz,p_reason text) returns uuid language sql security invoker set search_path='' as $$select private.manage_cr_review_delegation(p_approval_id,p_action,p_from_user,p_to_user,p_expires_at,p_reason);$$;
revoke all on function public.manage_cr_review_delegation(uuid,text,uuid,uuid,timestamptz,text) from public,anon;
grant execute on function public.manage_cr_review_delegation(uuid,text,uuid,uuid,timestamptz,text) to authenticated;
create policy cr_approval_existing_scope on public.project_change_request_approvals as restrictive for select to authenticated using (exists(select 1 from public.project_change_requests c where c.id=change_request_id and c.project_id=project_change_request_approvals.project_id));
create policy cr_approval_delegate_read on public.project_change_request_approvals for select to authenticated using (delegate_user_id=auth.uid());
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

  if old.status='draft' and new.status='draft' and (to_jsonb(new)-'execution_mode') is not distinct from (to_jsonb(old)-'execution_mode') then return new;end if;
  if old.status='draft' and new.status='published' then
    if new.execution_mode is distinct from old.execution_mode then raise exception 'Select execution mode before publication';end if;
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

CREATE OR REPLACE FUNCTION private.validate_cr_approval_outcome_configuration()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_module text;
begin
  if old.status='draft' and new.status='published' then
    select module_code into v_module from public.ppm_workflow_templates where id=new.template_id;
    if new.execution_mode='staged_review' then
      if v_module<>'change_request' then raise exception 'Staged execution is supported for CR only';end if;
      perform private.validate_cr_staged_definition(new.id);
    end if;
    if v_module='change_request' and not exists (
      select 1 from public.ppm_workflow_stages s
      where s.workflow_version_id=new.id and s.decision_outcome='approved'
    ) then
      raise exception 'A Change Request workflow must define an approved decision outcome stage';
    end if;
  end if;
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
  if v_version.execution_mode='staged_review' then
    perform private.initialize_cr_review_slots(v_cr.id);
  end if;
  perform set_config('app.ppm_cr_transition','on',true);
  update public.project_change_requests
  set status='submitted', current_stage_id=null, submitted_at=now(), updated_at=now()
  where id=v_cr.id;

  if v_version.execution_mode='staged_review' then perform private.advance_cr_review_slots(v_cr.id);end if;
  insert into public.project_change_request_history(
    change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data
  ) values (
    v_cr.id,v_cr.project_id,'submitted',v_cr.status,'submitted',v_uid,
    nullif(btrim(p_reason),''),jsonb_build_object('assigned_project_manager',v_cr.assigned_to,
      'impact_configuration_version_id',v_version.id,'decision_model',v_version.execution_mode)
  );

  return jsonb_build_object('change_request_id',v_cr.id,'status','submitted',
    'assigned_project_manager',v_cr.assigned_to,'submitted_at',now());
end;
$function$;

CREATE OR REPLACE FUNCTION private.decide_project_change_request(p_change_request_id uuid, p_decision text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_cr public.project_change_requests%rowtype;
  v_new_status text;
  v_financial_amount numeric(18,2);
  v_currency_count integer;
  v_currency char(3);
begin
  if v_uid is null then raise exception 'Authentication required'; end if;
  if p_decision not in ('accept','reject') then raise exception 'Decision must be accept or reject'; end if;
  if length(btrim(coalesce(p_reason,''))) < 8 then raise exception 'A decision reason of at least 8 characters is required'; end if;
  if length(p_reason)>2000 then raise exception 'Decision reason cannot exceed 2000 characters'; end if;
  if not exists (select 1 from public.user_profiles up where up.user_id=v_uid and up.is_active) then
    raise exception 'Active application profile required';
  end if;

  select cr.* into v_cr from public.project_change_requests cr
  where cr.id=p_change_request_id for update;
  if not found then raise exception 'Change Request not found'; end if;
  if v_cr.status <> 'submitted' then raise exception 'Only submitted Change Requests can receive a PM decision'; end if;
  if v_cr.assigned_to is distinct from v_uid then
    raise exception 'Only the assigned Project Manager may decide this Change Request';
  end if;
  if not exists (
    select 1 from public.project_memberships pm
    where pm.project_id=v_cr.project_id and pm.user_id=v_uid
      and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now())
  ) then
    raise exception 'An active Project Manager assignment is required to decide this Change Request';
  end if;
  if v_cr.requested_by=v_uid then raise exception 'The requester cannot decide their own Change Request'; end if;

  if p_decision='accept' then
    if exists(select 1 from public.ppm_workflow_template_versions where id=v_cr.workflow_version_id and execution_mode='staged_review') and (not exists(select 1 from public.project_change_request_approvals where change_request_id=v_cr.id) or exists(select 1 from public.project_change_request_approvals where change_request_id=v_cr.id and status<>'approved')) then raise exception 'Configured review approvals must all be completed before PM acceptance';end if;
    select coalesce(sum(i.cost_delta),0)::numeric(18,2),
      count(distinct upper(btrim(i.currency_code))),min(i.currency_code)
    into v_financial_amount,v_currency_count,v_currency
    from public.project_change_request_impacts i
    where i.change_request_id=v_cr.id and i.project_id=v_cr.project_id
      and i.assessment_status='assessed' and i.cost_delta is not null;

    if v_financial_amount<>0 then
      if v_cr.contract_id is null or v_cr.contract_variation_id is null or v_currency_count<>1 then
        raise exception 'A matching linked contract variation and one consistent currency are required for financial impact';
      end if;
      if not exists (
        select 1 from public.project_contract_variations v
        where v.id=v_cr.contract_variation_id and v.change_request_id=v_cr.id
          and v.project_id=v_cr.project_id and v.contract_id=v_cr.contract_id
          and v.status='draft' and v.amount_delta=v_financial_amount
          and upper(btrim(v.currency_code))=upper(btrim(v_currency))
      ) then raise exception 'The linked draft contract variation must match the assessed net impact and currency'; end if;
      if not exists (
        select 1 from public.project_contracts c
        join public.project_financial_terms ft on ft.project_id=c.project_id
        where c.id=v_cr.contract_id and c.project_id=v_cr.project_id
          and upper(btrim(c.currency_code))=upper(btrim(v_currency))
          and upper(btrim(ft.currency_code))=upper(btrim(v_currency))
      ) then raise exception 'Financial impact currency must match the contract and project financial terms'; end if;
    elsif v_cr.contract_variation_id is not null then
      raise exception 'A contract variation cannot be linked when the Change Request has no net financial impact';
    end if;
    v_new_status := 'accepted';
  else
    v_new_status := 'rejected';
    update public.project_change_request_approvals set status='cancelled' where change_request_id=v_cr.id and status='pending';
  end if;

  perform set_config('app.ppm_cr_transition','on',true);
  update public.project_change_requests
  set status=v_new_status,current_stage_id=null,decided_by=v_uid,decided_at=now(),
      decision_reason=btrim(p_reason),updated_at=now()
  where id=v_cr.id;

  insert into public.project_change_request_history(
    change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data
  ) values (
    v_cr.id,v_cr.project_id,'pm_'||p_decision,v_cr.status,v_new_status,v_uid,btrim(p_reason),
    jsonb_build_object('decision_model',(select execution_mode from public.ppm_workflow_template_versions where id=v_cr.workflow_version_id),'assigned_project_manager',v_cr.assigned_to)
  );

  return jsonb_build_object('change_request_id',v_cr.id,'status',v_new_status,
    'decided_by',v_uid,'decided_at',now(),'decision_model',(select execution_mode from public.ppm_workflow_template_versions where id=v_cr.workflow_version_id));
end;
$function$;
