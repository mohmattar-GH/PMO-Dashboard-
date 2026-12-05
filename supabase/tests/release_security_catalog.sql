-- Non-mutating release privilege and RLS invariant checks.
do $security$
begin
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p') and not c.relrowsecurity) then raise exception 'Public table without RLS';end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind in ('r','p','v') and (has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE') or has_any_column_privilege('anon',c.oid,'SELECT,INSERT,UPDATE'))) then raise exception 'Anonymous operational relation privilege';end if;
 if exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='public' and c.relkind='v' and has_table_privilege('authenticated',c.oid,'SELECT') and not coalesce(c.reloptions,array[]::text[]) @> array['security_invoker=true']) then raise exception 'Non-invoker authenticated view';end if;
 if exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.prosecdef and (has_function_privilege('anon',p.oid,'EXECUTE') or has_function_privilege('authenticated',p.oid,'EXECUTE'))) then raise exception 'Exposed privileged public function';end if;
 if not exists(select 1 from storage.buckets where id='project-documents' and not public) then raise exception 'Document bucket must remain private';end if;
 if exists(select 1 from pg_policies p where p.schemaname='public' and 'authenticated'=any(p.roles) and p.tablename not in ('user_profiles','user_global_role_assignments','project_memberships','app_role_definitions') and not exists(select 1 from pg_policies a where a.schemaname=p.schemaname and a.tablename=p.tablename and a.policyname='ppm_active_profile_required' and a.permissive='RESTRICTIVE')) then raise exception 'Operational table missing active profile restriction';end if;
 if has_table_privilege('authenticated','public.project_change_request_approvals','INSERT,UPDATE,DELETE') or has_any_column_privilege('authenticated','public.project_change_request_approvals','INSERT,UPDATE') then raise exception 'Direct approval mutation privilege';end if;
end $security$;
select '7 security catalog checks passed' result;
