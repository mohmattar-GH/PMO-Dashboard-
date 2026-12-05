-- Controlled milestone baseline re-baselining with separation of duties and immutable history.

alter table public.project_milestone_rebaseline_requests
  add column requested_baseline_start_date date,
  add column requested_baseline_due_date date,
  add constraint milestone_rebaseline_proposal_required_ck
    check (proposed_start_date is not null or proposed_due_date is not null),
  add constraint milestone_rebaseline_snapshot_dates_ck
    check (requested_baseline_start_date is null or requested_baseline_due_date is null
      or requested_baseline_start_date<=requested_baseline_due_date),
  add constraint milestone_rebaseline_decision_metadata_ck
    check (status not in ('approved','rejected','applied')
      or (decided_by is not null and decided_at is not null and length(btrim(coalesce(decision_reason,'')))>=8)),
  add constraint milestone_rebaseline_applied_at_ck
    check (status<>'applied' or applied_at is not null);

alter table public.project_milestone_rebaseline_requests
  add constraint milestone_rebaseline_id_project_milestone_uq
  unique(id,project_id,milestone_id),
  add constraint milestone_rebaseline_milestone_project_fk
  foreign key(milestone_id,project_id)
  references public.project_milestones(id,project_id) on delete restrict;

alter table public.project_milestone_baseline_history
  add constraint milestone_baseline_history_milestone_project_fk
  foreign key(milestone_id,project_id)
  references public.project_milestones(id,project_id) on delete restrict,
  add constraint milestone_baseline_history_request_scope_fk
  foreign key(rebaseline_request_id,project_id,milestone_id)
  references public.project_milestone_rebaseline_requests(id,project_id,milestone_id) on delete restrict;

create unique index milestone_rebaseline_one_pending_per_milestone_uq
  on public.project_milestone_rebaseline_requests(milestone_id)
  where status='submitted';
create unique index milestone_baseline_history_one_per_request_uq
  on public.project_milestone_baseline_history(rebaseline_request_id);
create index milestone_rebaseline_milestone_project_idx
  on public.project_milestone_rebaseline_requests(milestone_id,project_id);
create index milestone_baseline_history_request_scope_idx
  on public.project_milestone_baseline_history(rebaseline_request_id,project_id,milestone_id);
create index milestone_baseline_history_milestone_scope_idx
  on public.project_milestone_baseline_history(milestone_id,project_id);

create or replace function private.guard_project_baseline_dates()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
declare v_request_id uuid;
begin
  if new.baseline_start_date is distinct from old.baseline_start_date
     or new.baseline_due_date is distinct from old.baseline_due_date then
    if tg_table_name<>'project_milestones'
       or coalesce(current_setting('app.ppm_milestone_rebaseline',true),'')<>'on' then
      raise exception 'Baseline dates are immutable; use the approved milestone re-baseline workflow';
    end if;
    v_request_id:=nullif(current_setting('app.ppm_milestone_rebaseline_request_id',true),'')::uuid;
    if v_request_id is null or not exists (
      select 1 from public.project_milestone_rebaseline_requests r
      where r.id=v_request_id and r.project_id=new.project_id and r.milestone_id=new.id
        and r.status='approved' and r.decided_by=auth.uid()
    ) then
      raise exception 'Milestone baseline changes require the matching approved re-baseline request';
    end if;
  end if;
  return new;
end;
$$;

create or replace function private.guard_milestone_rebaseline_request_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if tg_op='INSERT' then
    if coalesce(current_setting('app.ppm_milestone_rebaseline_request',true),'')<>'on'
       or new.status<>'submitted' or new.requested_by is distinct from auth.uid()
       or new.decided_by is not null or new.decided_at is not null or new.applied_at is not null then
      raise exception 'Create re-baseline requests through the controlled request action';
    end if;
    return new;
  end if;
  if tg_op='UPDATE' and coalesce(current_setting('app.ppm_milestone_rebaseline_decision',true),'')='on' then
    if (new.id,new.project_id,new.milestone_id,new.request_reference,new.reason,
        new.proposed_start_date,new.proposed_due_date,new.requested_baseline_start_date,
        new.requested_baseline_due_date,new.requested_by,new.requested_at,new.created_at)
       is distinct from
       (old.id,old.project_id,old.milestone_id,old.request_reference,old.reason,
        old.proposed_start_date,old.proposed_due_date,old.requested_baseline_start_date,
        old.requested_baseline_due_date,old.requested_by,old.requested_at,old.created_at) then
      raise exception 'Re-baseline request details are immutable after submission';
    end if;
    if old.status='submitted' and new.status in ('approved','rejected')
       and new.decided_by=auth.uid() and new.decided_at is not null
       and length(btrim(coalesce(new.decision_reason,'')))>=8 then
      return new;
    end if;
    if old.status='approved' and new.status='applied'
       and new.decided_by=old.decided_by and new.decided_at=old.decided_at
       and new.decision_reason=old.decision_reason and new.applied_at is not null then
      return new;
    end if;
  end if;
  raise exception 'Re-baseline requests are immutable except through the decision action';
