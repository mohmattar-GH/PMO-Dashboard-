-- Narrow privileged functions in private schema; browser uses invoker wrappers.
create function private.require_ppm_administrator() returns uuid language plpgsql stable security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not exists(select 1 from public.user_profiles p join public.user_global_role_assignments r on r.user_id=p.user_id where p.user_id=u and p.is_active and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())) then raise exception 'Active platform administrator required';end if;
 return u;
end; $$;
revoke all on function private.require_ppm_administrator() from public,anon,authenticated;
create function private.manage_ppm_access(p_action text,p_payload jsonb,p_reason text) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid; target uuid; project uuid; rowid uuid; role_code_input text; expiry timestamptz; olddata jsonb; newdata jsonb; tbl text; owner_id uuid; lead_id uuid; old_owner uuid; target_active boolean; result jsonb; revoke_rows jsonb; 
begin
 -- Serialize access mutations; recheck actor after acquiring lock.
 perform pg_advisory_xact_lock(hashtextextended('ppm_access_administration',0));
 actor:=private.require_ppm_administrator();
 if jsonb_typeof(p_payload) is distinct from 'object' or p_reason is null or length(btrim(p_reason)) not between 8 and 1000 then raise exception 'Valid payload and reason (8-1000 characters) required';end if;
 target:=nullif(p_payload->>'user_id','')::uuid;project:=nullif(p_payload->>'project_id','')::uuid;rowid:=nullif(p_payload->>'assignment_id','')::uuid;role_code_input:=p_payload->>'role_code';expiry:=nullif(p_payload->>'effective_to','')::timestamptz;
 if p_action='onboard_profile' then
   if target is null or not exists(select 1 from auth.users u where u.id=target and u.email_confirmed_at is not null) then raise exception 'Existing confirmed Auth account required';end if;
   if nullif(btrim(p_payload->>'display_name'),'') is null then raise exception 'Display name required';end if;
   insert into public.user_profiles(user_id,display_name,job_title,is_active) values(target,btrim(p_payload->>'display_name'),nullif(btrim(p_payload->>'job_title'),''),true) returning to_jsonb(user_profiles) into newdata;
   tbl:='user_profiles';rowid:=target;
 elsif p_action in ('activate_profile','deactivate_profile','update_profile') then
   select to_jsonb(p),p.is_active into olddata,target_active from public.user_profiles p where p.user_id=target for update;
   if not found then raise exception 'Profile not found';end if;
   if p_action='deactivate_profile' then
     if target=actor then raise exception 'Cannot deactivate your own administrator account';end if;
     if exists(select 1 from public.projects p where p.project_manager_id=target or p.team_lead_id=target) then raise exception 'Transfer all Project Manager and Team Lead assignments first';end if;
     -- Revoke even future/expired active assignments, preserving their original reason and dates.
     with changed as (update public.user_global_role_assignments set status='revoked' where user_id=target and status='active' returning id,role_code)
     select coalesce(jsonb_agg(to_jsonb(changed)),'[]'::jsonb) into revoke_rows from changed;
     insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data) values(actor,'deactivate_revoke_global_roles','public','user_profiles',target,p_reason,revoke_rows);
     with changed as (update public.project_memberships set status='revoked' where user_id=target and status='active' returning id,project_id,project_role)
     select coalesce(jsonb_agg(to_jsonb(changed)),'[]'::jsonb) into revoke_rows from changed;
     insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,reason,after_data) values(actor,'deactivate_revoke_memberships','public','user_profiles',target,p_reason,revoke_rows);
     -- Revoke executive grants using the existing immutable revocation guard.
     update public.executive_financial_access_grants set revoked_at=now(),revoked_by=actor,revocation_reason=btrim(p_reason) where user_id=target and revoked_at is null;
     update public.user_profiles set is_active=false,updated_at=now() where user_id=target returning to_jsonb(user_profiles) into newdata;
   elsif p_action='activate_profile' then
     if not exists(select 1 from auth.users u where u.id=target and u.email_confirmed_at is not null) then raise exception 'Confirmed Auth account required';end if;
     update public.user_profiles set is_active=true,updated_at=now() where user_id=target returning to_jsonb(user_profiles) into newdata;
   else
     if nullif(btrim(p_payload->>'display_name'),'') is null then raise exception 'Display name required';end if;
     update public.user_profiles set display_name=btrim(p_payload->>'display_name'),job_title=nullif(btrim(p_payload->>'job_title'),''),updated_at=now() where user_id=target returning to_jsonb(user_profiles) into newdata;
   end if;
   tbl:='user_profiles';rowid:=target;
 elsif p_action in ('grant_global_role','grant_project_role') then
   if target is null or not exists(select 1 from public.user_profiles p where p.user_id=target and p.is_active) then raise exception 'Active recipient profile required';end if;
   if expiry is not null and expiry<=now() then raise exception 'Expiry must be in the future';end if;
   if p_action='grant_global_role' then
     if target=actor then raise exception 'Self-grant is prohibited';end if;
     if role_code_input not in ('platform_admin','executive_viewer','configuration_steward','configuration_approver','finance_admin') then raise exception 'Invalid global role';end if;
     if role_code_input='platform_admin' and expiry is not null then raise exception 'Platform administrator role may not expire; revoke explicitly';end if;
     update public.user_global_role_assignments set status='revoked' where user_id=target and role_code=role_code_input and status='active' and effective_to<=now();
     insert into public.user_global_role_assignments(user_id,role_code,assigned_by,reason,effective_to) values(target,role_code_input,actor,btrim(p_reason),expiry) returning id,to_jsonb(user_global_role_assignments) into rowid,newdata;
     tbl:='user_global_role_assignments';
   else
     if role_code_input not in ('finance','project_viewer') then raise exception 'Use ownership assignment for Project Manager or Team Lead';end if;
     if not exists(select 1 from public.projects p where p.id=project) then raise exception 'Project not found';end if;
     update public.project_memberships set status='revoked' where user_id=target and project_id=project and project_role=role_code_input and status='active' and effective_to<=now();
     insert into public.project_memberships(project_id,user_id,project_role,assigned_by,reason,effective_to) values(project,target,role_code_input,actor,btrim(p_reason),expiry) returning id,to_jsonb(project_memberships) into rowid,newdata;
     tbl:='project_memberships';
   end if;
 elsif p_action='revoke_global_role' then
   select to_jsonb(r),r.user_id,r.role_code into olddata,target,role_code_input from public.user_global_role_assignments r where r.id=rowid and r.status='active' for update;
   if not found then raise exception 'Active assignment not found';end if;
   if target=actor then raise exception 'Cannot revoke your own global role';end if;
   update public.user_global_role_assignments set status='revoked' where id=rowid returning to_jsonb(user_global_role_assignments) into newdata;
   tbl:='user_global_role_assignments';
 elsif p_action='revoke_project_role' then
   select to_jsonb(m),m.user_id,m.project_id,m.project_role into olddata,target,project,role_code_input from public.project_memberships m where m.id=rowid and m.status='active' for update;
   if not found then raise exception 'Active assignment not found';end if;
   if exists(select 1 from public.projects p where p.id=project and ((p.project_manager_id=target and role_code_input='project_manager') or (p.team_lead_id=target and role_code_input='team_lead'))) then raise exception 'Transfer project ownership or lead assignment first';end if;
   update public.project_memberships set status='revoked' where id=rowid returning to_jsonb(project_memberships) into newdata;
   tbl:='project_memberships';
 elsif p_action in ('transfer_pm','assign_team_lead') then
   if p_action='transfer_pm' and target is null then raise exception 'Project Manager is mandatory';end if;
   if target is not null and not exists(select 1 from public.user_profiles p where p.user_id=target and p.is_active) then raise exception 'Active recipient profile required';end if;
   select to_jsonb(p),p.project_manager_id,p.team_lead_id into olddata,owner_id,lead_id from public.projects p where p.id=project for update;
   if not found then raise exception 'Project not found';end if;
   role_code_input:=case p_action when 'transfer_pm' then 'project_manager' else 'team_lead' end;
   old_owner:=case p_action when 'transfer_pm' then owner_id else lead_id end;
   if old_owner is not distinct from target then raise exception 'Assignment is unchanged';end if;
   with changed as (update public.project_memberships set status='revoked' where project_id=project and user_id=old_owner and project_role=role_code_input and status='active' returning id,user_id,project_role)
   select coalesce(jsonb_agg(to_jsonb(changed)),'[]'::jsonb) into revoke_rows from changed;
   if target is not null then
     update public.project_memberships set status='revoked' where project_id=project and user_id=target and project_role=role_code_input and status='active';
     insert into public.project_memberships(project_id,user_id,project_role,assigned_by,reason) values(project,target,role_code_input,actor,btrim(p_reason));
   end if;
   if p_action='transfer_pm' then update public.projects set project_manager_id=target,updated_at=now() where id=project returning to_jsonb(projects) into newdata;
   else update public.projects set team_lead_id=target,updated_at=now() where id=project returning to_jsonb(projects) into newdata;end if;
   tbl:='projects';rowid:=project;
   insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,project_id,reason,after_data) values(actor,'ownership_memberships_replaced','public','projects',project,project,btrim(p_reason),jsonb_build_object('revoked',revoke_rows,'new_owner',target,'role',role_code_input));
 else raise exception 'Unsupported administration action';end if;
 insert into private.security_audit_events(actor_user_id,action,entity_schema,entity_table,entity_id,project_id,reason,before_data,after_data) values(actor,p_action,'public',tbl,rowid,project,btrim(p_reason),olddata,newdata);
 return jsonb_build_object('action',p_action,'id',rowid,'record',newdata);
