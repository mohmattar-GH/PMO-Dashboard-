-- Run only in an isolated development/test project; synthetic fixtures always roll back.
do $test$
declare a uuid:=gen_random_uuid(); m uuid:=gen_random_uuid(); f uuid:=gen_random_uuid(); t uuid:=gen_random_uuid(); v uuid:=gen_random_uuid(); o uuid:=gen_random_uuid(); p uuid:=gen_random_uuid(); cr uuid; cr2 uuid; ver uuid; invalid_ver uuid; first_slot uuid; second_slot uuid; j jsonb; n int; checks int:=0; result text;
begin
begin
 insert into auth.users(id,email,email_confirmed_at) select u,'ppm-validation-'||u||'@example.invalid',now() from unnest(array[a,m,f,t,v,o]) u;
 insert into public.user_profiles(user_id,is_active) select u,true from unnest(array[a,m,f,t,v,o]) u;
 insert into public.user_global_role_assignments(user_id,role_code,reason) values(a,'platform_admin','Rollback validation');
 perform set_config('request.jwt.claim.sub',a::text,true);perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 insert into public.projects(id,project_code,name,project_manager_id,team_lead_id,currency_code,created_by,lifecycle_status,timezone) values(p,'TEST-'||p,'Staged SLA validation',m,t,'USD',a,'active','UTC');
 insert into public.project_memberships(project_id,user_id,project_role,reason,assigned_by) values(p,m,'project_manager','Rollback validation',a),(p,t,'team_lead','Rollback validation',a),(p,t,'finance','Rollback validation',a),(p,f,'finance','Rollback validation',a),(p,v,'project_viewer','Rollback validation',a);
 execute 'set local role authenticated';
 j:=public.create_ppm_workflow_draft(null,'change_request','Invalid executable definition',null,'[{"stage_code":"review","stage_name":"Review","sequence_no":1,"required_role_codes":["finance"]},{"stage_code":"terminal","stage_name":"Accepted","sequence_no":2,"is_terminal":true,"decision_outcome":"approved"}]','[{"from_stage":"review","to_stage":"terminal","action_code":"approve","action_label":"Approve","allowed_role_codes":["finance"]}]','[{"dimension_code":"scope","dimension_label":"Scope","sequence_no":1,"is_required":true}]');
 invalid_ver:=(j->>'workflow_version_id')::uuid;update public.ppm_workflow_template_versions set execution_mode='staged_review' where id=invalid_ver;
 begin perform public.publish_ppm_workflow_version(invalid_ver);raise exception 'Test failure invalid executable publication';exception when others then if sqlerrm not like '%Each review stage needs roles, positive SLA%' then raise;end if;end;checks:=checks+1;
 j:=public.create_ppm_workflow_draft(null,'change_request','Rollback staged definition',null,'[{"stage_code":"review","stage_name":"Review","sequence_no":1,"required_role_codes":["finance","team_lead"],"approval_mode":"sequential","sla_hours":24},{"stage_code":"terminal","stage_name":"Accepted","sequence_no":2,"is_terminal":true,"decision_outcome":"approved"}]','[{"from_stage":"review","to_stage":"terminal","action_code":"approve","action_label":"Approve","allowed_role_codes":["finance","team_lead"]}]','[{"dimension_code":"scope","dimension_label":"Scope","sequence_no":1,"is_required":true}]');
 ver:=(j->>'workflow_version_id')::uuid;update public.ppm_workflow_template_versions set execution_mode='staged_review' where id=ver;perform public.publish_ppm_workflow_version(ver);
 insert into public.project_change_requests(project_id,cr_reference,title,description,justification,assigned_to,workflow_version_id) values(p,'TEST-CR','Rollback CR','Description','Justification',m,ver) returning id into cr;
 insert into public.project_change_request_impacts(project_id,change_request_id,impact_dimension,assessment_status,impact_summary) values(p,cr,'scope','assessed','Rollback assessed scope');
 perform public.submit_project_change_request(cr,'Rollback submission');
 select id into first_slot from public.project_change_request_approvals where change_request_id=cr and approver_role_code='finance';
 select id into second_slot from public.project_change_request_approvals where change_request_id=cr and approver_role_code='team_lead';
 perform public.manage_cr_review_delegation(first_slot,'grant',f,v,now()+interval '1 day','Rollback scoped delegation');
 perform public.manage_cr_review_delegation(first_slot,'revoke',null,null,null,'Rollback delegation revocation');
 perform set_config('request.jwt.claim.sub',v::text,true);perform set_config('request.jwt.claims',json_build_object('sub',v,'role','authenticated')::text,true);
 begin perform public.review_cr_stage_approval(first_slot,'approved','Rollback revoked delegation');raise exception 'Test failure revoked delegate approved';exception when others then if sqlerrm not like '%Current role or valid scoped delegation%' then raise;end if;end;checks:=checks+1;
 begin perform public.manage_cr_review_delegation(second_slot,'grant',t,v,now()+interval '1 day','Rollback unauthorized delegation');raise exception 'Test failure nonadmin delegation';exception when others then if sqlerrm not like '%Active platform administrator required%' then raise;end if;end;checks:=checks+1;
 if has_table_privilege('authenticated','public.project_change_request_approvals','UPDATE') then raise exception 'Direct approval mutation privilege exposed';end if;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',a::text,true);perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 insert into public.ppm_notification_rules(rule_code,rule_name,module_code,event_code,created_by,is_enabled,recipient_rules,lead_time_minutes) values('TEST-DUE-'||a,'Upcoming review','change_request','cr_review_due',a,true,'{"include_target_users":true}',1440);
 insert into public.ppm_notification_rules(rule_code,rule_name,module_code,event_code,created_by,is_enabled,recipient_rules) values('TEST-OVERDUE-'||a,'Overdue review','change_request','cr_review_overdue',a,true,'{"include_target_users":true}');
 execute 'reset role';
 n:=private.process_ppm_scheduled_notifications();
 if n<>2 or not exists(select 1 from public.ppm_user_notifications where source_record_id=first_slot and event_code='cr_review_due' and recipient_user_id=f) or not exists(select 1 from public.ppm_user_notifications where source_record_id=first_slot and event_code='cr_review_due' and recipient_user_id=t) then raise exception 'SLA reminder recipient count incorrect: %',n;end if;checks:=checks+1;
 if private.process_ppm_scheduled_notifications()<>0 then raise exception 'Upcoming reminder duplicate';end if;checks:=checks+1;
 -- Change only synthetic fixture timestamps to simulate elapsed SLA time.
 update public.project_change_request_approvals set due_at=now()-interval '1 hour' where id=first_slot;
 n:=private.process_ppm_scheduled_notifications();if n<>2 or not exists(select 1 from public.ppm_user_notifications where source_record_id=first_slot and event_code='cr_review_overdue' and recipient_user_id=f) then raise exception 'Overdue notification missing: %',n;end if;checks:=checks+1;
 if private.process_ppm_scheduled_notifications()<>0 then raise exception 'Overdue reminder duplicate';end if;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',t::text,true);perform set_config('request.jwt.claims',json_build_object('sub',t,'role','authenticated')::text,true);execute 'set local role authenticated';
 perform public.review_cr_stage_approval(first_slot,'approved','Rollback late reviewer');
 begin perform public.review_cr_stage_approval(second_slot,'approved','Rollback duplicate reviewer');raise exception 'Test failure same person approved two stage roles';exception when others then if sqlerrm not like '%Independent reviewer required%' then raise;end if;end;checks:=checks+1;
 perform set_config('request.jwt.claim.sub',a::text,true);perform set_config('request.jwt.claims',json_build_object('sub',a,'role','authenticated')::text,true);
 perform public.manage_cr_review_delegation(second_slot,'grant',t,v,now()+interval '1 day','Rollback alternate reviewer');
 execute 'reset role';update public.project_change_request_approvals set delegation_expires_at=now()-interval '1 minute' where id=second_slot;
 perform set_config('request.jwt.claim.sub',v::text,true);perform set_config('request.jwt.claims',json_build_object('sub',v,'role','authenticated')::text,true);execute 'set local role authenticated';
 begin perform public.review_cr_stage_approval(second_slot,'approved','Rollback expired delegation');raise exception 'Test failure expired delegate approved';exception when others then if sqlerrm not like '%Current role or valid scoped delegation%' then raise;end if;end;checks:=checks+1;
 execute 'reset role';update public.project_change_request_approvals set delegation_expires_at=now()+interval '1 day' where id=second_slot;
 execute 'set local role authenticated';perform public.review_cr_stage_approval(second_slot,'rejected','Rollback rejected review');
 perform set_config('request.jwt.claim.sub',m::text,true);perform set_config('request.jwt.claims',json_build_object('sub',m,'role','authenticated')::text,true);
 begin perform public.decide_project_change_request(cr,'accept','Rollback invalid acceptance');raise exception 'Test failure rejected review bypass';exception when others then if sqlerrm not like '%Configured review approvals%' then raise;end if;end;checks:=checks+1;
 perform public.decide_project_change_request(cr,'reject','Rollback final rejection');
 if not exists(select 1 from public.project_change_requests where id=cr and status='rejected' and decided_by=m) then raise exception 'PM rejection failed';end if;checks:=checks+1;
 execute 'reset role';raise exception using errcode='PZ001',message='rollback fixtures';
exception when sqlstate 'PZ001' then result:=format('%s checks passed; all fixtures rolled back',checks);
end;
perform set_config('app.ppm_validation_result',result,true);
end $test$;
select current_setting('app.ppm_validation_result',true) result,(select count(*) from auth.users) persisted_users,(select count(*) from public.project_change_request_approvals) persisted_approvals,(select count(*) from public.ppm_user_notifications) persisted_notifications;
