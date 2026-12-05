revoke select on public.reporting_cycles from public,anon,authenticated;
revoke select(closure_configuration_links) on public.reporting_cycles from public,anon,authenticated;
grant select(id,cycle_code,period_start,period_end,cutoff_at,as_of_date,timezone,status,created_by,created_at,updated_at,closed_at,closure_snapshot) on public.reporting_cycles to authenticated;