end; $$;
revoke all on function private.manage_ppm_access(text,jsonb,text) from public,anon;
grant execute on function private.manage_ppm_access(text,jsonb,text) to authenticated;
create function public.manage_ppm_access(p_action text,p_payload jsonb,p_reason text) returns jsonb language sql security invoker set search_path='' as $$ select private.manage_ppm_access(p_action,p_payload,p_reason); $$;
revoke all on function public.manage_ppm_access(text,jsonb,text) from public,anon;
grant execute on function public.manage_ppm_access(text,jsonb,text) to authenticated;

create function private.ppm_admin_directory(p_user_id uuid,p_project_id uuid,p_offset integer,p_limit integer) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare result jsonb;
begin
 perform private.require_ppm_administrator();
 if p_offset<0 or p_limit not between 1 and 100 then raise exception 'Invalid pagination';end if;
 select jsonb_build_object(
 'users',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select u.id user_id,u.email,u.email_confirmed_at,p.display_name,p.job_title,p.is_active from auth.users u left join public.user_profiles p on p.user_id=u.id where p_user_id is null or u.id=p_user_id order by u.id offset p_offset limit p_limit)x),
 'user_count',(select count(*) from auth.users u where p_user_id is null or u.id=p_user_id),
 'global_roles',(select coalesce(jsonb_agg(to_jsonb(r)),'[]') from (select * from public.user_global_role_assignments where user_id=p_user_id order by created_at desc,id limit 1000)r),
 'project_roles',(select coalesce(jsonb_agg(to_jsonb(m)),'[]') from (select * from public.project_memberships where user_id=p_user_id and (p_project_id is null or project_id=p_project_id) order by created_at desc,id limit 1000)m),
 'project',(select to_jsonb(x) from (select id,project_code,name,project_manager_id,team_lead_id from public.projects where id=p_project_id)x),
 'audit',(select coalesce(jsonb_agg(to_jsonb(x)),'[]') from (select id,actor_user_id,action,entity_table,entity_id,project_id,reason,created_at from private.security_audit_events where action in ('onboard_profile','activate_profile','deactivate_profile','update_profile','grant_global_role','grant_project_role','revoke_global_role','revoke_project_role','transfer_pm','assign_team_lead','deactivate_revoke_global_roles','deactivate_revoke_memberships','ownership_memberships_replaced') order by created_at desc,id limit 100)x)
 ) into result;
 return result;
