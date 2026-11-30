CREATE OR REPLACE FUNCTION private.guard_project_baseline_dates() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
begin
 if (new.baseline_start_date,new.baseline_due_date) is distinct from (old.baseline_start_date,old.baseline_due_date) then
   raise exception 'Original baseline dates are immutable; use approved revised dates';
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.guard_approved_revised_schedule_dates() RETURNS trigger LANGUAGE plpgsql SET search_path TO '' AS $function$
declare v_request_id uuid;
begin
 if tg_op='INSERT' then
   if new.approved_revised_start_date is not null or new.approved_revised_due_date is not null then
     raise exception 'New schedule records must not contain approved revised dates';
   end if;
   return new;
 end if;
 if (new.approved_revised_start_date,new.approved_revised_due_date) is distinct from (old.approved_revised_start_date,old.approved_revised_due_date) then
   if coalesce(current_setting('app.ppm_cr_apply',true),'')='on' then return new; end if;
   if tg_table_name='project_milestones' and coalesce(current_setting('app.ppm_milestone_rebaseline',true),'')='on' then
     v_request_id:=nullif(current_setting('app.ppm_milestone_rebaseline_request_id',true),'')::uuid;
     if exists(select 1 from public.project_milestone_rebaseline_requests r where r.id=v_request_id and r.project_id=new.project_id and r.milestone_id=new.id and r.status='approved' and r.decided_by=auth.uid()) then return new; end if;
   end if;
   raise exception 'Approved revised dates require an approved Change Request or matching approved milestone rebaseline';
 end if;
 return new;
end;
$function$;

CREATE OR REPLACE FUNCTION private.request_milestone_rebaseline(p_milestone_id uuid, p_proposed_start_date date, p_proposed_due_date date, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_milestone public.project_milestones%rowtype;
  v_id uuid:=gen_random_uuid();
  v_reference text;
begin
  if v_uid is null or not exists(select 1 from public.user_profiles up where up.user_id=v_uid and up.is_active) then
    raise exception 'Active application profile required';
  end if;
  if p_proposed_start_date is null and p_proposed_due_date is null then
    raise exception 'Provide at least one proposed baseline date';
  end if;
  if length(btrim(coalesce(p_reason,'')))<8 then raise exception 'A re-baseline reason of at least 8 characters is required'; end if;

  select m.* into v_milestone from public.project_milestones m where m.id=p_milestone_id for update;
  if not found then raise exception 'Milestone not found'; end if;
  if not (
    exists(select 1 from public.project_memberships pm where pm.project_id=v_milestone.project_id
      and pm.user_id=v_uid and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()))
    or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=v_uid
      and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now()))
  ) then raise exception 'Active Project Manager or Platform Administrator access required'; end if;

  if coalesce(p_proposed_start_date,coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date)) is not null
     and coalesce(p_proposed_due_date,coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date)) is not null
     and coalesce(p_proposed_start_date,coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date))
         > coalesce(p_proposed_due_date,coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date)) then
    raise exception 'Proposed baseline start date cannot be after the proposed due date';
  end if;

  v_reference:='RBL-'||upper(substr(replace(v_id::text,'-',''),1,8));
  perform set_config('app.ppm_milestone_rebaseline_request','on',true);
  insert into public.project_milestone_rebaseline_requests(
    id,project_id,milestone_id,request_reference,reason,proposed_start_date,proposed_due_date,
    requested_baseline_start_date,requested_baseline_due_date,status,requested_by,requested_at
  ) values (
    v_id,v_milestone.project_id,v_milestone.id,v_reference,btrim(p_reason),
    p_proposed_start_date,p_proposed_due_date,coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date),
    coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date),'submitted',v_uid,now()
  );
  return jsonb_build_object('request_id',v_id,'request_reference',v_reference,'status','submitted');
end;
$function$;

