"use client";
import {useEffect,useState,type FormEvent} from "react";
import {createClient} from "@/lib/supabase/client";
import CrScheduleProposals from "./cr-schedule-proposals";
import CrStageApprovals from "./cr-stage-approvals";
type Row=Record<string,unknown>;
type Choice={id:string;name:string};
const str=(v:unknown)=>String(v??"");
const active=(r:{effective_to:string|null},now:string)=>!r.effective_to||Date.parse(r.effective_to)>Date.parse(now);
export default function ChangeRequestEditor({projectId,record,onClose,onSaved}:{projectId:string;record?:Row;onClose:()=>void;onSaved:()=>void}){
 const [uid,setUid]=useState("");
 const [pm,setPM]=useState(false);
 const [admin,setAdmin]=useState(false);
 const [finance,setFinance]=useState(false);
 const [team,setTeam]=useState<Choice[]>([]);
 const [managers,setManagers]=useState<Choice[]>([]);
 const [versions,setVersions]=useState<Choice[]>([]);
 const [contracts,setContracts]=useState<Choice[]>([]);
 const [contractsError,setContractsError]=useState("");
 const [variation,setVariation]=useState<Row|null>(null);
 const [withdraw,setWithdraw]=useState(false),[withdrawReason,setWithdrawReason]=useState("");
 const [version,setVersion]=useState(str(record?.workflow_version_id));
 const [dimensions,setDimensions]=useState<Row[]>([]);
 const [impacts,setImpacts]=useState<Row[]>([]);
 const [history,setHistory]=useState<Row[]>([]);
 const [action,setAction]=useState("");
 const [busy,setBusy]=useState(false);
 const [loading,setLoading]=useState(true);
 const [error,setError]=useState("");
 const [notice,setNotice]=useState("");
 const [reload,setReload]=useState(0);
 const [dimensionError,setDimensionError]=useState("");
 const [dimensionsLoading,setDimensionsLoading]=useState(false);
 const draft=!record||record.status==="draft";
 useEffect(()=>{let live=true;async function load(){
 try{
 const s=createClient(),a=await s.auth.getClaims(),u=a.data?.claims?.sub;
 if(a.error||!u)throw Error("Authentication required");
 const now=new Date().toISOString();
 const [roles,members,people,templates,vs]=await Promise.all([
 s.from("user_global_role_assignments").select("role_code,effective_to").eq("user_id",u).eq("status","active").lte("effective_from",now),
 s.from("project_memberships").select("project_role,effective_to").eq("project_id",projectId).eq("user_id",u).eq("status","active").lte("effective_from",now),
 s.rpc("get_project_team_directory",{p_project_id:projectId}),
 s.from("ppm_workflow_templates").select("id,template_name,project_id,is_global").eq("module_code","change_request").eq("is_active",true),
 s.from("ppm_workflow_template_versions").select("id,template_id,version_no,effective_to").eq("status","published").lte("effective_from",now)
 ]);
 if(roles.error||members.error||templates.error||vs.error)throw Error("Authorization or configuration unavailable");
 if(!live)return;
 const r=(roles.data??[]).filter(x=>active(x,now)),m=(members.data??[]).filter(x=>active(x,now));
 setUid(u);setPM(m.some(x=>x.project_role==="project_manager"));setAdmin(r.some(x=>x.role_code==="platform_admin"));setFinance(r.some(x=>x.role_code==="finance_admin")||m.some(x=>x.project_role==="finance"));
 const contractResult=await s.from("project_contracts").select("id,contract_reference,contract_title").eq("project_id",projectId).order("contract_reference").limit(200);
 if(!live)return;
 if(contractResult.error)setContractsError("Contract options are unavailable.");else setContracts((contractResult.data??[]).map(c=>({id:c.id,name:c.contract_reference+" · "+c.contract_title})));
 if(record?.contract_variation_id){const v=await s.from("project_contract_variations").select("id,variation_reference,status,amount_delta,currency_code").eq("project_id",projectId).eq("id",str(record.contract_variation_id)).maybeSingle();if(live){if(v.error)setContractsError("Linked variation could not be loaded.");else setVariation(v.data);}}
 const t=(people.data??[]) as Row[];
 setTeam(Array.from(new Map(t.map(x=>[str(x.user_id),{id:str(x.user_id),name:str(x.display_name)||str(x.user_id)}])).values()));
 setManagers(t.filter(x=>x.project_role==="project_manager").map(x=>({id:str(x.user_id),name:str(x.display_name)||str(x.user_id)})));
 setVersions((vs.data??[]).filter(x=>active(x,now)).flatMap(x=>{const template=(templates.data??[]).find(t=>t.id===x.template_id&&(t.project_id===projectId||(t.project_id===null&&t.is_global)));return template?[{id:x.id,name:template.template_name+" · v"+x.version_no}]:[];}));
 if(record){
 const [i,h]=await Promise.all([s.from("project_change_request_impacts").select("impact_dimension,assessment_status,impact_summary,not_applicable_reason,cost_delta,currency_code,schedule_impact_days").eq("project_id",projectId).eq("change_request_id",str(record.id)),s.from("project_change_request_history").select("event_code,from_status,to_status,event_reason,created_at").eq("project_id",projectId).eq("change_request_id",str(record.id)).order("created_at",{ascending:false}).limit(100)]);
 if(i.error||h.error)throw Error("Change Request history or impacts unavailable");
 if(live){setImpacts(i.data??[]);setHistory(h.data??[]);}
 }
 }catch(e){if(live)setError(e instanceof Error?e.message:"Unable to load Change Request");}finally{if(live)setLoading(false);}
 }void load();return()=>{live=false;};},[projectId,record,reload]);
 useEffect(()=>{let live=true;setDimensions([]);setDimensionError("");if(!version){setDimensionsLoading(false);return;}setDimensionsLoading(true);async function load(){try{const r=await createClient().from("ppm_workflow_impact_dimensions").select("dimension_code,dimension_label,is_required").eq("workflow_version_id",version).order("sequence_no");if(!live)return;if(r.error)setDimensionError("Assessment dimensions could not be loaded.");else setDimensions(r.data??[]);}catch{if(live)setDimensionError("Assessment dimensions unavailable.");}finally{if(live)setDimensionsLoading(false);}}void load();return()=>{live=false;};},[version]);
 const canManage=pm||admin;
 const canAssess=canManage||finance;
 const canSubmit=!!record&&draft&&(record.requested_by===uid||pm);
 const canDecide=record?.status==="submitted"&&pm&&record.assigned_to===uid&&record.requested_by!==uid;
 const canImplement=!!record&&["accepted","in_implementation"].includes(str(record.status))&&(canManage||record.implementation_owner_id===uid);
 const canVerify=record?.status==="implemented"&&canManage;
 const canClose=record?.status==="verified"&&canManage;
 async function saveDraft(e:FormEvent<HTMLFormElement>){e.preventDefault();if(busy||!canManage||!draft)return;const f=new FormData(e.currentTarget),g=(k:string)=>str(f.get(k)).trim();setBusy(true);setError("");try{
 const s=createClient();const values={title:g("title"),description:g("description"),justification:g("justification"),assigned_to:g("manager")||null,workflow_version_id:version||null,contract_id:record?.contract_variation_id||contractsError?record?.contract_id??null:g("contract")||null};
 if(!values.title||!values.description||!values.justification)throw Error("Complete all required fields.");
 if(record&&impacts.length&&version!==record.workflow_version_id)throw Error("The configuration cannot be changed after impact rows have been saved.");
 const r=record?await s.from("project_change_requests").update(values).eq("project_id",projectId).eq("id",str(record.id)).eq("status","draft").select("id").maybeSingle():await s.from("project_change_requests").insert({...values,project_id:projectId,cr_reference:g("reference"),requested_by:uid}).select("id").single();
 if(r.error||!r.data)throw Error(r.error?.message??"No draft saved.");onSaved();
 }catch(e){setError(e instanceof Error?e.message:"Draft not saved.");}finally{setBusy(false);}}
 async function saveImpact(e:FormEvent<HTMLFormElement>,dimension:string){e.preventDefault();if(!record||busy||!draft||!canAssess||version!==record.workflow_version_id)return;const f=new FormData(e.currentTarget),g=(k:string)=>str(f.get(k)).trim(),status=g("assessment");setBusy(true);setError("");setNotice("");try{
 const amount=g("cost"),days=g("days"),currency=g("currency").toUpperCase();
 if(status==="assessed"&&!g("summary"))throw Error("Enter assessment summary.");
 if(status==="not_applicable"&&!g("na"))throw Error("Explain why this dimension does not apply.");
 if(status==="assessed"&&amount&&(!Number.isFinite(Number(amount))||(Number(amount)!==0&&!/^[A-Z]{3}$/.test(currency))))throw Error("Provide a valid cost and currency.");
 if(status==="assessed"&&days&&!Number.isInteger(Number(days)))throw Error("Schedule impact must be a whole number of days.");
 const r=await createClient().from("project_change_request_impacts").upsert({project_id:projectId,change_request_id:record.id,impact_dimension:dimension,assessment_status:status,impact_summary:status==="assessed"?g("summary"):null,not_applicable_reason:status==="not_applicable"?g("na"):null,cost_delta:status==="assessed"&&amount?Number(amount):null,currency_code:status==="assessed"&&currency?currency:null,schedule_impact_days:status==="assessed"&&days?Number(days):null},{onConflict:"change_request_id,impact_dimension"}).select("id").single();
 if(r.error||!r.data)throw Error(r.error?.message??"Assessment not saved.");setNotice("Assessment saved.");setReload(x=>x+1);
 }catch(e){setError(e instanceof Error?e.message:"Assessment not saved.");}finally{setBusy(false);}}
 async function transition(e:FormEvent<HTMLFormElement>){e.preventDefault();if(busy||!record)return;const f=new FormData(e.currentTarget),reason=str(f.get("reason")).trim();setError("");setBusy(true);try{
 const s=createClient(),id=record.id;let r;
 if(action==="submit"&&canSubmit)r=await s.rpc("submit_project_change_request",{p_change_request_id:id,p_reason:reason||null});
 else if(["accept","reject"].includes(action)&&canDecide)r=await s.rpc("decide_project_change_request",{p_change_request_id:id,p_decision:action,p_reason:reason});
 else if(action==="implement"&&canImplement)r=await s.rpc("update_project_change_request_implementation",{p_change_request_id:id,p_implementation_owner_id:canManage?str(f.get("owner"))||null:record.implementation_owner_id,p_implementation_due_date:canManage?str(f.get("due"))||null:record.implementation_due_date,p_implementation_status:str(f.get("implementation")),p_reason:reason});
 else if(action==="verify"&&canVerify)r=await s.rpc("verify_project_change_request",{p_change_request_id:id,p_verification_evidence:reason});
 else if(action==="close"&&canClose)r=await s.rpc("close_project_change_request",{p_change_request_id:id,p_closure_evidence:reason});
 else throw Error("Select an authorized action.");
 if(r.error||!r.data)throw Error(r.error?.message??"Action not confirmed.");onSaved();
 }catch(e){setError(e instanceof Error?e.message:"Action failed.");}finally{setBusy(false);}}
 async function createVariation(){if(!record||!draft||!canManage||!record.contract_id||busy)return;setBusy(true);setError("");try{const r=await createClient().rpc("create_change_request_contract_variation",{p_change_request_id:record.id});if(r.error||!r.data)throw Error(r.error?.message??"Variation creation not confirmed.");onSaved();}catch(e){setError(e instanceof Error?e.message:"Variation creation failed.");}finally{setBusy(false);}}
 async function withdrawVariation(e:FormEvent<HTMLFormElement>){e.preventDefault();if(!record||!draft||!canManage||!record.contract_variation_id||busy||withdrawReason.trim().length<8)return;setBusy(true);setError("");try{const r=await createClient().rpc("withdraw_cr_draft_variation",{p_change_request_id:record.id,p_reason:withdrawReason.trim()});if(r.error||!r.data)throw Error(r.error?.message??"Withdrawal not confirmed.");onSaved();}catch(e){setError(e instanceof Error?e.message:"Withdrawal failed.");}finally{setBusy(false);}}
 const opts=canSubmit?[["submit","Submit for configured review"]]:canDecide?[["accept","Accept change"],["reject","Reject change"]]:canImplement?[["implement","Update implementation"]]:canVerify?[["verify","Verify implementation"]]:canClose?[["close","Close change request"]]:[];
 const requiredComplete=dimensions.some(d=>d.is_required)&&dimensions.filter(d=>d.is_required).every(d=>impacts.some(i=>i.impact_dimension===d.dimension_code&&["assessed","not_applicable"].includes(str(i.assessment_status))));
 return <section style={{margin:"20px 0"}}><h3>{record?"Change Request · "+str(record.cr_reference):"Register Change Request"}</h3>
 {loading&&<p role="status">Loading configuration and permissions…</p>}{error&&<p role="alert">{error}</p>}{notice&&<p role="status">{notice}</p>}
 {!loading&&draft&&canManage&&<form onSubmit={saveDraft} style={{display:"grid",gap:10,maxWidth:640}}><fieldset disabled={busy} style={{display:"grid",gap:10,border:0,padding:0}}>
 {!record&&<label>Reference <input name="reference" required/></label>}<label>Title <input name="title" defaultValue={str(record?.title)} required/></label><label>Description <textarea name="description" defaultValue={str(record?.description)} required/></label><label>Justification <textarea name="justification" defaultValue={str(record?.justification)} required/></label>
 <label>Responsible PM <select name="manager" defaultValue={str(record?.assigned_to)}><option value="">Not assigned</option>{managers.map(m=><option key={m.id} value={m.id}>{m.name}</option>)}</select></label>
 <label>Impact configuration <select value={version} disabled={impacts.length>0} onChange={e=>setVersion(e.target.value)}><option value="">Not configured</option>{versions.map(v=><option key={v.id} value={v.id}>{v.name}</option>)}</select></label>
 <label>Contract <select name="contract" disabled={!!record?.contract_variation_id||!!contractsError} defaultValue={str(record?.contract_id)}><option value="">Not linked</option>{!!record?.contract_id&&!contracts.some(c=>c.id===record.contract_id)&&<option value={str(record.contract_id)}>Existing linked contract</option>}{contracts.map(c=><option key={c.id} value={c.id}>{c.name}</option>)}</select></label>{contractsError&&<p role="alert">{contractsError}</p>}
 {!versions.length&&<p>No published effective impact configuration exists. A draft may be saved; submission requires configuration.</p>}
 </fieldset><button className="secondary-button" type="submit" disabled={busy}>Save draft</button></form>}
 {record&&<><p><strong>Status:</strong> {str(record.status)} · {str(record.title)}</p><p>{str(record.description)}</p><p>Justification: {str(record.justification)}</p>
 <h4>Impact assessment</h4>{dimensionError&&<p role="alert">{dimensionError}</p>}{dimensionsLoading&&<p>Loading dimensions…</p>}{!dimensionsLoading&&!dimensions.length&&<p>No assessment dimensions visible.</p>}
 {dimensions.map(d=>{const i=impacts.find(x=>x.impact_dimension===d.dimension_code);return <form key={str(d.dimension_code)+":"+reload} onSubmit={e=>saveImpact(e,str(d.dimension_code))} style={{display:"grid",gap:6,borderTop:"1px solid #ddd",padding:12,maxWidth:640}}><strong>{str(d.dimension_label)}{d.is_required?" (required)":""}</strong>
 <fieldset disabled={busy||!draft||!canAssess||version!==record.workflow_version_id} style={{display:"grid",gap:6,border:0,padding:0}}><label>Assessment <select name="assessment" defaultValue={str(i?.assessment_status)||"not_assessed"}><option value="not_assessed">Not assessed</option><option value="assessed">Assessed</option><option value="not_applicable">Not applicable</option></select></label><label>Impact summary <textarea name="summary" defaultValue={str(i?.impact_summary)}/></label><label>Not applicable reason <textarea name="na" defaultValue={str(i?.not_applicable_reason)}/></label><label>Cost delta <input name="cost" type="number" step="0.01" defaultValue={str(i?.cost_delta)}/></label><label>Currency <input name="currency" maxLength={3} defaultValue={str(i?.currency_code)}/></label><label>Schedule impact (days) <input name="days" type="number" step={1} defaultValue={str(i?.schedule_impact_days)}/></label></fieldset>
 {draft&&canAssess&&version===record.workflow_version_id&&<button type="submit" className="secondary-button" disabled={busy}>Save assessment</button>}</form>;})}
 <h4>Contract variation</h4>{record.contract_variation_id?<><p>{variation?str(variation.variation_reference)+" · "+str(variation.amount_delta)+" "+str(variation.currency_code)+" · "+str(variation.status):"Linked variation exists; details not visible."}</p>{draft&&<><p>After revising an assessment, synchronize the linked draft variation before submission. Withdraw the draft variation to correct the contract or currency, or when net impact becomes zero. The withdrawn record is retained as rejected.</p>{canManage&&requiredComplete&&<button type="button" className="secondary-button" disabled={busy} onClick={()=>void createVariation()}>Synchronize draft variation</button>}</>}</>:<><p>For non-zero financial impacts, save a contract and complete all required assessments before creating a linked draft variation. The assigned PM decision applies the approved variation.</p>{draft&&canManage&&!!record.contract_id&&requiredComplete&&version===record.workflow_version_id&&<button type="button" className="secondary-button" disabled={busy} onClick={()=>void createVariation()}>Create linked draft variation</button>}</>}
 {draft&&canManage&&!!record.contract_variation_id&&<div>{!withdraw?<button type="button" className="secondary-button" disabled={busy} onClick={()=>setWithdraw(true)}>Withdraw linked draft variation</button>:<form onSubmit={withdrawVariation} style={{display:"grid",gap:8,maxWidth:640}}><p>Withdrawal is permanent. The original variation remains in the contract history and is excluded from approved totals. A replacement can be created if required.</p><label>Withdrawal reason <textarea required minLength={8} maxLength={1000} value={withdrawReason} onChange={e=>setWithdrawReason(e.target.value)}/></label><button type="submit" className="secondary-button" disabled={busy||withdrawReason.trim().length<8}>Confirm withdrawal</button><button type="button" className="secondary-button" disabled={busy} onClick={()=>setWithdraw(false)}>Cancel</button></form>}</div>}
 <CrScheduleProposals projectId={projectId} record={record} canManage={canManage}/>
 <CrStageApprovals projectId={projectId} record={record} uid={uid} admin={admin} team={team} onChanged={onSaved}/>
 <h4>Workflow history</h4>{history.map((h,i)=><p key={i}>{str(h.created_at)} · {str(h.event_code)} · {str(h.event_reason)}</p>)}{!history.length&&<p>No visible workflow events.</p>}
 {!loading&&opts.length>0&&<form onSubmit={transition} style={{display:"grid",gap:10,maxWidth:640}}><label>Action <select required value={action} onChange={e=>setAction(e.target.value)}><option value="">Select action</option>{opts.map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
 {action==="submit"&&(!requiredComplete||!record.assigned_to)&&<p>Assign the responsible PM and complete every required impact assessment before submission.</p>}
 {action==="implement"&&<>{canManage&&<><label>Implementation owner <select name="owner" defaultValue={str(record.implementation_owner_id)}><option value="">Not assigned</option>{team.map(t=><option key={t.id} value={t.id}>{t.name}</option>)}</select></label><label>Due date <input name="due" type="date" defaultValue={str(record.implementation_due_date)}/></label></>}<label>Implementation status <select name="implementation" defaultValue={str(record.implementation_status)||"not_started"}>{["not_started","in_progress","blocked","completed"].map(x=><option key={x} value={x}>{x.replaceAll("_"," ")}</option>)}</select></label></>}
 <label>Reason / evidence <textarea name="reason" required={action!=="submit"} minLength={action==="submit"?undefined:8} maxLength={2000}/></label><button type="submit" className="secondary-button" disabled={busy||!action||(action==="submit"&&(!requiredComplete||!record.assigned_to||version!==record.workflow_version_id||dimensionsLoading))}>Confirm action</button></form>}
 {record.status==="submitted"&&record.requested_by===uid&&<p>A requester cannot decide their own CR.</p>}
 </>}
 <button type="button" className="secondary-button" disabled={busy} onClick={onClose}>Close</button></section>;
}
