"use client";
import {useState,type FormEvent} from "react";
import {createClient} from "@/lib/supabase/client";
type Field=[string,string,string,boolean?];
const fields:Record<string,Field[]>={
 project_contracts:[["contract_reference","Reference","text",true],["contract_title","Title","text",true],["signed_date","Signed date","date"],["commencement_date","Commencement","date"],["contractual_end_date","Contractual end","date"],["scope_summary","Scope","textarea"],["obligations","Obligations","textarea"],["acceptance_criteria","Acceptance criteria","textarea"],["penalties_terms","Penalties","textarea"],["change_control_terms","Change control","textarea"],["payment_terms","Payment terms","textarea"],["currency_code","Currency","currency"],["original_contract_value","Original value","number"],["tax_rate","Tax (%)","rate"],["retention_rate","Retention (%)","rate"]],
 project_financial_terms:[["currency_code","Currency","currency",true],["original_contract_value","Original value","number",true],["tax_rate","Tax (%)","rate"],["retention_rate","Retention (%)","rate"],["payment_terms","Payment terms","textarea"],["billing_notes","Billing notes","textarea"]],
 project_invoices:[["invoice_reference","Reference","text",true],["issue_date","Issue date","date"],["submission_date","Submission date","date"],["due_date","Due date","date"],["currency_code","Currency","currency",true],["subtotal_amount","Subtotal","number"],["tax_amount","Tax amount","number"],["retention_amount","Retention amount","number"],["total_amount","Total amount","number",true],["description","Description","textarea"]],
 project_cash_transactions:[["transaction_reference","Reference","text",true],["transaction_type","Transaction type","transaction",true],["transaction_date","Transaction date","date",true],["currency_code","Currency","currency",true],["amount","Amount","number",true],["payer_payee","Payer / payee","text"],["bank_reference","Bank reference","text"],["notes","Notes","textarea"]]
};
export const commercialTables=Object.keys(fields);
export default function CommercialEditor({table,projectId,record,onClose,onSaved}:{table:string;projectId:string;record?:Record<string,unknown>;onClose:()=>void;onSaved:()=>void}){
 const [busy,setBusy]=useState(false),[error,setError]=useState("");
 async function save(e:FormEvent<HTMLFormElement>){
 e.preventDefault();if(busy)return;setError("");const fd=new FormData(e.currentTarget);const payload:Record<string,unknown>=record?{}:{project_id:projectId};
 for(const [key,label,type,required] of fields[table]){
 const value=String(fd.get(key)??"").trim();
 if(!value){if(required){setError(label+" is required.");return;}if(record)payload[key]=["subtotal_amount","tax_amount","retention_amount"].includes(key)?0:null;continue;}
 if(type==="currency"&&!/^[A-Z]{3}$/.test(value.toUpperCase())){setError("Use a three-letter currency code.");return;}
 if(type==="number"||type==="rate"){const n=Number(value);if(!Number.isFinite(n)||n<0||(type==="rate"&&n>100)||(key==="amount"&&n<=0)){setError("Invalid "+label);return;}payload[key]=n;}else payload[key]=type==="currency"?value.toUpperCase():value;
 }
 if(payload.commencement_date&&payload.contractual_end_date&&String(payload.commencement_date)>String(payload.contractual_end_date)){setError("Contractual end precedes commencement.");return;}
 if(payload.issue_date&&payload.due_date&&String(payload.issue_date)>String(payload.due_date)){setError("Due date precedes issue date.");return;}
 if(table==="project_cash_transactions")payload.status="pending";
 if(table==="project_contracts"||table==="project_invoices")payload.status="draft";
 setBusy(true);try{const s=createClient();let r;if(record){if(!["project_invoices","project_cash_transactions"].includes(table))throw Error("Editing is not available for this record type.");let q=s.from(table).update(payload).eq("project_id",projectId).eq("id",String(record.id)).eq("status",table==="project_invoices"?"draft":"pending");if(table==="project_invoices")q=q.eq("updated_at",String(record.updated_at));else for(const [key] of fields[table]){const old=record[key];q=old===null||old===undefined?q.is(key,null):q.eq(key,String(old));}r=await q.select("id").single();}else r=await s.from(table).insert(payload).select("id").single();if(r.error||!r.data)throw Error(r.error?.message??"Save not confirmed");onSaved();}catch(e){setError(e instanceof Error?e.message:"Save failed");}finally{setBusy(false);}
 }
 return <form onSubmit={save} style={{display:"grid",gap:10,maxWidth:680}}><h3>{record?"Edit draft / pending record":"Register record"}</h3><fieldset disabled={busy} style={{display:"grid",gap:10,border:0,padding:0}}>{fields[table].map(([key,label,type,required])=><label key={key}>{label} {type==="textarea"?<textarea name={key} required={required} defaultValue={String(record?.[key]??"")}/>:type==="transaction"?<select name={key} required defaultValue={String(record?.[key]??"")}><option value="">Select</option>{["payment","credit_note","refund","adjustment"].map(t=><option key={t}>{t}</option>)}</select>:<input name={key} required={required} defaultValue={String(record?.[key]??"")} type={type==="number"||type==="rate"?"number":type==="date"?"date":"text"} min={type==="number"||type==="rate"?0:undefined} max={type==="rate"?100:undefined} step={type==="number"||type==="rate"?"0.01":undefined} maxLength={type==="currency"?3:undefined}/>}</label>)}</fieldset><p>Contracts and invoices start as drafts; cash transactions start pending. Approved variations and revised totals are not editable here.</p>{error&&<p role="alert">{error}</p>}<button type="submit" disabled={busy} className="secondary-button">Save record</button><button type="button" disabled={busy} onClick={onClose} className="secondary-button">Cancel</button></form>;
}
