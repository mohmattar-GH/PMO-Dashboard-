create function private.guard_dashboard_widget_widths() returns trigger language plpgsql set search_path='' as $$
begin
  if new.layout_config ? 'widget_widths' then
    if jsonb_typeof(new.layout_config->'widget_widths') is distinct from 'object' then raise exception 'Widget widths must be an object'; end if;
    if exists(select 1 from jsonb_each_text(new.layout_config->'widget_widths') w where w.key not in ('portfolio_summary','project_health','project_phase','project_register','data_quality') or w.value is null or w.value not in ('full','half')) then raise exception 'Unsupported dashboard widget width'; end if;
  end if;
  return new;
end; $$;
create trigger ppm_dashboard_layout_width_guard before insert or update on public.ppm_dashboard_layouts for each row execute function private.guard_dashboard_widget_widths();
revoke execute on function private.guard_dashboard_widget_widths() from public,anon,authenticated;
