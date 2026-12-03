"use client";
import {useEffect,useState,type FormEvent} from "react";
import {createClient} from "@/lib/supabase/client";

type Invoice={id:string;invoice_reference:string;status:string;invoice_type:string;currency_code:string;total_amount:number;updated_at:string;issue_date:string|null;due_date:string|null;submission_date:string|null;subtotal_amount:number;tax_amount:number;retention_amount:number;description:string|null};
type Cash={id:string;transaction_reference:string;status:string;transaction_type:string;currency_code:string;amount:number;transaction_date:string;payer_payee:string|null;bank_reference:string|null;notes:string|null};
type Allocation={id:string;invoice_id:string;cash_transaction_id:string;allocated_amount:number;allocation_date:string;status:string;allocation_reason:string|null;reversal_reason:string|null};
type Action="approve"|"confirm"|"allocate"|"reverse"|"cancel_invoice"|"correct_cash";
export default function PaymentWorkflow({projectId,onChanged}:{projectId:string;onChanged:()=>void}){
 const [allowed,setAllowed]=useState(false),[loading,setLoading]=useState(true),[error,setError]=useState(""),[busy,setBusy]=useState(false);
 const [invoices,setInvoices]=useState<Invoice[]>([]),[cash,setCash]=useState<Cash[]>([]),[allocations,setAllocations]=useState<Allocation[]>([]);
 const [action,setAction]=useState<Action>("approve"),[invoiceId,setInvoiceId]=useState(""),[cashId,setCashId]=useState(""),[allocationId,setAllocationId]=useState("");
 const [amount,setAmount]=useState(""),[reason,setReason]=useState(""),[confirmed,setConfirmed]=useState(false);
 useEffect(()=>{let live=true;async function load(){try{
 const s=createClient();const a=await s.auth.getClaims();const uid=a.data?.claims?.sub;if(a.error||!uid)throw Error("Sign-in required.");
 const now=new Date().toISOString();const [roles,members]=await Promise.all([s.from("user_global_role_assignments").select("effective_to").eq("user_id",uid).in("role_code",["platform_admin","finance_admin"]).eq("status","active").lte("effective_from",now),s.from("project_memberships").select("effective_to").eq("user_id",uid).eq("project_id",projectId).eq("project_role","finance").eq("status","active").lte("effective_from",now)]);
 if(roles.error||members.error)throw Error("Finance access could not be verified.");
 if(![...(roles.data??[]),...(members.data??[])].some(r=>!r.effective_to||Date.parse(r.effective_to)>Date.parse(now)))return;
 if(live)setAllowed(true);
 const [i,c,p]=await Promise.all([
 s.from("project_invoices").select("id,invoice_reference,status,invoice_type,currency_code,total_amount,updated_at,issue_date,due_date,submission_date,subtotal_amount,tax_amount,retention_amount,description").eq("project_id",projectId).in("status",["draft","approved"]).order("invoice_reference").order("id").limit(200),
 s.from("project_cash_transactions").select("id,transaction_reference,status,transaction_type,currency_code,amount,transaction_date,payer_payee,bank_reference,notes").eq("project_id",projectId).in("status",["pending","confirmed"]).order("transaction_reference").order("id").limit(200),
 s.from("invoice_payment_allocations").select("id,invoice_id,cash_transaction_id,allocated_amount,allocation_date,status,allocation_reason,reversal_reason").eq("project_id",projectId).order("allocation_date",{ascending:false}).order("id").limit(200)
 ]);
 if(i.error||c.error||p.error)throw Error(i.error?.message??c.error?.message??p.error?.message??"Records unavailable.");
 if(live){setInvoices(i.data??[]);setCash(c.data??[]);setAllocations(p.data??[]);}
 }catch(e){if(live)setError(e instanceof Error?e.message:"Unable to load workflow.");}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[projectId]);
 const invoice=invoices.find(i=>i.id===invoiceId),payment=cash.find(c=>c.id===cashId),allocation=allocations.find(a=>a.id===allocationId);
 async function submit(e:FormEvent<HTMLFormElement>){e.preventDefault();if(busy||!allowed||!confirmed||reason.trim().length<8)return;setBusy(true);setError("");
 try{const s=createClient();
 if(action==="approve"&&invoice?.status==="draft"){
 const r=await s.from("project_invoices").update({status:"approved",approval_reason:reason.trim()}).eq("id",invoice.id).eq("project_id",projectId).eq("status","draft").eq("updated_at",invoice.updated_at).select("id").single();if(r.error)throw r.error;
 }else if(action==="confirm"&&payment?.status==="pending"){
 let q=s.from("project_cash_transactions").update({status:"confirmed",confirmation_reason:reason.trim()}).eq("id",payment.id).eq("project_id",projectId).eq("status","pending");
 for(const key of ["transaction_reference","transaction_type","currency_code","amount","transaction_date","payer_payee","bank_reference","notes"] as const){const value=payment[key];q=value===null?q.is(key,null):q.eq(key,value);}
 const r=await q.select("id").single();if(r.error)throw r.error;
 }else if(action==="allocate"&&invoice?.status==="approved"&&invoice.invoice_type==="standard"&&payment?.status==="confirmed"&&["payment","credit_note"].includes(payment.transaction_type)&&invoice.currency_code.trim()===payment.currency_code.trim()&&Number.isFinite(Number(amount))&&Number(amount)>0){
 const r=await s.rpc("allocate_invoice_cash",{p_project_id:projectId,p_invoice_id:invoice.id,p_cash_transaction_id:payment.id,p_amount:Number(amount),p_reason:reason.trim()});if(r.error)throw r.error;
 }else if(action==="cancel_invoice"&&invoice){
 const r=await s.rpc("correct_commercial_record",{p_module:"invoice",p_id:invoice.id,p_project_id:projectId,p_expected_status:invoice.status,p_reason:reason.trim()});if(r.error||!r.data)throw Error(r.error?.message??"Cancellation not confirmed.");
 }else if(action==="correct_cash"&&payment){
 const r=await s.rpc("correct_commercial_record",{p_module:"cash",p_id:payment.id,p_project_id:projectId,p_expected_status:payment.status,p_reason:reason.trim()});if(r.error||!r.data)throw Error(r.error?.message??"Cash correction not confirmed.");
 }else if(action==="reverse"&&allocation?.status==="active"){
 const r=await s.rpc("reverse_invoice_cash_allocation",{p_allocation_id:allocation.id,p_reason:reason.trim()});if(r.error)throw r.error;
 }else throw Error("Select eligible records and a valid amount.");
 onChanged();
 }catch(e){setError(typeof e==="object"&&e!==null&&"message" in e?String(e.message):"Transaction failed.");}finally{setBusy(false);}
 }
 if(loading)return <p role="status">Checking financial workflow access…</p>;
 if(!allowed)return error?<p role="alert">{error}</p>:null;
 return <section style={{border:"1px solid #dce3eb",borderRadius:8,padding:16,margin:"16px 0"}}>
 <h3>Financial transaction controls</h3><p>Finance authorization required. Approval and confirmation lock the record. Allocation reversal retains its history. Selectors show up to 200 records each; use the registers below to review the full list.</p>
 <form onSubmit={submit} style={{display:"grid",gap:10,maxWidth:720}}>
 <label>Action <select value={action} disabled={busy} onChange={e=>{setAction(e.target.value as Action);setInvoiceId("");setCashId("");setAllocationId("");setConfirmed(false);setReason("");setAmount("");}}><option value="approve">Approve invoice</option><option value="confirm">Confirm cash transaction</option><option value="allocate">Allocate cash to invoice</option><option value="reverse">Reverse allocation</option><option value="cancel_invoice">Cancel invoice</option><option value="correct_cash">Cancel pending / reverse confirmed cash</option></select></label>
 {(action==="approve"||action==="allocate"||action==="cancel_invoice")&&<label>Invoice <select required value={invoiceId} disabled={busy} onChange={e=>{setInvoiceId(e.target.value);setConfirmed(false);}}><option value="">Select invoice</option>{invoices.filter(i=>action==="cancel_invoice"?["draft","approved"].includes(i.status):action==="approve"?i.status==="draft":i.status==="approved"&&i.invoice_type==="standard").map(i=><option key={i.id} value={i.id}>{i.invoice_reference} — {i.total_amount} {i.currency_code}</option>)}</select></label>}
 {invoice&&<p>Type: {invoice.invoice_type} · Subtotal: {invoice.subtotal_amount} · Tax: {invoice.tax_amount} · Retention: {invoice.retention_amount} · Total: {invoice.total_amount} {invoice.currency_code} · Issued: {invoice.issue_date??"Not reported"} · Submitted: {invoice.submission_date??"Not reported"} · Due: {invoice.due_date??"Not reported"} · {invoice.description??"No description"}</p>}
 {(action==="confirm"||action==="allocate"||action==="correct_cash")&&<label>Cash transaction <select required value={cashId} disabled={busy} onChange={e=>{setCashId(e.target.value);setConfirmed(false);}}><option value="">Select cash transaction</option>{cash.filter(c=>action==="correct_cash"?["pending","confirmed"].includes(c.status):action==="confirm"?c.status==="pending":c.status==="confirmed"&&["payment","credit_note"].includes(c.transaction_type)&&!!invoice&&c.currency_code.trim()===invoice.currency_code.trim()).map(c=><option key={c.id} value={c.id}>{c.transaction_reference} — {c.amount} {c.currency_code}</option>)}</select></label>}
 {payment&&<p>{payment.transaction_type} · {payment.amount} {payment.currency_code} · {payment.transaction_date} · Payer/payee: {payment.payer_payee??"Not reported"} · Bank reference: {payment.bank_reference??"Not reported"} · {payment.notes??"No notes"}</p>}
 {action==="allocate"&&<label>Allocation amount <input type="number" min="0.01" step="0.01" required value={amount} disabled={busy} onChange={e=>{setAmount(e.target.value);setConfirmed(false);}}/></label>}
 {action==="reverse"&&<label>Active allocation <select required value={allocationId} disabled={busy} onChange={e=>{setAllocationId(e.target.value);setConfirmed(false);}}><option value="">Select allocation</option>{allocations.filter(a=>a.status==="active").map(a=><option key={a.id} value={a.id}>{a.allocation_date} · {invoices.find(i=>i.id===a.invoice_id)?.invoice_reference??a.invoice_id} · {cash.find(c=>c.id===a.cash_transaction_id)?.transaction_reference??a.cash_transaction_id} · {a.allocated_amount}</option>)}</select></label>}
 {(action==="cancel_invoice"||action==="correct_cash")&&<p>Permanent ledger correction. Reverse all active allocations first. Original amounts, references and approval history are retained. Register a new record separately if needed. This action does not issue a legal credit note or move money in a bank account.</p>}
 <label>Reason <textarea required minLength={8} maxLength={1000} value={reason} disabled={busy} onChange={e=>{setReason(e.target.value);setConfirmed(false);}}/></label>
 <label><input type="checkbox" required checked={confirmed} disabled={busy} onChange={e=>setConfirmed(e.target.checked)}/> I reviewed the selected records and authorize this transaction.</label>
 {error&&<p role="alert">{error}</p>}<button type="submit" className="primary-button" disabled={busy||!confirmed||reason.trim().length<8}>{busy?"Processing…":"Execute action"}</button>
 </form></section>;
}
