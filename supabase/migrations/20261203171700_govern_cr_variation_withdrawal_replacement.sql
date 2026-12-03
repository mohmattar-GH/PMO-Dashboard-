-- Preserve every withdrawn/rejected variation, but permit one live replacement per CR.
drop index public.project_variations_change_request_uq;
create unique index project_variations_change_request_uq on public.project_contract_variations(change_request_id) where change_request_id is not null and status<>'rejected';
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
    if old.status='draft' and new.status='rejected' and v_is_pm and coalesce(current_setting('app.ppm_cr_variation_withdraw',true),'')='on' then
      select * into v_cr from public.project_change_requests where id=old.change_request_id and project_id=old.project_id and contract_id=old.contract_id and contract_variation_id=old.id for update;
      if not found or v_cr.status not in ('draft','rejected') or (v_cr.status='rejected' and v_cr.decided_by is distinct from auth.uid()) then raise exception 'Only a linked draft or rejected CR permits withdrawal';end if;
      if (to_jsonb(new)-array['status','decided_by','decided_at','decision_reason','updated_at']) is distinct from (to_jsonb(old)-array['status','decided_by','decided_at','decision_reason','updated_at']) then raise exception 'Withdrawal cannot alter variation terms';end if;
      if new.decision_reason is null or length(btrim(new.decision_reason)) not between 8 and 2000 then raise exception 'Withdrawal reason required';end if;
      new.decided_by:=auth.uid();new.decided_at:=now();return new;
    end if;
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
  if old.contract_variation_id is not null and (new.contract_id,new.contract_variation_id) is distinct from (old.contract_id,old.contract_variation_id) then
    if not (old.status='draft' and new.status='draft' and new.contract_variation_id is null and new.contract_id is not distinct from old.contract_id and coalesce(current_setting('app.ppm_cr_variation_withdraw',true),'')='on' and exists(select 1 from public.project_contract_variations v where v.id=old.contract_variation_id and v.change_request_id=old.id and v.project_id=old.project_id and v.status='rejected')) then raise exception 'Linked variation and contract are immutable';end if;
  end if;
  if coalesce(current_setting('app.ppm_cr_transition',true),'')<>'on' and (new.implementation_owner_id,new.implementation_due_date) is distinct from (old.implementation_owner_id,old.implementation_due_date) then raise exception 'Use the implementation workflow to assign owner and due date';end if;
  if old.status <> 'draft' and new.assigned_to is distinct from old.assigned_to then raise exception 'The assigned Project Manager is immutable after submission'; end if;
  if old.status <> 'draft' and new.workflow_version_id is distinct from old.workflow_version_id then raise exception 'Impact-assessment configuration is fixed after submission'; end if;
  if old.status <> 'draft' and (new.title,new.description,new.justification,new.request_type,new.category,new.priority,new.contract_id,new.contract_variation_id) is distinct from (old.title,old.description,old.justification,old.request_type,old.category,old.priority,old.contract_id,old.contract_variation_id) then raise exception 'Submitted Change Request details are immutable'; end if;
  return new;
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
  if exists(select 1 from public.project_contract_variations where change_request_id=v_cr.id and status='rejected') then
    v_variation_ref:=v_variation_ref||'-R'||(select count(*) from public.project_contract_variations where change_request_id=v_cr.id and status='rejected')::text;
  end if;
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
create function private.withdraw_cr_draft_variation(p_change_request_id uuid,p_reason text) returns uuid language plpgsql security definer set search_path='' as $$
declare c public.project_change_requests%rowtype; u uuid:=auth.uid();
begin
 if u is null or not private.ppm_active_profile() then raise exception 'Active application profile required';end if;
 if p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'Withdrawal reason must be 8-1000 characters';end if;
 select * into c from public.project_change_requests where id=p_change_request_id for update;
 if not found or c.status<>'draft' or c.contract_variation_id is null then raise exception 'Draft CR with linked variation required';end if;
 if not (exists(select 1 from public.project_memberships m where m.project_id=c.project_id and m.user_id=u and m.project_role='project_manager' and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())) or exists(select 1 from public.user_global_role_assignments r where r.user_id=u and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now()))) then raise exception 'PM or platform administrator required';end if;
 perform set_config('app.ppm_cr_variation_withdraw','on',true);
 update public.project_contract_variations set status='rejected',decision_reason=btrim(p_reason) where id=c.contract_variation_id and change_request_id=c.id and project_id=c.project_id and status='draft';
 if not found then raise exception 'Linked draft variation unavailable';end if;
 update public.project_change_requests set contract_variation_id=null,updated_at=now() where id=c.id;
 insert into public.project_change_request_history(change_request_id,project_id,event_code,from_status,to_status,actor_user_id,event_reason,event_data) values(c.id,c.project_id,'draft_variation_withdrawn','draft','draft',u,btrim(p_reason),jsonb_build_object('withdrawn_variation_id',c.contract_variation_id));
 perform set_config('app.ppm_cr_variation_withdraw','off',true);
 return c.contract_variation_id;
end;$$;
revoke all on function private.withdraw_cr_draft_variation(uuid,text) from public,anon;
grant execute on function private.withdraw_cr_draft_variation(uuid,text) to authenticated;
create function public.withdraw_cr_draft_variation(p_change_request_id uuid,p_reason text) returns uuid language sql security invoker set search_path='' as $$select private.withdraw_cr_draft_variation(p_change_request_id,p_reason);$$;
revoke all on function public.withdraw_cr_draft_variation(uuid,text) from public,anon;
grant execute on function public.withdraw_cr_draft_variation(uuid,text) to authenticated;
create function private.reject_cr_linked_variation() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.status='submitted' and new.status='rejected' and new.contract_variation_id is not null then
   perform set_config('app.ppm_cr_variation_withdraw','on',true);
   update public.project_contract_variations set status='rejected',decision_reason='Rejected through Change Request '||new.cr_reference||': '||left(new.decision_reason,1800) where id=new.contract_variation_id and project_id=new.project_id and change_request_id=new.id and status='draft';
   if not found then raise exception 'Linked draft variation unavailable for rejection';end if;
   perform set_config('app.ppm_cr_variation_withdraw','off',true);
 end if;
 return new;
end;$$;
revoke all on function private.reject_cr_linked_variation() from public,anon,authenticated;
create trigger cr_reject_linked_variation after update of status on public.project_change_requests for each row execute function private.reject_cr_linked_variation();
