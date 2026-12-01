"use client";
import {useEffect,useState} from "react";
import {createClient} from "@/lib/supabase/client";
type Risk={id:string;project_id:string;risk_reference:string;title:string;review_date:string|null};
export default function ExecutiveRiskAttention({projects}:{projects:{id:string;name:string;project_code:string}[]}){
 const [rows,setRows]=useState<Risk[]>([]);
 const [count,setCount]=useState<number|null>(null);
 const [state,setState]=useState<"loading"|"ready"|"error">("loading");
 useEffect(()=>{let live=true;async function load(){try{
 const result=await createClient().from("project_risks").select("id,project_id,risk_reference,title,review_date",{count:"exact"}).eq("is_escalated",true).is("resolved_date",null).order("review_date",{ascending:true,nullsFirst:false}).order("id",{ascending:true}).limit(5);
 if(!live)return;
 if(result.error){setState("error");return;}setRows(result.data??[]);setCount(result.count);setState("ready");
 }catch{if(live)setState("error");}}void load();return()=>{live=false;};},[]);
 return <div style={{padding:"12px 0"}}><strong>Escalated risks · {state==="ready"?count??"—":"—"}</strong>
 {state==="loading"&&<p role="status">Loading visible risk escalations…</p>}
 {state==="error"&&<p role="alert">Escalated risk data unavailable.</p>}
 {state==="ready"&&!rows.length&&<p>No unresolved escalated risks are visible to your account.</p>}
 {state==="ready"&&rows.map(r=><div key={r.id} style={{borderTop:"1px solid #e7ebf1",padding:"10px 0"}}><strong>{r.title}</strong><p>{projects.find(p=>p.id===r.project_id)?.name??"Project details not loaded"} · {r.risk_reference}</p><small>Review: {r.review_date??"Not scheduled"}</small></div>)}
 {state==="ready"&&(count??0)>5&&<small>Showing 5 of {count} visible escalations, earliest scheduled review first.</small>}
 <p><small>Live escalations without a resolution date; no cross-project score comparison. Notification delivery is separate.</small></p></div>;
}
