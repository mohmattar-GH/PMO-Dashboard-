-- Preserve existing checked implementation and RPC signature; expose invoker wrappers.
alter function public.assign_project_lifecycle(uuid,uuid,uuid,text,timestamptz,date,date) set schema private;
alter function public.transition_project_phase(uuid,uuid,timestamptz,date,date,date,numeric,text) set schema private;
create function public.assign_project_lifecycle(p_project_id uuid,p_version_id uuid,p_initial_phase_id uuid,p_assignment_reason text,p_entered_at timestamptz default now(),p_planned_start_date date default null,p_forecast_completion_date date default null)
returns uuid language sql security invoker set search_path='' as $$
select private.assign_project_lifecycle(p_project_id,p_version_id,p_initial_phase_id,p_assignment_reason,p_entered_at,p_planned_start_date,p_forecast_completion_date);
$$;
create function public.transition_project_phase(p_project_id uuid,p_to_phase_id uuid default null,p_transition_at timestamptz default now(),p_planned_start_date date default null,p_forecast_completion_date date default null,p_actual_completion_date date default null,p_progress_percent numeric default null,p_reason text default null)
returns uuid language sql security invoker set search_path='' as $$
select private.transition_project_phase(p_project_id,p_to_phase_id,p_transition_at,p_planned_start_date,p_forecast_completion_date,p_actual_completion_date,p_progress_percent,p_reason);
$$;
revoke all on function public.assign_project_lifecycle(uuid,uuid,uuid,text,timestamptz,date,date) from public,anon;
revoke all on function public.transition_project_phase(uuid,uuid,timestamptz,date,date,date,numeric,text) from public,anon;
grant execute on function public.assign_project_lifecycle(uuid,uuid,uuid,text,timestamptz,date,date) to authenticated;
grant execute on function public.transition_project_phase(uuid,uuid,timestamptz,date,date,date,numeric,text) to authenticated;
revoke all on function private.assign_project_lifecycle(uuid,uuid,uuid,text,timestamptz,date,date) from public,anon;
revoke all on function private.transition_project_phase(uuid,uuid,timestamptz,date,date,date,numeric,text) from public,anon;
