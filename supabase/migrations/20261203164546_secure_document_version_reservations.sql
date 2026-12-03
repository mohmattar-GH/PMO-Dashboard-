CREATE OR REPLACE FUNCTION public.can_access_project_document(p_project_id uuid, p_classification text, p_uploaded_by uuid, p_action text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select case
    when auth.uid() is null or not (select private.ppm_active_profile()) then false
    when p_action='read' and p_classification='project' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()))
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code in ('platform_admin','executive_viewer') and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='read' and p_classification='management' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role='project_manager')
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code in ('platform_admin','executive_viewer') and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='read' and p_classification='finance' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role in ('project_manager','finance'))
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code in ('platform_admin','finance_admin') and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='read' and p_classification='restricted' then
      (exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and (p_uploaded_by=(select auth.uid()) or pm.project_role='project_manager')))
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='write' and p_classification='project' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role in ('project_manager','team_lead'))
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='write' and p_classification='management' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role='project_manager')
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='write' and p_classification='finance' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role in ('project_manager','finance'))
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code in ('platform_admin','finance_admin') and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    when p_action='write' and p_classification='restricted' then
      exists(select 1 from public.project_memberships pm where pm.project_id=p_project_id and pm.user_id=(select auth.uid()) and pm.status='active' and pm.effective_from<=now() and (pm.effective_to is null or pm.effective_to>now()) and pm.project_role='project_manager')
      or exists(select 1 from public.user_global_role_assignments ura where ura.user_id=(select auth.uid()) and ura.role_code='platform_admin' and ura.status='active' and ura.effective_from<=now() and (ura.effective_to is null or ura.effective_to>now()))
    else false
  end;
$function$;
revoke execute on function public.can_access_project_document(uuid,text,uuid,text) from public,anon;
grant execute on function public.can_access_project_document(uuid,text,uuid,text) to authenticated;
-- Serially reserve immutable versions against their active classified document.
create function private.reserve_project_document_version() returns trigger language plpgsql security definer set search_path='' as $$
declare d public.project_documents%rowtype;
begin
 if auth.uid() is null or not private.ppm_active_profile() then raise exception 'Active application profile required';end if;
 select * into d from public.project_documents where id=new.document_id and project_id=new.project_id and status='active' for update;
 if not found or not public.can_access_project_document(d.project_id,d.classification,d.created_by,'write') then raise exception 'Document write access required';end if;
 if new.status<>'pending' or new.uploaded_at is not null or new.failure_reason is not null then raise exception 'Document versions must begin pending';end if;
 if new.file_name !~ '^[A-Za-z0-9][A-Za-z0-9._ -]{0,199}$' then raise exception 'Use a safe ASCII storage filename (maximum 200 characters)';end if;
 if new.uploaded_by is distinct from auth.uid() then raise exception 'Uploader must be authenticated actor';end if;
 select coalesce(max(version_number),0)+1 into new.version_number from public.project_document_versions where document_id=d.id;
 new.created_at:=now();
 return new;
end; $$;
revoke all on function private.reserve_project_document_version() from public,anon,authenticated;
create trigger project_document_version_reserve before insert on public.project_document_versions for each row execute function private.reserve_project_document_version();

-- Pending objects cannot be read through the download policy. The narrowly
-- scoped trigger checks the Storage catalog only after reauthorizing the uploader.
create or replace function private.guard_project_document_version_updates() returns trigger language plpgsql security definer set search_path='' as $$
declare d public.project_documents%rowtype; meta jsonb; object_owner text;
begin
 if auth.uid() is null or not private.ppm_active_profile() or old.uploaded_by is distinct from auth.uid() then raise exception 'Active version uploader required';end if;
 select * into d from public.project_documents where id=old.document_id and project_id=old.project_id and status='active' for update;
 if not found or not public.can_access_project_document(d.project_id,d.classification,d.created_by,'write') then raise exception 'Document write access required';end if;
 if (new.id,new.document_id,new.project_id,new.version_number,new.file_name,new.storage_path,new.content_type,new.file_size_bytes,new.sha256_hex,new.uploaded_by,new.created_at) is distinct from (old.id,old.document_id,old.project_id,old.version_number,old.file_name,old.storage_path,old.content_type,old.file_size_bytes,old.sha256_hex,old.uploaded_by,old.created_at) then raise exception 'Document version metadata is immutable';end if;
 if old.status<>'pending' or new.status not in ('uploaded','failed') then raise exception 'Only pending document versions may be finalized once';end if;
 if new.status='uploaded' then
   select so.metadata,so.owner_id into meta,object_owner from storage.objects so where so.bucket_id='project-documents' and so.name=new.storage_path;
   if not found then raise exception 'Uploaded document object must exist before finalization';end if;
   if object_owner is distinct from auth.uid()::text or (meta->>'size')::bigint is distinct from new.file_size_bytes or (meta->>'mimetype') is distinct from new.content_type then raise exception 'Uploaded object owner, size or content type does not match reservation';end if;
   new.uploaded_at:=now();new.failure_reason:=null;
 else
   if new.failure_reason is null or length(btrim(new.failure_reason)) not between 8 and 1000 then raise exception 'Failed upload requires an 8-1000 character reason';end if;
   new.uploaded_at:=null;
 end if;
 return new;
end; $$;
revoke all on function private.guard_project_document_version_updates() from public,anon,authenticated;
