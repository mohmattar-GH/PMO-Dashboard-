"use client";
import { useState, type FormEvent } from "react";
import { createClient } from "@/lib/supabase/client";

type Row=Record<string,unknown>;
type Mode="create"|"edit"|"rebaseline";
const dates=[["baseline_start_date","Original baseline start"],["baseline_due_date","Original baseline due"],["forecast_start_date","Forecast start"],["forecast_due_date","Forecast due"],["actual_start_date","Actual start"],["actual_due_date","Actual completion"]] as const;
export default function ScheduleEditor({projectId,kind,record,mode,onCancel,onSaved}:{projectId:string;kind:"activity"|"milestone";record?:Row;mode:Mode;onCancel:()=>void;onSaved:()=>void}){
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState("");
 const codeField=kind+"_code";
 const table=kind==="activity"?"project_activities":"project_milestones";
 const value=(field:string)=>String(record?.[field]??"");
 async function save(e:FormEvent<HTMLFormElement>){
   e.preventDefault();if(busy)return;
   const fd=new FormData(e.currentTarget);
   const get=(key:string)=>String(fd.get(key)??"").trim();
   const date=(key:string)=>get(key)||null;
   setError("");setBusy(true);
   try{
     const supabase=createClient();
     if(mode==="rebaseline"){
       if(!record?.id||(!get("proposed_start_date")&&!get("proposed_due_date"))||get("reason").length<8){setError("Provide a proposed date and a reason of at least eight characters.");return;}
       const r=await supabase.rpc("request_milestone_rebaseline",{p_milestone_id:record.id,p_proposed_start_date:date("proposed_start_date"),p_proposed_due_date:date("proposed_due_date"),p_reason:get("reason")});
       if(r.error||!r.data){setError(r.error?.message??"Submission was not confirmed.");return;}
     }else{
       if(!get("name")||(mode==="create"&&!get("code"))){setError("Code and name are required.");return;}
       const progress=Number(get("progress_percent"));
       if(!get("progress_percent")||!Number.isFinite(progress)||progress<0||progress>100){setError("Progress must be from 0 to 100.");return;}
       const fields:Record<string,unknown>={name:get("name"),progress_percent:progress};
       for(const prefix of ["baseline","forecast","actual"]){
         if(prefix==="baseline"&&mode!=="create")continue;
         const start=date(prefix+"_start_date"),due=date(prefix+"_due_date");
         if(start&&due&&start>due){setError(prefix+" start date must not be after its due date.");return;}
         fields[prefix+"_start_date"]=start;fields[prefix+"_due_date"]=due;
       }
       if(mode==="create"){
         const r=await supabase.from(table).insert({...fields,project_id:projectId,[codeField]:get("code")}).select("id").single();
         if(r.error||!r.data){setError(r.error?.message??"Creation was not confirmed.");return;}
       }else{
         const r=await supabase.from(table).update(fields).eq("project_id",projectId).eq("id",String(record?.id)).eq("updated_at",String(record?.updated_at)).select("id").maybeSingle();
         if(r.error||!r.data){setError(r.error?.message??"No update was saved. Refresh the record and verify your access.");return;}
       }
     }
     onSaved();
   }catch{setError("The action could not be confirmed. Refresh before retrying.");}
   finally{setBusy(false);}
 }
 return <form onSubmit={save} style={{display:"grid",gap:12,maxWidth:650,margin:"16px 0"}}>
 <h3>{mode==="create"?"Add "+kind:mode==="edit"?"Edit "+kind:"Request milestone rebaseline"}</h3>
 <fieldset disabled={busy} style={{display:"grid",gap:10,border:0,padding:0}}>
 {mode==="rebaseline"?<>
 <p>Request only. Approval is a separate governed action.</p>
 <label>Proposed start <input name="proposed_start_date" type="date"/></label><label>Proposed due <input name="proposed_due_date" type="date"/></label>
 <label>Reason <textarea name="reason" required minLength={8}/></label>
 </>:<>
 {mode==="create"&&<label>Code <input name="code" required/></label>}
 <label>Name <input name="name" defaultValue={value("name")} required/></label>
 <div style={{display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(200px,1fr))",gap:12}}>
 {dates.filter(([field])=>mode==="create"||!field.startsWith("baseline")).map(([field,label])=><label key={field}>{label} <input name={field} type="date" defaultValue={value(field)} style={{display:"block"}}/></label>)}
 </div>
 <label>Progress (%) <input type="number" name="progress_percent" min={0} max={100} step="0.01" defaultValue={value("progress_percent")||"0"} required/></label>
 {mode==="edit"&&<p>Original and approved revised baselines are not editable here. Status and verification require their own governed controls.</p>}
 </>}
 </fieldset>
 {error&&<p role="alert">{error}</p>}
 <div style={{display:"flex",gap:12}}><button type="submit" className="secondary-button" disabled={busy}>{busy?"Saving…":mode==="rebaseline"?"Submit request":"Save"}</button><button type="button" className="secondary-button" onClick={onCancel} disabled={busy}>Cancel</button></div>
 </form>;
}
