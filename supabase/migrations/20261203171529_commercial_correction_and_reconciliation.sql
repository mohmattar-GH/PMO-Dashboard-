alter table public.project_invoices add column corrected_by uuid references auth.users(id),add column corrected_at timestamptz,add column correction_reason text;
alter table public.project_cash_transactions add column corrected_by uuid references auth.users(id),add column corrected_at timestamptz,add column correction_reason text;
CREATE OR REPLACE FUNCTION private.guard_commercial_state()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
declare v_uid uuid := auth.uid(); v_initial text; v_final text; v_reason text;
begin
  if v_uid is null then raise exception 'Authenticated finance user required'; end if;
  if tg_table_name='project_invoices' then v_initial:='draft'; v_final:='approved'; else v_initial:='pending'; v_final:='confirmed'; end if;
  if not (select private.ppm_active_profile()) then raise exception 'Active application profile required';end if;
  if tg_op='INSERT' then
    if new.corrected_at is not null or new.corrected_by is not null or new.correction_reason is not null then raise exception 'Correction metadata must be empty';end if;
    if new.status is distinct from v_initial or new.created_by is distinct from v_uid then raise exception 'New records must begin in draft or pending status with the authenticated creator'; end if;
    if tg_table_name='project_invoices' then
      if new.approved_by is not null or new.approved_at is not null or new.approval_reason is not null then raise exception 'Approval fields must be empty'; end if;
    else
      if new.confirmed_by is not null or new.confirmed_at is not null or new.confirmation_reason is not null then raise exception 'Confirmation fields must be empty'; end if;
    end if;
    return new;
  end if;
  if new.id is distinct from old.id or new.project_id is distinct from old.project_id or new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at then raise exception 'Financial record identity is immutable'; end if;
  if (new.corrected_at,new.corrected_by) is distinct from (old.corrected_at,old.corrected_by) then raise exception 'Correction actor and time are server managed';end if;
  if ((tg_table_name='project_invoices' and old.status in ('draft','approved') and new.status='cancelled') or (tg_table_name='project_cash_transactions' and ((old.status='pending' and new.status='cancelled') or (old.status='confirmed' and new.status='reversed')))) then
    if (to_jsonb(new)-array['status','correction_reason','updated_at']) is distinct from (to_jsonb(old)-array['status','correction_reason','updated_at']) then raise exception 'Correction cannot alter original financial fields';end if;
    if new.correction_reason is null or length(btrim(new.correction_reason)) not between 8 and 1000 then raise exception 'Correction reason must be 8-1000 characters';end if;
    if tg_table_name='project_invoices' then
      if exists(select 1 from public.invoice_payment_allocations where invoice_id=old.id and status='active') then raise exception 'Reverse active allocations before cancelling invoice';end if;
    else
      if exists(select 1 from public.invoice_payment_allocations where cash_transaction_id=old.id and status='active') then raise exception 'Reverse active allocations before reversing cash';end if;
    end if;
    new.corrected_by:=v_uid;new.corrected_at:=now();new.correction_reason:=btrim(new.correction_reason);return new;
  end if;
  if new.correction_reason is distinct from old.correction_reason then raise exception 'Correction reason requires a correction transition';end if;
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
end; $function$;
-- Outstanding balances must exclude drafts and cancelled invoices.
create or replace view public.project_invoice_balances with (security_invoker=true) as
select i.id invoice_id,i.project_id,i.invoice_reference,i.currency_code,i.total_amount,
coalesce(sum(a.allocated_amount) filter(where a.status='active'),0)::numeric(18,2) applied_amount,
greatest(i.total_amount-coalesce(sum(a.allocated_amount) filter(where a.status='active'),0),0)::numeric(18,2) outstanding_amount,
coalesce(sum(a.allocated_amount) filter(where a.status='active'),0)>=i.total_amount is_settled
from public.project_invoices i left join public.invoice_payment_allocations a on a.invoice_id=i.id and a.project_id=i.project_id
where i.status='approved' and i.invoice_type='standard' and i.approved_by is not null and i.approved_at is not null
group by i.id,i.project_id,i.invoice_reference,i.currency_code,i.total_amount;
create view public.project_cash_reconciliation with (security_invoker=true) as
select c.id,c.project_id,c.transaction_reference,c.transaction_type,c.currency_code,c.transaction_date,c.amount,
coalesce(sum(a.allocated_amount) filter(where a.status='active'),0)::numeric(18,2) applied_amount,
(c.amount-coalesce(sum(a.allocated_amount) filter(where a.status='active'),0))::numeric(18,2) unallocated_amount
from public.project_cash_transactions c left join public.invoice_payment_allocations a on a.cash_transaction_id=c.id and a.project_id=c.project_id
where c.status='confirmed' and c.confirmed_by is not null and c.confirmed_at is not null and c.transaction_type in ('payment','credit_note')
group by c.id;
revoke all on public.project_cash_reconciliation from public,anon,authenticated;
grant select on public.project_cash_reconciliation to authenticated;
-- Explicit guarded transition; RLS and trigger independently enforce authorization.
create function public.correct_commercial_record(p_module text,p_id uuid,p_project_id uuid,p_expected_status text,p_reason text) returns uuid language plpgsql security invoker set search_path='' as $$
declare result uuid;
begin
 if p_module='invoice' and p_expected_status in ('draft','approved') then
 update public.project_invoices set status='cancelled',correction_reason=p_reason where id=p_id and project_id=p_project_id and status=p_expected_status returning id into result;
 elsif p_module='cash' and p_expected_status in ('pending','confirmed') then
 update public.project_cash_transactions set status=case when p_expected_status='pending' then 'cancelled' else 'reversed' end,correction_reason=p_reason where id=p_id and project_id=p_project_id and status=p_expected_status returning id into result;
 else raise exception 'Invalid correction action';end if;
 if result is null then raise exception 'Record changed, unavailable or correction not authorized';end if;return result;
end;$$;
revoke all on function public.correct_commercial_record(text,uuid,uuid,text,text) from public,anon;
grant execute on function public.correct_commercial_record(text,uuid,uuid,text,text) to authenticated;
