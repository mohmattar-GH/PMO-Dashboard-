"use client";
import {useEffect,useState} from "react";
import {createClient} from "@/lib/supabase/client";
type Phase={project_id:string;template_id:string;version_id:string;phase_id:string;phase_name:string;phase_code:string;display_order:number};
type Change={id:string;project_name:string;previous_phase_name:string|null;phase_name:string;entered_at:string;change_reason:string|null};
type Project={id:string;name:string};
export default function ExecutivePhases({projects,projectCount}:{projects:Project[];projectCount:number|null}){
 const [phases,setPhases]=useState<Phase[]>([]),[changes,setChanges]=useState<Change[]>([]),[loading,setLoading]=useState(true),[error,setError]=useState(""),[revision,setRevision]=useState(0);
 useEffect(()=>{let live=true;async function load(){setLoading(true);setError("");try{
 const s=createClient(),p=projects.map(x=>x.id);
 const [a,b]=await Promise.all([p.length?s.from("project_current_phase").select("project_id,template_id,version_id,phase_id,phase_name,phase_code,display_order").in("project_id",p).order("project_id").limit(500):Promise.resolve(null),s.from("project_phase_change_log").select("id,project_name,previous_phase_name,phase_name,entered_at,change_reason").order("entered_at",{ascending:false}).order("id").limit(5)]);
 if(a?.error||b.error)throw Error(a?.error?.message??b.error?.message??"Phase views unavailable.");if(live){setPhases(a?.data??[]);setChanges(b.data??[]);}
 }catch(e){if(live)setError(e instanceof Error?e.message:"Phase data unavailable.");}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[projects,revision]);
 const distribution=Array.from(phases.reduce((m,p)=>{const key=p.version_id+":"+p.phase_id;const x=m.get(key);if(x)x.count++;else m.set(key,{name:p.phase_name,code:p.phase_code,count:1,order:p.display_order});return m;},new Map<string,{name:string;code:string;count:number;order:number}>()).entries()).sort((a,b)=>a[1].order-b[1].order||a[1].name.localeCompare(b[1].name));
 const without=Math.max(0,projects.length-new Set(phases.map(p=>p.project_id)).size);
 return <div style={{display:"grid",gap:16}}><section className="panel"><div className="panel-heading"><h2>Project phase distribution</h2><button className="secondary-button" type="button" onClick={()=>setRevision(x=>x+1)}>Refresh</button></div>
 {loading?<p role="status">Loading lifecycle records…</p>:error?<p role="alert">{error}</p>:<><p>Based on {projects.length} loaded projects{projectCount!==null&&projectCount>projects.length?" of "+projectCount+" visible projects":""}. Lifecycle versions are not merged.</p>{distribution.map(([id,item])=><div key={id} style={{margin:"12px 0"}}><div style={{display:"flex",justifyContent:"space-between",gap:8}}><span>{item.name} ({item.code})</span><strong>{item.count}</strong></div><div style={{height:8,background:"#e7ebf1",borderRadius:4}}><div style={{width:100*item.count/Math.max(1,projects.length)+"%",height:8,background:"#0d9488",borderRadius:4}}/></div></div>)}<p><strong>{without}</strong> loaded projects have no visible current phase. This includes unassigned or inaccessible phase records.</p></>}
 </section><section className="panel"><h2>Recent phase changes</h2>{loading?<p>Loading…</p>:error?<p>Phase history unavailable.</p>:changes.length?changes.map(c=><article key={c.id} style={{borderTop:"1px solid #e7ebf1",padding:"10px 0"}}><strong>{c.project_name}</strong><p>{c.previous_phase_name??"Previous phase unavailable"} → {c.phase_name} · {new Date(c.entered_at).toLocaleString()}</p><small>{c.change_reason??"Reason not reported"}</small></article>):<p>No visible phase movements.</p>}</section></div>;
}
