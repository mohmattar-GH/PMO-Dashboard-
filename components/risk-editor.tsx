"use client";
import {useEffect,useState,type FormEvent} from "react";
import {createClient} from "@/lib/supabase/client";
type Row=Record<string,unknown>;
type Person={id:string;name:string};
type Scales={probability:number;impact:number;version:number;scope:string};
const str=(v:unknown)=>String(v??"");
const positiveInteger=(v:unknown)=>Number.isSafeInteger(Number(v))&&Number(v)>0;

export default function RiskEditor({projectId,record,onClose,onSaved}:{projectId:string;record?:Row;onClose:()=>void;onSaved:()=>void}){
 const [team,setTeam]=useState<Person[]>([]);
 const [teamReady,setTeamReady]=useState(false);
 const [scales,setScales]=useState<Scales|null>(null);
 const [loading,setLoading]=useState(true);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState("");
 const [configNote,setConfigNote]=useState("");
 const val=(k:string)=>str(record?.[k]);
 useEffect(()=>{
  let live=true;
  async function load(){
   try{
    const s=createClient();
    const [people,sets,versions,parameters]=await Promise.all([
     s.rpc("get_project_team_directory",{p_project_id:projectId}),
     s.from("reporting_configuration_sets").select("id,scope_type,project_id").or("scope_type.eq.global,project_id.eq."+projectId),
     s.from("reporting_configuration_versions").select("id,configuration_set_id,version_number,published_at,effective_to").eq("status","published").lte("effective_from",new Date().toISOString()),
     s.from("reporting_rule_parameters").select("configuration_version_id,parameter_code,parameter_value,value_type").eq("rule_code","risk_scoring")
    ]);
    if(!live)return;
    if(!people.error){setTeam(Array.from(new Map(((people.data??[]) as Row[]).map(p=>[str(p.user_id),{id:str(p.user_id),name:str(p.display_name)||str(p.user_id)}])).values()));setTeamReady(true);}
    if(sets.error||versions.error||parameters.error){setConfigNote("Scoring configuration could not be read. The database will calculate a score only if an effective valid configuration exists.");return;}
    const now=Date.now(),ps=parameters.data??[];
    const vs=(versions.data??[]).filter(v=>(!v.effective_to||Date.parse(v.effective_to)>now)&&ps.some(p=>p.configuration_version_id===v.id));
    const eligible=(sets.data??[]).filter(s=>vs.some(v=>v.configuration_set_id===s.id));
    const project=eligible.filter(s=>s.scope_type==="project"&&s.project_id===projectId);
    const global=eligible.filter(s=>s.scope_type==="global");
    const chosen=project.length?project:global;
    if(chosen.length!==1){setConfigNote("No unique effective scoring configuration is visible. Risk scores may remain uncalculated.");return;}
    const v=vs.filter(v=>v.configuration_set_id===chosen[0].id).sort((a,b)=>Number(b.version_number)-Number(a.version_number)||Date.parse(b.published_at??"")-Date.parse(a.published_at??""))[0];
    const param=(name:string)=>ps.find(p=>p.configuration_version_id===v.id&&p.parameter_code===name&&p.value_type==="number")?.parameter_value;
    const p=param("probability_scale_max"),i=param("impact_scale_max");
    if(!positiveInteger(p)||!positiveInteger(i)){setConfigNote("The effective scoring scale is incomplete or invalid. Score remains database-controlled.");return;}
    setScales({probability:Number(p),impact:Number(i),version:Number(v.version_number),scope:chosen[0].scope_type});
   }catch{if(live)setConfigNote("Scoring configuration or team directory could not be loaded.");}
   finally{if(live)setLoading(false);}
  }
  void load();return()=>{live=false;};
 },[projectId]);
 async function save(e:FormEvent<HTMLFormElement>){
  e.preventDefault();if(busy||loading)return;
  const f=new FormData(e.currentTarget),g=(k:string)=>str(f.get(k)).trim(),nullable=(k:string)=>g(k)||null;
  setError("");
  const p=Number(g("probability")),i=Number(g("impact"));
  if(!g("title")||!g("description")||(!record&&!g("reference"))){setError("Complete the required fields.");return;}
  if(!positiveInteger(p)||!positiveInteger(i)||(scales&&(p>scales.probability||i>scales.impact))){setError("Probability and impact must be positive whole numbers within the effective scoring scales.");return;}
  const identified=g("identified"),review=g("review"),target=g("target"),resolved=g("resolved");
  if(!identified||[review,target,resolved].some(d=>d&&d<identified)){setError("Review, target resolution and actual resolution dates cannot precede the identification date.");return;}
  const owner=teamReady?nullable("owner"):record?.owner_user_id??null;
  if(teamReady&&owner&&owner!==record?.owner_user_id&&!team.some(t=>t.id===owner)){setError("Choose an active project team member.");return;}
  const payload={title:g("title"),description:g("description"),category:nullable("category"),cause:nullable("cause"),consequence:nullable("consequence"),probability_level:p,impact_level:i,response_strategy:nullable("response"),mitigation_plan:nullable("mitigation"),contingency_plan:nullable("contingency"),owner_user_id:owner,identified_date:identified,review_date:review||null,target_resolution_date:target||null,resolved_date:resolved||null,status:g("status"),trend:g("trend"),is_escalated:f.get("escalated")==="yes"};
  if(!payload.status){setError("Risk status is required.");return;}
  setBusy(true);
  try{
   const s=createClient();
   const r=record?await s.from("project_risks").update(payload).eq("project_id",projectId).eq("id",str(record.id)).eq("updated_at",str(record.updated_at)).select("id,risk_score").maybeSingle():await s.from("project_risks").insert({...payload,project_id:projectId,risk_reference:g("reference")}).select("id,risk_score").single();
   if(r.error||!r.data)throw Error(r.error?.message??"No risk record was saved. Refresh and verify access.");
   onSaved();
  }catch(e){setError(e instanceof Error?e.message:"Risk save was not confirmed.");}
  finally{setBusy(false);}
 }
 const existingOwner=val("owner_user_id");
 const today=new Date();const localDate=[today.getFullYear(),String(today.getMonth()+1).padStart(2,"0"),String(today.getDate()).padStart(2,"0")].join("-");
 return <form onSubmit={save} style={{display:"grid",gap:12,maxWidth:760,margin:"16px 0"}}>
 <h3>{record?"Edit risk · "+val("risk_reference"):"Register risk"}</h3>
 {loading&&<p role="status">Loading team and scoring configuration…</p>}
 {scales&&<p>Effective {scales.scope} scoring configuration · version {scales.version}. Probability scale 1–{scales.probability}; impact scale 1–{scales.impact}.</p>}
 {configNote&&<p role="status">{configNote}</p>}
 <fieldset disabled={busy||loading} style={{display:"grid",gap:10,border:0,padding:0}}>
 {!record&&<label>Risk reference <input name="reference" required/></label>}
 <label>Risk title <input name="title" defaultValue={val("title")} required/></label>
 <label>Description <textarea name="description" defaultValue={val("description")} required/></label>
 <label>Category <input name="category" defaultValue={val("category")}/></label>
 <label>Cause <textarea name="cause" defaultValue={val("cause")}/></label>
 <label>Consequence <textarea name="consequence" defaultValue={val("consequence")}/></label>
 <div style={{display:"flex",gap:16,flexWrap:"wrap"}}>
 <label>Probability <input type="number" name="probability" min={1} max={scales?.probability} step={1} required defaultValue={val("probability_level")}/></label>
 <label>Impact <input type="number" name="impact" min={1} max={scales?.impact} step={1} required defaultValue={val("impact_level")}/></label>
 </div>
 <p>Calculated score: {record?.risk_score==null?"Not calculated":str(record.risk_score)}. Recalculated by Supabase on save; never entered manually.</p>
 <label>Response strategy <input name="response" defaultValue={val("response_strategy")}/></label>
 <label>Mitigation plan <textarea name="mitigation" defaultValue={val("mitigation_plan")}/></label>
 <label>Contingency plan <textarea name="contingency" defaultValue={val("contingency_plan")}/></label>
 {teamReady?<label>Risk owner <select name="owner" defaultValue={existingOwner}><option value="">Unassigned</option>{existingOwner&&!team.some(t=>t.id===existingOwner)&&<option value={existingOwner}>Existing owner (not in active directory)</option>}{team.map(t=><option key={t.id} value={t.id}>{t.name}</option>)}</select></label>:<p>Team directory unavailable. Existing ownership will be preserved.</p>}
 <div style={{display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(190px,1fr))",gap:10}}>
 <label>Identified <input name="identified" type="date" required defaultValue={val("identified_date")||localDate}/></label>
 <label>Next review <input name="review" type="date" defaultValue={val("review_date")}/></label>
 <label>Target resolution <input name="target" type="date" defaultValue={val("target_resolution_date")}/></label>
 <label>Actual resolution <input name="resolved" type="date" defaultValue={val("resolved_date")}/></label>
 </div>
 <label>Risk status <input name="status" required defaultValue={val("status")||"open"}/></label>
 <label>Trend <select name="trend" defaultValue={val("trend")||"stable"}>{["increasing","stable","decreasing"].map(t=><option value={t} key={t}>{t}</option>)}</select></label>
 <label><input type="checkbox" name="escalated" value="yes" defaultChecked={record?.is_escalated===true}/> Flag for escalation</label>
 </fieldset>
 {error&&<p role="alert">{error}</p>}
 <div style={{display:"flex",gap:12}}><button type="submit" className="secondary-button" disabled={loading||busy}>{busy?"Saving…":"Save risk"}</button><button type="button" className="secondary-button" disabled={busy} onClick={onClose}>Cancel</button></div>
 </form>;
}