CREATE OR REPLACE FUNCTION private.decide_milestone_rebaseline(p_request_id uuid, p_decision text, p_decision_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_request public.project_milestone_rebaseline_requests%rowtype;
  v_milestone public.project_milestones%rowtype;
  v_new_start date;
  v_new_due date;
begin
  if v_uid is null or not exists(select 1 from public.user_profiles up where up.user_id=v_uid and up.is_active) then
    raise exception 'Active application profile required';
  end if;
  if p_decision not in ('approve','reject') then raise exception 'Decision must be approve or reject'; end if;
  if length(btrim(coalesce(p_decision_reason,'')))<8 then
    raise exception 'A decision reason of at least 8 characters is required';
  end if;

  select r.* into v_request from public.project_milestone_rebaseline_requests r
  where r.id=p_request_id for update;
  if not found or v_request.status<>'submitted' then raise exception 'Only a submitted re-baseline request can be decided'; end if;
  if v_request.requested_by=v_uid then raise exception 'The requester cannot approve or reject their own re-baseline request'; end if;
  if not (
    exists(select 1 from public.project_memberships pm where pm.project_id=v_request.project_id
      and pm.user_id=v_uid and pm.project_role='project_manager' and pm.status='active'
      and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()))
    or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=v_uid
      and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now()
      and (ura.effective_to is null or ura.effective_to>now()))
  ) then raise exception 'Active Project Manager or Platform Administrator approval access required'; end if;

  perform set_config('app.ppm_milestone_rebaseline_decision','on',true);
  if p_decision='reject' then
    update public.project_milestone_rebaseline_requests
    set status='rejected',decided_by=v_uid,decided_at=now(),decision_reason=btrim(p_decision_reason)
    where id=v_request.id;
    return jsonb_build_object('request_id',v_request.id,'status','rejected','decided_by',v_uid);
  end if;

  select m.* into v_milestone from public.project_milestones m
  where m.id=v_request.milestone_id and m.project_id=v_request.project_id for update;
  if not found then raise exception 'Target milestone no longer exists'; end if;
  if coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date) is distinct from v_request.requested_baseline_start_date
     or coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date) is distinct from v_request.requested_baseline_due_date then
    raise exception 'The milestone baseline changed after this request was submitted; create a new request using the current baseline';
  end if;

  update public.project_milestone_rebaseline_requests
  set status='approved',decided_by=v_uid,decided_at=now(),decision_reason=btrim(p_decision_reason)
  where id=v_request.id;

  v_new_start:=coalesce(v_request.proposed_start_date,coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date));
  v_new_due:=coalesce(v_request.proposed_due_date,coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date));
  perform set_config('app.ppm_milestone_rebaseline','on',true);
  perform set_config('app.ppm_milestone_rebaseline_request_id',v_request.id::text,true);
  update public.project_milestones
  set approved_revised_start_date=v_new_start,approved_revised_due_date=v_new_due,updated_at=now()
  where id=v_milestone.id;

  insert into public.project_milestone_baseline_history(
    project_id,milestone_id,rebaseline_request_id,previous_start_date,previous_due_date,
    new_start_date,new_due_date,applied_by,applied_at,reason
  ) values (
    v_request.project_id,v_request.milestone_id,v_request.id,
    coalesce(v_milestone.approved_revised_start_date,v_milestone.baseline_start_date),coalesce(v_milestone.approved_revised_due_date,v_milestone.baseline_due_date),
    v_new_start,v_new_due,v_uid,now(),v_request.reason||' | Approval: '||btrim(p_decision_reason)
  );

  update public.project_milestone_rebaseline_requests
  set status='applied',applied_at=now()
  where id=v_request.id;

  return jsonb_build_object('request_id',v_request.id,'status','applied','decided_by',v_uid,
    'new_start_date',v_new_start,'new_due_date',v_new_due);
end;
$function$;
drop trigger project_milestones_approved_revised_guard on public.project_milestones;
create trigger project_milestones_approved_revised_guard before insert or update on public.project_milestones for each row execute function private.guard_approved_revised_schedule_dates();
drop trigger project_activities_approved_revised_guard on public.project_activities;
create trigger project_activities_approved_revised_guard before insert or update on public.project_activities for each row execute function private.guard_approved_revised_schedule_dates();
