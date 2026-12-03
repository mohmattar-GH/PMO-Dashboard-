alter table public.project_weekly_updates add column workflow_reason text;
alter table public.project_management_decisions add column workflow_reason text;
create function private.guard_governance_record() returns trigger language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); admin boolean; pm boolean; ignored text[]; reason text;
begin
 if actor is null or not exists(select 1 from public.user_profiles u where u.user_id=actor and u.is_active) then raise exception 'Active application profile required';end if;
 select exists(select 1 from public.user_global_role_assignments r where r.user_id=actor and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())) into admin;
 select exists(select 1 from public.projects p join public.project_memberships m on m.project_id=p.id and m.user_id=p.project_manager_id where p.id=new.project_id and p.project_manager_id=actor and m.project_role='project_manager' and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())) into pm;
 if not(admin or pm) then raise exception 'Assigned Project Manager or platform administrator required';end if;
 if tg_table_name='project_weekly_updates' then
   if tg_op='INSERT' then
     if new.status<>'draft' or new.submitted_by is not null or new.submitted_at is not null or new.reviewed_by is not null or new.reviewed_at is not null or new.workflow_reason is not null then raise exception 'Weekly updates must begin as drafts';end if;
     new.created_by:=actor;new.created_at:=now();return new;
   end if;
   if (new.id,new.project_id,new.created_by,new.created_at) is distinct from (old.id,old.project_id,old.created_by,old.created_at) then raise exception 'Record identity is immutable';end if;
   if (new.submitted_by,new.submitted_at,new.reviewed_by,new.reviewed_at) is distinct from (old.submitted_by,old.submitted_at,old.reviewed_by,old.reviewed_at) then raise exception 'Workflow actor and timestamp are server managed';end if;
   if new.status=old.status then
     if old.status not in ('draft','returned') then raise exception 'Submitted and reviewed weekly updates are locked';end if;
     if new.workflow_reason is distinct from old.workflow_reason then raise exception 'Workflow reason requires a transition';end if;
     if old.status='returned' and (new.week_start,new.week_end) is distinct from (old.week_start,old.week_end) then raise exception 'Returned reporting period is immutable';end if;
     return new;
   end if;
   ignored:=array['status','workflow_reason','updated_at'];
   if (to_jsonb(new)-ignored) is distinct from (to_jsonb(old)-ignored) then raise exception 'Save content separately before a workflow transition';end if;
   if new.status='submitted' and old.status in ('draft','returned') then
     if not pm then raise exception 'Assigned Project Manager must submit the weekly update';end if;
     new.submitted_by:=actor;new.submitted_at:=now();new.reviewed_by:=null;new.reviewed_at:=null;
   elsif old.status='submitted' and new.status in ('reviewed','returned') then
     if not admin or old.submitted_by=actor then raise exception 'Independent platform administrator review required';end if;
     new.reviewed_by:=actor;new.reviewed_at:=now();
   else raise exception 'Invalid weekly update transition';end if;
 else
   if new.owner_user_id is not null and (tg_op='INSERT' or new.owner_user_id is distinct from old.owner_user_id) and not exists(select 1 from public.user_profiles u join public.project_memberships m on m.user_id=u.user_id where u.user_id=new.owner_user_id and u.is_active and m.project_id=new.project_id and m.status='active' and m.effective_from<=now() and (m.effective_to is null or m.effective_to>now())) then raise exception 'Decision owner must be an active project member';end if;
   if tg_op='INSERT' then
     if new.status<>'open' or new.decision_text is not null or new.decided_by is not null or new.decided_at is not null or new.workflow_reason is not null then raise exception 'Decisions must begin as open requests';end if;
     new.requested_by:=actor;new.created_by:=actor;new.created_at:=now();return new;
   end if;
   if (new.id,new.project_id,new.created_by,new.created_at,new.requested_by) is distinct from (old.id,old.project_id,old.created_by,old.created_at,old.requested_by) then raise exception 'Record identity is immutable';end if;
   if (new.decided_by,new.decided_at) is distinct from (old.decided_by,old.decided_at) then raise exception 'Decision actor and timestamp are server managed';end if;
   if new.status=old.status then
     if old.status<>'open' then raise exception 'Management request is locked outside open status';end if;
     if (new.decision_text,new.workflow_reason) is distinct from (old.decision_text,old.workflow_reason) then raise exception 'Decision outcome requires a transition';end if;
     return new;
   end if;
   ignored:=array['status','workflow_reason','decision_text','updated_at'];
   if (to_jsonb(new)-ignored) is distinct from (to_jsonb(old)-ignored) then raise exception 'Save content separately before a workflow transition';end if;
   if new.status='in_review' and old.status in ('open','deferred') then
     if new.decision_text is distinct from old.decision_text then raise exception 'Outcome may change only when deciding';end if;
   elsif old.status='in_review' and new.status in ('decided','deferred') then
     if not admin or old.requested_by=actor then raise exception 'Independent platform administrator disposition required';end if;
     if new.status='decided' then
       if new.decision_text is null or length(btrim(new.decision_text)) not between 8 and 4000 then raise exception 'Decision outcome must be 8-4000 characters';end if;
       new.decided_by:=actor;new.decided_at:=now();
     elsif new.decision_text is distinct from old.decision_text then raise exception 'Deferral reason belongs in workflow reason';end if;
   elsif old.status='decided' and new.status='closed' then
     if new.decision_text is distinct from old.decision_text then raise exception 'Recorded decision is immutable';end if;
   else raise exception 'Invalid management decision transition';end if;
 end if;
 reason:=btrim(new.workflow_reason);
 if reason is null or length(reason) not between 8 and 1000 then raise exception 'Workflow reason must be 8-1000 characters';end if;
 new.workflow_reason:=reason;return new;
end; $$;
revoke all on function private.guard_governance_record() from public,anon,authenticated;
create trigger governance_weekly_guard before insert or update on public.project_weekly_updates for each row execute function private.guard_governance_record();
create trigger governance_decision_guard before insert or update on public.project_management_decisions for each row execute function private.guard_governance_record();
create function public.transition_governance_record(p_module text,p_id uuid,p_expected_updated_at timestamptz,p_status text,p_reason text,p_decision_text text default null) returns uuid language plpgsql security invoker set search_path='' as $$
declare result uuid;
begin
 if p_expected_updated_at is null then raise exception 'Expected record version required';end if;
 if p_module='weekly_update' then
 update public.project_weekly_updates set status=p_status,workflow_reason=p_reason where id=p_id and updated_at=p_expected_updated_at and status<>p_status returning id into result;
 elsif p_module='management_decision' then
 update public.project_management_decisions set status=p_status,workflow_reason=p_reason,decision_text=case when p_status='decided' then p_decision_text else decision_text end where id=p_id and updated_at=p_expected_updated_at and status<>p_status returning id into result;
 else raise exception 'Unsupported governance module';end if;
 if result is null then raise exception 'Record changed, unavailable or action not permitted';end if;return result;
end; $$;
revoke all on function public.transition_governance_record(text,uuid,timestamptz,text,text,text) from public,anon;
grant execute on function public.transition_governance_record(text,uuid,timestamptz,text,text,text) to authenticated;
