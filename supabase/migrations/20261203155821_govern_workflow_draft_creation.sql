-- Protect workflow scope, initial status and published child identity.
create function private.require_workflow_admin() returns void language plpgsql stable set search_path='' as $$
begin
 if auth.uid() is null or not exists(select 1 from public.user_profiles u join public.user_global_role_assignments r on r.user_id=u.user_id where u.user_id=auth.uid() and u.is_active and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())) then raise exception 'Active platform administrator required';end if;
end; $$;
revoke all on function private.require_workflow_admin() from public,anon;
grant execute on function private.require_workflow_admin() to authenticated;
create function private.guard_workflow_template_identity() returns trigger language plpgsql set search_path='' as $$
begin
 perform private.require_workflow_admin();
 if tg_op='INSERT' then new.created_by:=auth.uid();new.created_at:=now();else
 if (new.id,new.module_code,new.project_id,new.is_global,new.created_by,new.created_at) is distinct from (old.id,old.module_code,old.project_id,old.is_global,old.created_by,old.created_at) then raise exception 'Workflow template identity and scope are immutable';end if;
 end if;
 new.updated_at:=now();return new;
end; $$;
create trigger ppm_workflow_template_identity_guard before insert or update on public.ppm_workflow_templates for each row execute function private.guard_workflow_template_identity();
create function private.guard_workflow_version_insert() returns trigger language plpgsql set search_path='' as $$
begin
 perform private.require_workflow_admin();
 if new.status<>'draft' or new.published_by is not null or new.published_at is not null then raise exception 'Workflow version must begin as an unpublished draft';end if;
 new.created_by:=auth.uid();new.created_at:=now();return new;
end; $$;
create trigger ppm_workflow_version_insert_guard before insert on public.ppm_workflow_template_versions for each row execute function private.guard_workflow_version_insert();
create or replace function private.guard_ppm_workflow_child_mutation() returns trigger language plpgsql set search_path='' as $$
declare v_id uuid; v_status text;
begin
 perform private.require_workflow_admin();
 if tg_op='UPDATE' and (new.id,new.workflow_version_id,new.created_at) is distinct from (old.id,old.workflow_version_id,old.created_at) then raise exception 'Workflow child identity and version are immutable';end if;
 v_id:=case when tg_op='DELETE' then old.workflow_version_id else new.workflow_version_id end;
 select status into v_status from public.ppm_workflow_template_versions where id=v_id for update;
 if not found then raise exception 'Workflow version not found';end if;
 if v_status<>'draft' then raise exception 'Published workflow definitions are immutable; create a new version';end if;
 if tg_op='DELETE' then return old;end if;
 return new;
