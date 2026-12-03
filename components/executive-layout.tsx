"use client";
import {useEffect,useState,type ReactNode} from "react";
import {createClient} from "@/lib/supabase/client";
const names={portfolio_summary:"Portfolio summary and indicators",project_health:"Management attention",project_phase:"Project phases and movements",project_register:"Projects register",data_quality:"Data quality and reporting notes",financial_performance:"Financial performance"} as const;
type Widget=keyof typeof names;type Width="full"|"half";
const all=Object.keys(names) as Widget[];
type Config={widget_order:Widget[];visible_widgets:Widget[];widget_widths?:Partial<Record<Widget,Width>>};
type Layout={id:string;layout_name:string;version_no:number;layout_config:unknown};
const defaultConfig:Config={widget_order:all,visible_widgets:all.filter(id=>id!=="financial_performance"),widget_widths:{portfolio_summary:"full",project_health:"half",project_phase:"half",project_register:"full",data_quality:"full",financial_performance:"full"}};
function parse(value:unknown):Config|null{
 if(!value||typeof value!=="object")return null;
 const c=value as Record<string,unknown>,order=c.widget_order,visible=c.visible_widgets,widths=c.widget_widths;
 if(!Array.isArray(order)||!Array.isArray(visible)||order.length!==all.length||new Set(order).size!==all.length||!all.every(x=>order.includes(x))||!visible.length||new Set(visible).size!==visible.length||!visible.every(x=>all.includes(x)))return null;
 if(widths!==undefined&&(!widths||typeof widths!=="object"||Array.isArray(widths)||Object.entries(widths).some(([k,v])=>!all.includes(k as Widget)||!["half","full"].includes(String(v)))))return null;
 return {widget_order:order as Widget[],visible_widgets:visible as Widget[],widget_widths:widths as Config["widget_widths"]};
}
export default function ExecutiveLayout({widgets,admin}:{widgets:Record<Widget,ReactNode>;admin:boolean}){
 const [layout,setLayout]=useState<Layout|null>(null),[config,setConfig]=useState<Config>(defaultConfig),[draft,setDraft]=useState<Config|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState(""),[busy,setBusy]=useState(false),[revision,setRevision]=useState(0);
 const [history,setHistory]=useState<{version_no:number;changed_at:string}[]>([]);
 useEffect(()=>{let live=true;setLoading(true);setError("");async function load(){try{
 const s=createClient();const r=await s.from("ppm_dashboard_layouts").select("id,layout_name,version_no,layout_config").eq("layout_code","executive_overview").maybeSingle();
 if(r.error)throw r.error;if(!live)return;
 if(!r.data){setLayout(null);setConfig(defaultConfig);setError("Saved dashboard layout is not visible. Displaying the default layout.");return;}
 const parsed=parse(r.data.layout_config);if(!parsed){setLayout(null);setConfig(defaultConfig);setError("Saved layout is invalid. Displaying defaults; administrator review required.");return;}
 setLayout(r.data);setConfig(parsed);
 if(admin){const h=await s.from("ppm_dashboard_layout_history").select("version_no,changed_at").eq("layout_id",r.data.id).order("version_no",{ascending:false}).limit(10);if(live&&!h.error)setHistory(h.data??[]);}
 }catch(e){if(live){setError("Layout unavailable. Displaying default layout.");setLayout(null);setConfig(defaultConfig);}}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[admin,revision]);
 function move(id:Widget,direction:number){setDraft(d=>{if(!d)return d;const order=[...d.widget_order],i=order.indexOf(id),j=i+direction;if(j<0||j>=order.length)return d;[order[i],order[j]]=[order[j],order[i]];return {...d,widget_order:order};});}
 async function save(){if(!admin||!layout||!draft||!parse(draft)||busy)return;setBusy(true);setError("");try{const s=createClient();const r=await s.from("ppm_dashboard_layouts").update({layout_config:draft}).eq("id",layout.id).eq("version_no",layout.version_no).select("id,version_no,layout_config,layout_name").single();if(r.error||!r.data)throw Error(r.error?.message??"Layout save not confirmed.");const parsed=parse(r.data.layout_config);if(!parsed)throw Error("Saved layout failed validation.");setConfig(parsed);setLayout(r.data);setDraft(null);setRevision(v=>v+1);}catch(e){setError(e instanceof Error?e.message:"Layout save failed.");}finally{setBusy(false);}}
 const width=(c:Config,id:Widget)=>c.widget_widths?.[id]??defaultConfig.widget_widths?.[id]??"full";
 return <><div style={{display:"flex",alignItems:"center",justifyContent:"space-between",gap:12,marginBottom:12}}><small>{loading?"Loading dashboard layout…":layout?"Dashboard layout v"+layout.version_no:"Default dashboard layout"}</small>{admin&&layout&&!draft&&<button type="button" className="secondary-button" onClick={()=>setDraft({widget_order:[...config.widget_order],visible_widgets:[...config.visible_widgets],widget_widths:{...config.widget_widths}})}>Customize dashboard</button>}</div>
 {error&&<p role="alert">{error}</p>}
 {admin&&draft&&<section className="panel" style={{marginBottom:16}}><h2>Administrator dashboard layout</h2><p>Show or hide widget groups, move them up or down and select width. Hiding widgets does not delete data or change access permissions. Changes are versioned and audited.</p>
 {draft.widget_order.map((id,i)=><div key={id} style={{display:"flex",alignItems:"center",gap:10,flexWrap:"wrap",borderTop:"1px solid #e7ebf1",padding:8}}><label style={{flex:"1 1 220px"}}><input type="checkbox" checked={draft.visible_widgets.includes(id)} disabled={busy} onChange={e=>setDraft(d=>d?{...d,visible_widgets:e.target.checked?[...d.visible_widgets,id]:d.visible_widgets.filter(x=>x!==id)}:d)}/> {names[id]}</label><label>Width <select value={width(draft,id)} disabled={busy} onChange={e=>setDraft(d=>d?{...d,widget_widths:{...d.widget_widths,[id]:e.target.value as Width}}:d)}><option value="full">Full</option><option value="half">Half</option></select></label><button type="button" className="secondary-button" disabled={busy||i===0} onClick={()=>move(id,-1)}>Move up</button><button type="button" className="secondary-button" disabled={busy||i===all.length-1} onClick={()=>move(id,1)}>Move down</button></div>)}
 <div style={{display:"flex",gap:10,flexWrap:"wrap",marginTop:12}}><button type="button" className="secondary-button" disabled={busy||!draft.visible_widgets.length} onClick={()=>void save()}>{busy?"Saving…":"Save dashboard layout"}</button><button type="button" className="secondary-button" disabled={busy} onClick={()=>setDraft(defaultConfig)}>Restore default</button><button type="button" className="secondary-button" disabled={busy} onClick={()=>setDraft(null)}>Cancel</button></div>{!draft.visible_widgets.length&&<p role="alert">Keep at least one widget visible.</p>}{history.length>0&&<div><h3>Recent layout versions</h3>{history.map(h=><p key={h.version_no}>v{h.version_no} · {new Date(h.changed_at).toLocaleString()}</p>)}</div>}</section>}
 <div style={{display:"grid",gridTemplateColumns:"repeat(auto-fit,minmax(min(100%,360px),1fr))",gap:16,alignItems:"start"}}>{config.widget_order.filter(id=>config.visible_widgets.includes(id)).map(id=><div key={id} style={{minWidth:0,gridColumn:width(config,id)==="full"?"1 / -1":undefined}}>{widgets[id]}</div>)}</div></>;
}
