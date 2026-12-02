"use client";
import {useEffect,useState} from "react";
import {useRouter} from "next/navigation";
import {createClient} from "@/lib/supabase/client";
type Item={id:string;project_id:string|null;event_code:string;severity:string;title:string;message:string;is_read:boolean;read_at:string|null;requires_acknowledgement:boolean;acknowledged_at:string|null;expires_at:string|null;created_at:string};
type Filter="all"|"unread"|"acknowledge";
const SIZE=25;
export default function NotificationCentre({projects}:{projects:{id:string;name:string}[]}){
 const router=useRouter();
 const [filter,setFilter]=useState<Filter>("all"),[page,setPage]=useState(0),[items,setItems]=useState<Item[]>([]),[total,setTotal]=useState<number|null>(null),[loading,setLoading]=useState(true),[error,setError]=useState(""),[busy,setBusy]=useState(""),[revision,setRevision]=useState(0),[uid,setUid]=useState("");
 useEffect(()=>{let live=true;setLoading(true);setError("");setItems([]);setTotal(null);async function load(){try{const s=createClient();const a=await s.auth.getClaims();const u=a.data?.claims?.sub;if(a.error||!u)throw Error("Authentication required.");
 let q=s.from("ppm_user_notifications").select("id,project_id,event_code,severity,title,message,is_read,read_at,requires_acknowledgement,acknowledged_at,expires_at,created_at",{count:"exact"}).eq("recipient_user_id",u);
 if(filter==="unread")q=q.eq("is_read",false);if(filter==="acknowledge")q=q.eq("requires_acknowledgement",true).is("acknowledged_at",null);
 const r=await q.order("created_at",{ascending:false}).order("id").range(page*SIZE,(page+1)*SIZE-1);if(r.error)throw r.error;
 if(live){setItems(r.data??[]);setTotal(r.count);setUid(u);}
 }catch(e){if(live)setError(typeof e==="object"&&e!==null&&"message" in e?String(e.message):"Inbox unavailable.");}finally{if(live)setLoading(false);}}void load();return()=>{live=false;};},[filter,page,revision]);
 async function update(item:Item,ack:boolean){if(busy||!uid)return;setBusy(item.id);setError("");try{
 const s=createClient();let q=s.from("ppm_user_notifications").update(ack?{acknowledged_at:new Date().toISOString(),is_read:true}:{is_read:!item.is_read}).eq("id",item.id).eq("recipient_user_id",uid).eq("is_read",item.is_read);
 if(ack)q=q.eq("requires_acknowledgement",true).is("acknowledged_at",null);
 const r=await q.select("id").single();if(r.error)throw r.error;setRevision(x=>x+1);router.refresh();
 }catch(e){setError(typeof e==="object"&&e!==null&&"message" in e?String(e.message):"Action failed.");}finally{setBusy("");}}
 return <section className="panel"><div className="panel-heading"><h2>Your notification inbox</h2><button type="button" className="secondary-button" disabled={loading||!!busy} onClick={()=>{setRevision(x=>x+1);router.refresh();}}>Refresh</button></div>
 <p>Only notifications assigned to your account are shown. Reading and acknowledgement are separate actions; acknowledgement is permanent. Expired entries remain visible for reference.</p>
 <label>Show <select value={filter} disabled={!!busy} onChange={e=>{setFilter(e.target.value as Filter);setPage(0);}}><option value="all">All</option><option value="unread">Unread</option><option value="acknowledge">Awaiting acknowledgement</option></select></label>
 {error&&<p role="alert">{error}</p>}{loading&&<p role="status">Loading inbox…</p>}{!loading&&!error&&!items.length&&<p>No notifications visible for this filter.</p>}
 {items.map(item=><article key={item.id} style={{padding:"16px 0",borderTop:"1px solid #dce3eb"}}><h3>{item.title}</h3><p><strong>{item.severity}</strong> · {item.is_read?"Read":"Unread"} · {new Date(item.created_at).toLocaleString()}{item.expires_at&&Date.parse(item.expires_at)<Date.now()?" · Expired":""}</p><p>{item.project_id?(projects.find(p=>p.id===item.project_id)?.name??"Project details not visible"):"General notification"} · {item.event_code}</p><p style={{whiteSpace:"pre-wrap",overflowWrap:"anywhere"}}>{item.message}</p>{item.requires_acknowledgement&&<p>{item.acknowledged_at?"Acknowledged "+new Date(item.acknowledged_at).toLocaleString():"Acknowledgement required"}</p>}
 <div style={{display:"flex",gap:8,flexWrap:"wrap"}}><button type="button" className="secondary-button" disabled={!!busy} onClick={()=>void update(item,false)}>{item.is_read?"Mark unread":"Mark read"}</button>{item.requires_acknowledgement&&!item.acknowledged_at&&<button type="button" className="secondary-button" disabled={!!busy} onClick={()=>void update(item,true)}>Acknowledge</button>}</div></article>)}
 {(page>0||(total??0)>SIZE)&&<div style={{display:"flex",alignItems:"center",gap:12}}><button type="button" className="secondary-button" disabled={page===0||loading||!!busy} onClick={()=>setPage(p=>p-1)}>Previous</button><span>Page {page+1} · {total??"Unknown"} notifications</span><button type="button" className="secondary-button" disabled={loading||!!busy||total===null||(page+1)*SIZE>=total} onClick={()=>setPage(p=>p+1)}>Next</button></div>}
 </section>;
}
