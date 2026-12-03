"use client";
import {useEffect,useState,type FormEvent} from "react";
import {createClient} from "@/lib/supabase/client";
type Row=Record<string,unknown>;
type Choice={id:string;label:string};
type Field={key:string;label:string;type:"text"|"textarea"|"date"|"number"|"select"|"person"|"contract";required?:boolean;choices?:string[];min?:number;max?:number;maxLength?:number};
const F=(key:string,label:string,type:Field["type"],required=false,extras:Partial<Field>={}):Field=>({key,label,type,required,...extras});
const schemas:Record<string,Field[]>={
 project_licenses:[F("license_reference","Reference","text",true),F("license_name","License name","text",true),F("license_type","License type","text"),F("provider","Provider","text"),F("quantity","Quantity","number",false,{min:0}),F("unit_of_measure","Unit","text"),F("start_date","Start date","date"),F("expiry_date","Expiry date","date"),F("renewal_notice_date","Renewal notice date","date"),F("owner_user_id","Responsible team member","person"),F("notes","Notes","textarea")],
 project_weekly_updates:[F("week_start","Week start","date",true),F("week_end","Week end","date",true),F("overall_progress_percent","PM-reported progress (%)","number",false,{min:0,max:100}),F("reported_health_status","PM-reported health","select",false,{choices:["green","amber","red","not_reported"]}),F("reported_health_reason","Health assessment reason","textarea",false,{maxLength:1000}),...["achievements","work_completed","upcoming_work_7_days","upcoming_work_14_days","upcoming_work_30_days","issues_and_blockers","decisions_required","management_attention","pm_outlook"].map(k=>F(k,k.replaceAll("_"," "),"textarea"))],
 project_management_decisions:[F("decision_reference","Reference","text",true),F("title","Decision requested","text",true),F("description","Description","textarea"),F("decision_type","Type","text",true),F("priority","Priority","select",true,{choices:["low","medium","high","critical"]}),F("owner_user_id","Decision owner","person"),F("requested_date","Requested date","date",true),F("required_by_date","Required by","date")],
 project_documents:[F("title","Document title","text",true,{maxLength:250}),F("description","Description","textarea"),F("category","Category","text",true,{maxLength:80}),F("classification","Classification","select",true,{choices:["project","management","finance","restricted"]}),F("document_date","Document date","date")],
 contract_deliverables:[F("contract_id","Contract","contract",true),F("deliverable_code","Deliverable code","text",true),F("name","Deliverable name","text",true),F("description","Description","textarea"),F("deliverable_type","Type","text"),F("contract_reference","Contractual clause/reference","text"),F("acceptance_criteria","Acceptance criteria","textarea"),F("owner_user_id","Submission owner","person"),F("reviewer_user_id","Assigned reviewer","person"),F("baseline_submission_date","Original baseline submission","date"),F("baseline_acceptance_date","Original baseline acceptance","date"),F("forecast_submission_date","Forecast submission","date"),F("forecast_acceptance_date","Forecast acceptance","date"),F("due_date","Due date","date")]
};
export const governanceTables=Object.keys(schemas);
export const governanceFields=(table:string)=>schemas[table]?.map(f=>f.key)??[];
export default function GovernanceEditor({table,projectId,record,onClose,onSaved}:{table:string;projectId:string;record?:Row;onClose:()=>void;onSaved:()=>void}){
 const fields=schemas[table]??[];
 const [people,setPeople]=useState<Choice[]>([]),[contracts,setContracts]=useState<Choice[]>([]),[loading,setLoading]=useState(true),[lookupError,setLookupError]=useState(""),[error,setError]=useState(""),[busy,setBusy]=useState(false);
 useEffect(()=>{let live=true;async function load(){try{const s=createClient();
 const [p,c]=await Promise.all([fields.some(f=>f.type==="person")?s.rpc("get_project_team_directory",{p_project_id:projectId}):Promise.resolve(null),fields.some(f=>f.type==="contract")?s.from("project_contracts").select("id,contract_reference,contract_title").eq("project_id",projectId).order("contract_reference").limit(200):Promise.resolve(null)]);
 if(!live)return;
 if(p?.error||c?.error){setLookupError("Owner or contract lookup is unavailable. Refresh before registering.");return;}
 const members=(p?.data??[]) as Row[];setPeople(Array.from(new Map(members.map(m=>[String(m.user_id),{id:String(m.user_id),label:String(m.display_name??m.user_id)}])).values()));
 setContracts((c?.data??[]).map(c=>({id:c.id,label:c.contract_reference+" · "+c.contract_title})));
 }catch{if(live)setLookupError("Required lookups unavailable.");}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[table,projectId]);
 const defaults:Record<string,string>={priority:"medium",classification:"project",decision_type:"management"};
 async function save(e:FormEvent<HTMLFormElement>){e.preventDefault();if(busy||loading||lookupError)return;setError("");const fd=new FormData(e.currentTarget),payload:Row=record?{}:{project_id:projectId};
 try{
 for(const field of fields){const v=String(fd.get(field.key)??"").trim();if(!v){if(field.required)throw Error(field.label+" is required.");if(record)payload[field.key]=null;continue;}
 if(field.type==="number"){const n=Number(v);if(!Number.isFinite(n)||(field.min!==undefined&&n<field.min)||(field.max!==undefined&&n>field.max))throw Error("Invalid "+field.label);payload[field.key]=n;}
 else{if(field.type==="person"&&!people.some(p=>p.id===v)&&v!==record?.[field.key])throw Error("Select an authorized project team member.");if(field.type==="contract"&&!contracts.some(c=>c.id===v))throw Error("Select a project contract.");payload[field.key]=v;}}
 for(const [start,end] of [["start_date","expiry_date"],["week_start","week_end"],["requested_date","required_by_date"],["baseline_submission_date","baseline_acceptance_date"],["forecast_submission_date","forecast_acceptance_date"]]){if(payload[start]&&payload[end]&&String(payload[start])>String(payload[end]))throw Error(end.replaceAll("_"," ")+" precedes "+start.replaceAll("_"," "));}
 if(table==="project_weekly_updates"){const health=payload.reported_health_status,reason=String(payload.reported_health_reason??"");if(health&&reason.length<8)throw Error("Provide an assessment reason of at least eight characters.");if(!health&&reason)throw Error("Select health status or leave both health fields empty.");}
 if(!record){if(table==="contract_deliverables"){payload.status="planned";payload.acceptance_status="unaccepted";}else if(table==="project_weekly_updates")payload.status="draft";else if(table==="project_management_decisions")payload.status="open";else if(table==="project_documents")payload.status="active";}
 setBusy(true);const s=createClient();let r;
 if(record){if(!["project_licenses","project_weekly_updates","project_management_decisions"].includes(table))throw Error("Editing this record type requires a governed workflow.");
 let q=s.from(table).update(payload).eq("project_id",projectId).eq("id",String(record.id)).eq("updated_at",String(record.updated_at));if(table==="project_weekly_updates")q=q.in("status",["draft","returned"]);if(table==="project_management_decisions")q=q.eq("status","open");r=await q.select("id").single();}
 else r=await s.from(table).insert(payload).select("id").single();
 if(r.error||!r.data)throw Error(r.error?.message??"Save was not confirmed.");onSaved();
 }catch(e){setError(e instanceof Error?e.message:"Unable to save record.");}finally{setBusy(false);}}
 return <form onSubmit={save} style={{display:"grid",gap:10,maxWidth:720}}><h3>{record?"Edit operational record":"Register operational record"}</h3>{loading&&<p role="status">Loading project lookups…</p>}{lookupError&&<p role="alert">{lookupError}</p>}
 <fieldset disabled={loading||busy||!!lookupError} style={{display:"grid",gap:10,border:0,padding:0}}>{fields.map(f=>{const val=String(record?.[f.key]??(record?"":defaults[f.key]??""));const options=f.type==="person"?people:f.type==="contract"?contracts:(f.choices??[]).map(c=>({id:c,label:c}));return <label key={f.key}>{f.label} {f.type==="textarea"?<textarea name={f.key} required={f.required} maxLength={f.maxLength} defaultValue={val}/>:["select","person","contract"].includes(f.type)?<select name={f.key} required={f.required} defaultValue={val}><option value="">Select / not reported</option>{val&&!options.some(o=>o.id===val)&&<option value={val}>Existing value (not currently listed)</option>}{options.map(o=><option key={o.id} value={o.id}>{o.label}</option>)}</select>:<input name={f.key} type={f.type} required={f.required} min={f.min} max={f.max} step={f.type==="number"?"0.01":undefined} maxLength={f.maxLength} defaultValue={val}/>}</label>;})}</fieldset>
 {table==="contract_deliverables"&&<p>New deliverables are planned and unaccepted. Submission, review and explicit PM acceptance are separate actions. Contract options show the first 200 visible contracts.</p>}
 {table==="project_weekly_updates"&&<p>This saves draft or returned content. Reported health is separate from calculated health; leaving it empty does not imply Green.</p>}
 {table==="project_documents"&&<p>Metadata only. File upload, controlled storage and document versioning are not yet connected.</p>}
 {table==="project_management_decisions"&&<p>This records a request, not a completed decision.</p>}
 {table==="project_licenses"&&<p>Financial renewal costs are excluded from this form.</p>}
 {error&&<p role="alert">{error}</p>}<button type="submit" className="secondary-button" disabled={loading||busy||!!lookupError}>{busy?"Saving…":"Save record"}</button><button type="button" className="secondary-button" disabled={busy} onClick={onClose}>Cancel</button></form>;
}
