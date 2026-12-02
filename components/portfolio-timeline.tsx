"use client";
import {useEffect,useState} from "react";
import {createClient} from "@/lib/supabase/client";
type Project={id:string;name:string;project_code:string};
type Event={event_id:string;project_id:string;event_category:string;event_name:string;event_start_date:string|null;event_end_date:string|null;date_basis:string;record_status:string|null;severity:string|null;source_reference:string|null;metadata:Record<string,unknown>|null;amount?:number|null;currency_code?:string|null};
const DAY=86400000,PAGE=25;
const dateValue=(s:string)=>Date.parse(s+"T00:00:00Z");
const iso=(n:number)=>new Date(n).toISOString().slice(0,10);
const categoryLabels:Record<string,string>={activity:"Activities",milestone:"Milestones",deliverable:"Deliverables",payment:"Invoice due dates",contract:"Contract dates",license:"License dates",management_decision:"Decisions",custom_event:"Custom events"};
const basisLabels:Record<string,string>={baseline:"Original baseline",approved_revised:"Approved revised baseline",forecast:"Forecast",actual:"Actual",contractual:"Contractual",planned:"Planned"};
const color:Record<string,string>={baseline:"#68778f",approved_revised:"#8b5cf6",forecast:"#2563eb",actual:"#0f766e",contractual:"#b45309",planned:"#475569"};
function description(e:Event){const m=e.metadata??{};const subtype=m.deliverable_event??m.invoice_event??m.license_event??m.contract_event??m.transaction_type??m.event_subtype;return subtype?String(subtype).replaceAll("_"," "):"";}
function Lane({title,view,categories,basis,from,to,project,projects,revision,financial=false}:{title:string;view:string;categories:string[];basis:string;from:string;to:string;project:string;projects:Project[];revision:number;financial?:boolean}){
 const [page,setPage]=useState(0),[rows,setRows]=useState<Event[]>([]),[total,setTotal]=useState<number|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState("");
 const cats=categories.join(",");
 useEffect(()=>{setPage(0);},[cats,basis,from,to,project]);
 useEffect(()=>{let live=true;setRows([]);setTotal(null);setError("");setLoading(true);
 async function load(){try{
 if(!cats){if(live)setTotal(0);return;}
 if(!/^\d{4}-\d{2}-\d{2}$/.test(from)||!/^\d{4}-\d{2}-\d{2}$/.test(to)||!Number.isFinite(dateValue(from))||!Number.isFinite(dateValue(to))||dateValue(from)>dateValue(to))throw Error("Select a valid date range.");
 const s=createClient();let q=s.from(view).select("event_id,project_id,event_category,event_name,event_start_date,event_end_date,date_basis,record_status,severity,source_reference,metadata"+(financial?",amount,currency_code":""),{count:"exact"}).in("event_category",cats.split(","))
 .or("and(event_start_date.lte."+to+",event_end_date.gte."+from+"),and(event_start_date.is.null,event_end_date.gte."+from+",event_end_date.lte."+to+"),and(event_end_date.is.null,event_start_date.gte."+from+",event_start_date.lte."+to+")");
 if(basis!=="all")q=q.eq("date_basis",basis);if(project)q=q.eq("project_id",project);
 const r=await q.order("event_start_date",{ascending:true,nullsFirst:false}).order("event_end_date",{ascending:true,nullsFirst:false}).order("event_id").range(page*PAGE,(page+1)*PAGE-1);
 if(r.error)throw r.error;if(live){setRows((r.data??[]) as unknown as Event[]);setTotal(r.count);}
 }catch(e){if(live)setError(typeof e==="object"&&e!==null&&"message" in e?String(e.message):"Timeline data unavailable.");}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[view,cats,basis,from,to,project,page,revision,financial]);
 const start=dateValue(from),end=dateValue(to),validRange=Number.isFinite(start)&&Number.isFinite(end)&&start<=end,duration=Math.max(DAY,end-start+DAY);
 const scale=(value:number)=>Math.max(0,Math.min(100,100*(value-start)/duration));
 return <section className="panel" style={{marginTop:16}}><div className="panel-heading"><h2>{title}</h2><span>{total===null?"—":total+" visible events"}</span></div>{loading&&<p role="status">Loading authorized events…</p>}{error&&<p role="alert">{error}</p>}{!loading&&!error&&!rows.length&&<p>No visible dated events match these filters. This does not imply that no underlying records exist.</p>}
 {validRange&&rows.length>0&&<div style={{overflowX:"auto"}}><div style={{minWidth:860}}>
 <div style={{display:"grid",gridTemplateColumns:"340px minmax(450px,1fr)",gap:12,padding:"10px 0",fontWeight:600}}><div>Project / event</div><div style={{display:"flex",justifyContent:"space-between"}}><span>{from}</span><span>{iso(start+Math.floor((end-start)/DAY/2)*DAY)}</span><span>{to}</span></div></div>
 {rows.map(e=>{const a=e.event_start_date?dateValue(e.event_start_date):NaN,b=e.event_end_date?dateValue(e.event_end_date):NaN;const known=Number.isFinite(a)||Number.isFinite(b);const first=Number.isFinite(a)?a:b,last=Number.isFinite(b)?b:a;const left=scale(Math.min(first,last)),right=scale(Math.max(first,last)+DAY);const point=!e.event_start_date||!e.event_end_date||a===b;const label=description(e);return <div key={e.event_id} style={{display:"grid",gridTemplateColumns:"340px minmax(450px,1fr)",gap:12,borderTop:"1px solid #e7ebf1",padding:"10px 0"}}>
 <div style={{overflowWrap:"anywhere"}}><strong>{e.event_name}</strong><p style={{margin:"3px 0",fontSize:12}}>{projects.find(p=>p.id===e.project_id)?.name??"Project details not loaded"} · {e.source_reference??"No reference"}{label?" · "+label:""}</p><small>{basisLabels[e.date_basis]??e.date_basis} · {e.record_status??"Not reported"}{e.severity?" · "+e.severity:""}{financial&&e.amount!=null?" · "+e.amount+" "+(e.currency_code??"currency not reported"):""}</small><div style={{fontSize:12}}>{e.event_start_date??"Start not reported"} → {e.event_end_date??"End not reported"}</div></div>
 <div style={{position:"relative",alignSelf:"center",height:32,background:"#edf1f5",borderRadius:4,backgroundImage:"linear-gradient(to right, transparent 49.8%, #cbd5e1 50%, transparent 50.2%)"}}>{known&&(point?<span title={e.event_start_date??e.event_end_date??""} style={{position:"absolute",left:left+"%",top:9,background:color[e.date_basis]??"#475569",width:14,height:14,transform:"translateX(-50%) rotate(45deg)"}}/>:<span title={(e.event_start_date??"")+" – "+(e.event_end_date??"")} style={{position:"absolute",left:left+"%",width:Math.max(0.5,right-left)+"%",height:14,top:9,borderRadius:4,background:color[e.date_basis]??"#475569"}}/>)}</div>
 </div>;})}</div></div>}
 {(page>0||(total??0)>PAGE)&&<div style={{display:"flex",gap:12,alignItems:"center"}}><button className="secondary-button" type="button" disabled={loading||page===0} onClick={()=>setPage(p=>p-1)}>Previous</button><span>Page {page+1}</span><button className="secondary-button" type="button" disabled={loading||total===null||(page+1)*PAGE>=total} onClick={()=>setPage(p=>p+1)}>Next</button></div>}
 </section>;
}
export default function PortfolioTimeline({mode,projects}:{mode:"master"|"payment-risk";projects:Project[]}){
 const now=new Date();const monthStart=Date.UTC(now.getUTCFullYear(),now.getUTCMonth(),1);
 const [from,setFrom]=useState(iso(monthStart)),[to,setTo]=useState(iso(monthStart+89*DAY)),[project,setProject]=useState(""),[basis,setBasis]=useState("all"),[categories,setCategories]=useState(Object.keys(categoryLabels)),[revision,setRevision]=useState(0);
 return <><section className="panel"><div className="panel-heading"><h2>Timeline controls</h2><button type="button" className="secondary-button" onClick={()=>setRevision(x=>x+1)}>Refresh</button></div><div style={{display:"flex",gap:12,flexWrap:"wrap"}}><label>Project <select value={project} onChange={e=>setProject(e.target.value)}><option value="">All visible projects</option>{projects.map(p=><option key={p.id} value={p.id}>{p.project_code} · {p.name}</option>)}</select></label><label>From <input type="date" value={from} onChange={e=>setFrom(e.target.value)}/></label><label>To <input type="date" value={to} onChange={e=>setTo(e.target.value)}/></label>{mode==="master"&&<label>Date basis <select value={basis} onChange={e=>setBasis(e.target.value)}><option value="all">All date bases</option>{Object.entries(basisLabels).map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>}</div>
 {mode==="master"&&<div style={{display:"flex",gap:12,flexWrap:"wrap",marginTop:12}}>{Object.entries(categoryLabels).map(([id,label])=><label key={id}><input type="checkbox" checked={categories.includes(id)} onChange={e=>setCategories(c=>e.target.checked?[...c,id]:c.filter(x=>x!==id))}/> {label}</label>)}</div>}
 <p>Live source dates, not copied milestones. Date bases remain separate. A diamond denotes a single reported date; a missing endpoint is not estimated. Project filters list loaded project records only. Selected layers are session-local; saved layouts remain a separate configuration task.</p></section>
 {mode==="master"?<Lane title="Master schedule" view="project_master_schedule_timeline" categories={categories} basis={basis} from={from} to={to} project={project} projects={projects} revision={revision}/>:<><Lane title="Payments timeline" view="project_payment_risk_timeline" categories={["payment"]} basis="all" from={from} to={to} project={project} projects={projects} revision={revision} financial/><Lane title="Risk timeline" view="project_payment_risk_timeline" categories={["risk"]} basis="all" from={from} to={to} project={project} projects={projects} revision={revision}/></>}
 </>;
}
