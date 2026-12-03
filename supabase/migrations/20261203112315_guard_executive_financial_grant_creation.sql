-- Financial access grants can be created only by an active platform admin
-- for an active executive viewer; no automatic grants are issued.
create function private.guard_executive_financial_grant_creation() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or new.granted_by is distinct from auth.uid() or not exists(
 select 1 from public.user_profiles u join public.user_global_role_assignments r on r.user_id=u.user_id
 where u.user_id=auth.uid() and u.is_active and r.role_code='platform_admin' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())
 ) then raise exception 'Active platform administrator required';end if;
 if not exists(select 1 from public.user_profiles u join public.user_global_role_assignments r on r.user_id=u.user_id
 where u.user_id=new.user_id and u.is_active and r.role_code='executive_viewer' and r.status='active' and r.effective_from<=now() and (r.effective_to is null or r.effective_to>now())
 ) then raise exception 'Recipient must be an active executive viewer';end if;
 if new.reason is null or length(btrim(new.reason)) not between 8 and 1000 then raise exception 'Grant reason must be 8 to 1000 characters';end if;
 if new.expires_at is not null and new.expires_at<=now() then raise exception 'Grant expiry must be in the future';end if;
 if new.revoked_at is not null or new.revoked_by is not null or new.revocation_reason is not null then raise exception 'A new grant cannot be revoked on creation';end if;
 new.granted_at:=now(); return new;
end; $$;
revoke all on function private.guard_executive_financial_grant_creation() from public,anon,authenticated;
create trigger guard_executive_financial_grant_insert before insert on public.executive_financial_access_grants for each row execute function private.guard_executive_financial_grant_creation();