end;
$$;
create trigger milestone_rebaseline_request_mutation_guard
before insert or update or delete on public.project_milestone_rebaseline_requests
for each row execute function private.guard_milestone_rebaseline_request_mutation();

create or replace function private.guard_milestone_baseline_history_mutation()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  if tg_op='INSERT'
     and coalesce(current_setting('app.ppm_milestone_rebaseline_decision',true),'')='on'
     and coalesce(current_setting('app.ppm_milestone_rebaseline',true),'')='on'
     and new.applied_by=auth.uid() then
    return new;
  end if;
  raise exception 'Milestone baseline history is append-only and written only by the approved re-baseline action';
end;
$$;
create trigger milestone_baseline_history_immutable_guard
before insert or update or delete on public.project_milestone_baseline_history
for each row execute function private.guard_milestone_baseline_history_mutation();

create or replace function private.request_milestone_rebaseline(
  p_milestone_id uuid,p_proposed_start_date date,p_proposed_due_date date,p_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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

  if coalesce(p_proposed_start_date,v_milestone.baseline_start_date) is not null
     and coalesce(p_proposed_due_date,v_milestone.baseline_due_date) is not null
     and coalesce(p_proposed_start_date,v_milestone.baseline_start_date)
         > coalesce(p_proposed_due_date,v_milestone.baseline_due_date) then
    raise exception 'Proposed baseline start date cannot be after the proposed due date';
  end if;

  v_reference:='RBL-'||upper(substr(replace(v_id::text,'-',''),1,8));
  perform set_config('app.ppm_milestone_rebaseline_request','on',true);
  insert into public.project_milestone_rebaseline_requests(
    id,project_id,milestone_id,request_reference,reason,proposed_start_date,proposed_due_date,
    requested_baseline_start_date,requested_baseline_due_date,status,requested_by,requested_at
  ) values (
    v_id,v_milestone.project_id,v_milestone.id,v_reference,btrim(p_reason),
    p_proposed_start_date,p_proposed_due_date,v_milestone.baseline_start_date,
    v_milestone.baseline_due_date,'submitted',v_uid,now()
  );
  return jsonb_build_object('request_id',v_id,'request_reference',v_reference,'status','submitted');
end;
$$;

create or replace function private.decide_milestone_rebaseline(
  p_request_id uuid,p_decision text,p_decision_reason text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  if v_milestone.baseline_start_date is distinct from v_request.requested_baseline_start_date
     or v_milestone.baseline_due_date is distinct from v_request.requested_baseline_due_date then
    raise exception 'The milestone baseline changed after this request was submitted; create a new request using the current baseline';
  end if;

  update public.project_milestone_rebaseline_requests
  set status='approved',decided_by=v_uid,decided_at=now(),decision_reason=btrim(p_decision_reason)
  where id=v_request.id;

  v_new_start:=coalesce(v_request.proposed_start_date,v_milestone.baseline_start_date);
  v_new_due:=coalesce(v_request.proposed_due_date,v_milestone.baseline_due_date);
  perform set_config('app.ppm_milestone_rebaseline','on',true);
  perform set_config('app.ppm_milestone_rebaseline_request_id',v_request.id::text,true);
  update public.project_milestones
  set baseline_start_date=v_new_start,baseline_due_date=v_new_due,updated_at=now()
  where id=v_milestone.id;

  insert into public.project_milestone_baseline_history(
    project_id,milestone_id,rebaseline_request_id,previous_start_date,previous_due_date,
    new_start_date,new_due_date,applied_by,applied_at,reason
  ) values (
    v_request.project_id,v_request.milestone_id,v_request.id,
    v_milestone.baseline_start_date,v_milestone.baseline_due_date,
    v_new_start,v_new_due,v_uid,now(),v_request.reason||' | Approval: '||btrim(p_decision_reason)
  );

  update public.project_milestone_rebaseline_requests
  set status='applied',applied_at=now()
  where id=v_request.id;

  return jsonb_build_object('request_id',v_request.id,'status','applied','decided_by',v_uid,
    'new_start_date',v_new_start,'new_due_date',v_new_due);
end;
$$;

create or replace function public.request_milestone_rebaseline(
  p_milestone_id uuid,p_proposed_start_date date,p_proposed_due_date date,p_reason text
)
returns jsonb language sql security invoker set search_path=''
as $$ select private.request_milestone_rebaseline(p_milestone_id,p_proposed_start_date,p_proposed_due_date,p_reason); $$;

create or replace function public.decide_milestone_rebaseline(
  p_request_id uuid,p_decision text,p_decision_reason text
)
returns jsonb language sql security invoker set search_path=''
as $$ select private.decide_milestone_rebaseline(p_request_id,p_decision,p_decision_reason); $$;

revoke all on function public.request_milestone_rebaseline(uuid,date,date,text) from public,anon;
revoke all on function public.decide_milestone_rebaseline(uuid,text,text) from public,anon;
grant execute on function public.request_milestone_rebaseline(uuid,date,date,text) to authenticated;
grant execute on function public.decide_milestone_rebaseline(uuid,text,text) to authenticated;
revoke all on function private.request_milestone_rebaseline(uuid,date,date,text) from public,anon;
revoke all on function private.decide_milestone_rebaseline(uuid,text,text) from public,anon;
grant execute on function private.request_milestone_rebaseline(uuid,date,date,text) to authenticated;
grant execute on function private.decide_milestone_rebaseline(uuid,text,text) to authenticated;

revoke insert,update,delete on public.project_milestone_rebaseline_requests from anon,authenticated;
grant select on public.project_milestone_rebaseline_requests to authenticated;
revoke insert,update,delete on public.project_milestone_baseline_history from anon,authenticated;
grant select on public.project_milestone_baseline_history to authenticated;

create trigger milestone_rebaseline_request_audit
after insert or update on public.project_milestone_rebaseline_requests
for each row execute function private.audit_project_operational_change();
create trigger milestone_baseline_history_audit
after insert on public.project_milestone_baseline_history
for each row execute function private.audit_project_operational_change();

create or replace function private.notify_milestone_rebaseline_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare v_milestone public.project_milestones%rowtype;
begin
  select m.* into v_milestone from public.project_milestones m where m.id=new.milestone_id;
  if tg_op='INSERT' then
    perform private.emit_ppm_notification('milestones','milestone_rebaseline_submitted',new.project_id,
      'project_milestone_rebaseline_requests',new.id,'submitted',
      'Milestone re-baseline requested',v_milestone.name||' has a re-baseline request',
      '/projects/'||new.project_id::text||'/milestones/'||new.milestone_id::text,
      array[]::uuid[],auth.uid());
  elsif new.status='applied' and old.status<>'applied' then
    perform private.emit_ppm_notification('milestones','milestone_rebaseline_approved',new.project_id,
      'project_milestone_rebaseline_requests',new.id,'applied',
      'Milestone re-baseline approved',v_milestone.name||' baseline was re-baselined',
      '/projects/'||new.project_id::text||'/milestones/'||new.milestone_id::text,
      array[new.requested_by],auth.uid());
  elsif new.status='rejected' and old.status<>'rejected' then
    perform private.emit_ppm_notification('milestones','milestone_rebaseline_rejected',new.project_id,
      'project_milestone_rebaseline_requests',new.id,'rejected',
      'Milestone re-baseline rejected',v_milestone.name||' re-baseline request was rejected',
      '/projects/'||new.project_id::text||'/milestones/'||new.milestone_id::text,
      array[new.requested_by],auth.uid());
  end if;
  return new;
end;
$$;
create trigger milestone_rebaseline_notifications
after insert or update on public.project_milestone_rebaseline_requests
for each row execute function private.notify_milestone_rebaseline_event();
