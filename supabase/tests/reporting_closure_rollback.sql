-- Rollback-only checks of the reporting closure boundary in an otherwise empty environment.
do $test$
declare a uuid:=gen_random_uuid(); c uuid; v uuid; j jsonb; checks int:=0; result text;
begin
begin
 if exists(select 1 from public.reporting_configuration_versions where status='published') then raise exception 'Use an isolated empty reporting configuration environment';end if;
 insert into auth.users(id,email,email_confirmed_at) values(a,'ppm-validation-'||a||'@example.invalid',now());
 insert into public.user_profiles(user_id,is_active) values(a,true);
 insert into public.user_global_role_assignments(user_id,role_code,reason) values(a,'platform_admin','Rollback validation');
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 execute 'set local role service_role';
 j:=public.create_reporting_cycle(a,'TEST-'||a,current_date-6,current_date,now()-interval '1 minute',current_date,'UTC','Rollback closure test');
 c:=(j->>'reporting_cycle_id')::uuid;
 j:=public.manage_reporting_configuration(a,'create_draft',jsonb_build_object('scope_type','global','configuration_code','TEST-'||a,'name','Rollback configuration','effective_from',now()-interval '1 day'),'Rollback configuration');
 v:=(j->'version'->>'id')::uuid;
 perform public.manage_reporting_configuration(a,'save_draft_rules',jsonb_build_object('configuration_version_id',v,'dimensions','[{"dimension_code":"test","name":"Test dimension","weight":1}]'::jsonb),'Rollback save rules');
 perform public.manage_reporting_configuration(a,'submit',jsonb_build_object('configuration_version_id',v),'Rollback submission');
 perform public.manage_reporting_configuration(a,'approve',jsonb_build_object('configuration_version_id',v),'Rollback approval');
 perform public.manage_reporting_configuration(a,'publish',jsonb_build_object('configuration_version_id',v),'Rollback publication');
 perform public.close_reporting_cycle(a,c,'Rollback closure reason');
 if not exists(select 1 from public.reporting_cycles where id=c and status='closed' and closure_snapshot is not null and closure_configuration_links='[]'::jsonb) then raise exception 'Uncommitted configuration must not enter closure boundary';end if;checks:=checks+1;
 begin update public.reporting_cycles set closure_configuration_links=jsonb_build_array(jsonb_build_object('configuration_version_id',v,'scope_type','global','scope_entity_id',null)) where id=c;raise exception 'Test failure: closure lineage altered';exception when others then if sqlerrm not like '%closure boundary is immutable%' then raise;end if;end;checks:=checks+1;
 begin update public.reporting_cycles set cutoff_at=cutoff_at-interval '1 day' where id=c;raise exception 'Test failure: cutoff altered';exception when others then if sqlerrm not like '%closure boundary is immutable%' then raise;end if;end;checks:=checks+1;
 begin perform public.build_weekly_portfolio_snapshot(c,a);raise exception 'Test failure: uncaptured configuration used';exception when others then if sqlerrm not like '%No published global reporting configuration%' then raise;end if;end;checks:=checks+1;
 if exists(select 1 from public.portfolio_snapshots where reporting_cycle_id=c) then raise exception 'Failed build left a partial snapshot';end if;checks:=checks+1;
 execute 'reset role';
 if has_column_privilege('authenticated','public.reporting_cycles','closure_configuration_links','SELECT') then raise exception 'Internal closure links exposed by column grant';end if;checks:=checks+1;
 raise exception using errcode='PZ001',message='rollback fixtures';
exception when sqlstate 'PZ001' then result:=format('%s checks passed; all fixtures rolled back',checks);
end;
perform set_config('app.ppm_validation_result',result,true);
end $test$;
select current_setting('app.ppm_validation_result',true) result,(select count(*) from auth.users) persisted_users,(select count(*) from public.reporting_cycles) persisted_cycles,(select count(*) from public.reporting_configuration_versions) persisted_configuration_versions;