end; $$;
revoke all on function private.guard_workflow_template_identity(),private.guard_workflow_version_insert(),private.guard_ppm_workflow_child_mutation() from public,anon,authenticated;
-- Atomic draft creation; all writes remain subject to admin RLS and constraints.
create function public.create_ppm_workflow_draft(p_template_id uuid,p_module_code text,p_template_name text,p_project_id uuid,p_stages jsonb,p_transitions jsonb,p_dimensions jsonb,p_effective_from timestamptz default null,p_effective_to timestamptz default null)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare t uuid; v uuid; ver integer; x jsonb; f uuid; dest uuid;
begin
 perform private.require_workflow_admin();
 if jsonb_typeof(p_stages) is distinct from 'array' or jsonb_typeof(p_transitions) is distinct from 'array' or jsonb_typeof(p_dimensions) is distinct from 'array' then raise exception 'Stages, transitions and dimensions must be arrays';end if;
 if jsonb_array_length(p_stages) not between 1 and 50 or jsonb_array_length(p_transitions)>200 or jsonb_array_length(p_dimensions)>100 then raise exception 'Workflow definition exceeds supported limits';end if;
 if p_template_id is null then
   if p_module_code not in ('change_request','deliverable','milestone_rebaseline') or nullif(btrim(p_template_name),'') is null then raise exception 'Valid module and template name required';end if;
   insert into public.ppm_workflow_templates(module_code,template_name,project_id,is_global,created_by) values(p_module_code,btrim(p_template_name),p_project_id,p_project_id is null,auth.uid()) returning id into t;
 else
   select id into t from public.ppm_workflow_templates where id=p_template_id and is_active for update;
   if not found then raise exception 'Active template not found';end if;
 end if;
 select coalesce(max(version_no),0)+1 into ver from public.ppm_workflow_template_versions where template_id=t;
 insert into public.ppm_workflow_template_versions(template_id,version_no,created_by,effective_from,effective_to) values(t,ver,auth.uid(),p_effective_from,p_effective_to) returning id into v;
 for x in select value from jsonb_array_elements(p_stages) loop
   if nullif(btrim(x->>'stage_code'),'') is null or nullif(btrim(x->>'stage_name'),'') is null then raise exception 'Stage code and name required';end if;
   if exists(select 1 from jsonb_array_elements_text(coalesce(x->'required_role_codes','[]'::jsonb)) r(s) where s is null or s not in ('project_manager','finance','team_lead','project_viewer','platform_admin','executive_viewer','configuration_steward','configuration_approver','finance_admin')) then raise exception 'Unsupported stage role';end if;
   insert into public.ppm_workflow_stages(workflow_version_id,stage_code,stage_name,sequence_no,required_role_codes,required_fields,sla_hours,is_terminal,approval_mode,decision_outcome)
   values(v,btrim(x->>'stage_code'),btrim(x->>'stage_name'),(x->>'sequence_no')::int,array(select jsonb_array_elements_text(coalesce(x->'required_role_codes','[]'::jsonb))),array(select jsonb_array_elements_text(coalesce(x->'required_fields','[]'::jsonb))),nullif(x->>'sla_hours','')::int,coalesce((x->>'is_terminal')::boolean,false),coalesce(x->>'approval_mode','parallel'),nullif(x->>'decision_outcome',''));
 end loop;
 for x in select value from jsonb_array_elements(p_transitions) loop
   select id into f from public.ppm_workflow_stages where workflow_version_id=v and stage_code=x->>'from_stage';
   select id into dest from public.ppm_workflow_stages where workflow_version_id=v and stage_code=x->>'to_stage';
   if f is null or dest is null or nullif(btrim(x->>'action_code'),'') is null or nullif(btrim(x->>'action_label'),'') is null then raise exception 'Transition requires valid stages, code and label';end if;
   if exists(select 1 from jsonb_array_elements_text(coalesce(x->'allowed_role_codes','[]'::jsonb)) r(s) where s is null or s not in ('project_manager','finance','team_lead','project_viewer','platform_admin','executive_viewer','configuration_steward','configuration_approver','finance_admin')) then raise exception 'Unsupported transition role';end if;
   insert into public.ppm_workflow_transitions(workflow_version_id,from_stage_id,to_stage_id,action_code,action_label,allowed_role_codes,requires_comment,prevents_self_approval)
   values(v,f,dest,btrim(x->>'action_code'),btrim(x->>'action_label'),array(select jsonb_array_elements_text(coalesce(x->'allowed_role_codes','[]'::jsonb))),coalesce((x->>'requires_comment')::boolean,true),coalesce((x->>'prevents_self_approval')::boolean,true));
 end loop;
 for x in select value from jsonb_array_elements(p_dimensions) loop
   if nullif(btrim(x->>'dimension_code'),'') is null or nullif(btrim(x->>'dimension_label'),'') is null then raise exception 'Impact dimension code and label required';end if;
   insert into public.ppm_workflow_impact_dimensions(workflow_version_id,dimension_code,dimension_label,is_required,sequence_no) values(v,btrim(x->>'dimension_code'),btrim(x->>'dimension_label'),coalesce((x->>'is_required')::boolean,true),(x->>'sequence_no')::int);
 end loop;
 return jsonb_build_object('template_id',t,'workflow_version_id',v,'version_no',ver,'status','draft');
end; $$;
revoke all on function public.create_ppm_workflow_draft(uuid,text,text,uuid,jsonb,jsonb,jsonb,timestamptz,timestamptz) from public,anon;
grant execute on function public.create_ppm_workflow_draft(uuid,text,text,uuid,jsonb,jsonb,jsonb,timestamptz,timestamptz) to authenticated;
