-- Initial conservative transaction lifecycle. Existing finance RLS remains authoritative.
alter table public.project_cash_transactions alter column status set default 'pending';
alter table public.project_invoices add column approval_reason text, add column approved_by uuid references auth.users(id), add column approved_at timestamptz;
alter table public.project_cash_transactions add column confirmation_reason text, add column confirmed_by uuid references auth.users(id), add column confirmed_at timestamptz;

create function private.guard_commercial_state() returns trigger language plpgsql set search_path='' as $$
declare v_uid uuid := auth.uid(); v_initial text; v_final text; v_reason text;
begin
  if v_uid is null then raise exception 'Authenticated finance user required'; end if;
  if tg_table_name='project_invoices' then v_initial:='draft'; v_final:='approved'; else v_initial:='pending'; v_final:='confirmed'; end if;
  if tg_op='INSERT' then
    if new.status is distinct from v_initial or new.created_by is distinct from v_uid then raise exception 'New records must begin in draft or pending status with the authenticated creator'; end if;
    if tg_table_name='project_invoices' then
      if new.approved_by is not null or new.approved_at is not null or new.approval_reason is not null then raise exception 'Approval fields must be empty'; end if;
    else
      if new.confirmed_by is not null or new.confirmed_at is not null or new.confirmation_reason is not null then raise exception 'Confirmation fields must be empty'; end if;
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.project_id is distinct from old.project_id or new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at then raise exception 'Financial record identity is immutable'; end if;
  if old.status is distinct from v_initial then raise exception 'Finalized financial records are locked'; end if;
  if tg_table_name='project_invoices' then
    if new.approved_by is distinct from old.approved_by or new.approved_at is distinct from old.approved_at then raise exception 'Approval actor and date are system controlled'; end if;
    v_reason:=new.approval_reason;
    if new.status=v_final then
      if (to_jsonb(new)-array['status','approval_reason','approved_by','approved_at','updated_at']) is distinct from (to_jsonb(old)-array['status','approval_reason','approved_by','approved_at','updated_at']) then raise exception 'Save draft edits before approving'; end if;
      if v_reason is null or length(btrim(v_reason))<8 then raise exception 'Approval reason required (8 characters minimum)'; end if;
      new.approved_by:=v_uid; new.approved_at:=now();
    elsif new.status is distinct from v_initial or new.approval_reason is not null then raise exception 'Invalid invoice transition'; end if;
  else
    if new.confirmed_by is distinct from old.confirmed_by or new.confirmed_at is distinct from old.confirmed_at then raise exception 'Confirmation actor and date are system controlled'; end if;
    v_reason:=new.confirmation_reason;
    if new.status=v_final then
      if (to_jsonb(new)-array['status','confirmation_reason','confirmed_by','confirmed_at']) is distinct from (to_jsonb(old)-array['status','confirmation_reason','confirmed_by','confirmed_at']) then raise exception 'Save pending edits before confirming'; end if;
      if v_reason is null or length(btrim(v_reason))<8 then raise exception 'Confirmation reason required (8 characters minimum)'; end if;
      new.confirmed_by:=v_uid; new.confirmed_at:=now();
    elsif new.status is distinct from v_initial or new.confirmation_reason is not null then raise exception 'Invalid cash transition'; end if;
  end if;
  return new;
end; $$;
create trigger commercial_guard_invoice before insert or update on public.project_invoices for each row execute function private.guard_commercial_state();
create trigger commercial_guard_cash before insert or update on public.project_cash_transactions for each row execute function private.guard_commercial_state();
create function private.require_approved_invoice_allocation() returns trigger language plpgsql set search_path='' as $$
begin
  if not exists(select 1 from public.project_invoices i where i.id=new.invoice_id and i.project_id=new.project_id and i.status='approved' and i.approved_by is not null and i.approved_at is not null for update) then
    raise exception 'Only explicitly approved invoices may receive allocations';
  end if;
  return new;
end; $$;
-- Runs after the existing integrity trigger, which locks cash then invoice.
create trigger zz_allocation_requires_approved_invoice before insert on public.invoice_payment_allocations for each row execute function private.require_approved_invoice_allocation();
revoke execute on function private.guard_commercial_state() from public,anon,authenticated;
revoke execute on function private.require_approved_invoice_allocation() from public,anon,authenticated;