end; $$;
revoke all on function private.ppm_admin_directory(uuid,uuid,integer,integer) from public,anon;
grant execute on function private.ppm_admin_directory(uuid,uuid,integer,integer) to authenticated;
create function public.ppm_admin_directory(p_user_id uuid default null,p_project_id uuid default null,p_offset integer default 0,p_limit integer default 25) returns jsonb language sql stable security invoker set search_path='' as $$select private.ppm_admin_directory(p_user_id,p_project_id,p_offset,p_limit);$$;
revoke all on function public.ppm_admin_directory(uuid,uuid,integer,integer) from public,anon;
grant execute on function public.ppm_admin_directory(uuid,uuid,integer,integer) to authenticated;

-- Deactivation blocks operational table access even if a JWT is still valid.
create function private.ppm_active_profile() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.user_profiles where user_id=auth.uid() and is_active);$$;
revoke all on function private.ppm_active_profile() from public,anon;
grant execute on function private.ppm_active_profile() to authenticated;
do $guard$
declare t record;
begin
 for t in select distinct schemaname,tablename from pg_policies where schemaname='public' and 'authenticated'=any(roles) and tablename not in ('user_profiles','user_global_role_assignments','project_memberships','app_role_definitions') loop
 execute format('create policy ppm_active_profile_required on %I.%I as restrictive for all to authenticated using ((select private.ppm_active_profile())) with check ((select private.ppm_active_profile()))',t.schemaname,t.tablename);
 end loop;
end $guard$;
