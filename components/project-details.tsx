"use client";
import { useEffect, useState } from "react";
import { createClient } from "@/lib/supabase/client";
import ScheduleEditor from "./schedule-editor";
import WorkflowAction from "./workflow-action";
import ChangeRequestEditor from "./change-request-editor";
import RiskEditor from "./risk-editor";
import CommercialEditor,{commercialTables} from "./commercial-editor";
import PaymentWorkflow from "./payment-workflow";
import GovernanceEditor,{governanceTables,governanceFields} from "./governance-editor";
import GovernanceAction from "./governance-action";
import DocumentVersions from "./document-versions";

type Column = [field:string,label:string];
type Source = {title:string;table?:string;columns:Column[];order?:string;rpc?:boolean;topRisks?:boolean};
const scheduleColumns:Column[]=[["baseline_start_date","Original baseline start"],["approved_revised_start_date","Approved revised start"],["forecast_start_date","Forecast start"],["actual_start_date","Actual start"],["baseline_due_date","Original baseline due"],["approved_revised_due_date","Approved revised due"],["forecast_due_date","Forecast due"],["actual_due_date","Actual due"],["progress_percent","Progress (%)"],["status","Status"]];
const modules:Record<string,Source[]>={
 "Schedule & Activities":[{title:"Schedule activities",table:"project_activities",order:"activity_code",columns:[["activity_code","Code"],["name","Activity"],...scheduleColumns]}],
 "Milestones":[{title:"Milestone tracker",table:"project_milestones",order:"milestone_code",columns:[["milestone_code","Code"],["name","Milestone"],...scheduleColumns]},{title:"Rebaseline requests",table:"project_milestone_rebaseline_requests",order:"requested_at",columns:[["request_reference","Reference"],["proposed_start_date","Proposed start"],["proposed_due_date","Proposed due"],["reason","Reason"],["status","Status"],["decision_reason","Decision reason"]]}],
 "Deliverables":[{title:"Deliverable tracker",table:"contract_deliverables",order:"deliverable_code",columns:[["deliverable_code","Code"],["name","Deliverable"],["baseline_submission_date","Baseline submission"],["approved_revised_submission_date","Revised submission"],["forecast_submission_date","Forecast submission"],["actual_submission_date","Actual submission"],["forecast_acceptance_date","Forecast acceptance"],["acceptance_status","PM acceptance"],["accepted_at","Accepted at"]]}],
 "Change Requests":[{title:"Change request register",table:"project_change_requests",order:"cr_reference",columns:[["cr_reference","Reference"],["title","Change request"],["priority","Priority"],["status","Decision status"],["target_decision_at","Decision due"],["implementation_status","Implementation"],["implementation_due_date","Implementation due"]]}],
 "Contract":[{title:"Contract register",table:"project_contracts",order:"contract_reference",columns:[["contract_reference","Reference"],["contract_title","Contract"],["status","Status"],["signed_date","Signed"],["contractual_end_date","Contractual end"],["scope_summary","Scope"],["payment_terms","Payment terms"],["currency_code","Currency"],["original_contract_value","Original value"]]},{title:"Contract variations",table:"project_contract_variations",order:"variation_reference",columns:[["variation_reference","Reference"],["title","Variation"],["status","Status"],["amount_delta","Value change"],["currency_code","Currency"],["effective_date","Effective date"]]}],
 "Finance":[{title:"Financial terms",table:"project_financial_terms",columns:[["currency_code","Currency"],["original_contract_value","Original value"],["approved_variations","Approved variations"],["revised_contract_value","Revised value"],["tax_rate","Tax rate"],["retention_rate","Retention rate"],["payment_terms","Payment terms"]]}],
 "Payments":[{title:"Outstanding invoice balances",table:"project_invoice_balances",order:"invoice_reference",columns:[["invoice_reference","Reference"],["currency_code","Currency"],["total_amount","Total"],["applied_amount","Allocated"],["outstanding_amount","Outstanding"],["is_settled","Settled"]]},{title:"Invoices",table:"project_invoices",order:"invoice_reference",columns:[["invoice_reference","Reference"],["status","Status"],["issue_date","Issued"],["due_date","Due"],["currency_code","Currency"],["total_amount","Total"],["approved_at","Approved at"],["approval_reason","Approval reason"],["corrected_at","Correction date"],["correction_reason","Correction reason"]]},{title:"Cash transactions",table:"project_cash_transactions",order:"transaction_reference",columns:[["transaction_reference","Reference"],["transaction_type","Type"],["status","Status"],["transaction_date","Date"],["currency_code","Currency"],["amount","Amount"],["confirmed_at","Confirmed at"],["confirmation_reason","Confirmation reason"],["corrected_at","Correction date"],["correction_reason","Correction reason"]]},{title:"Confirmed cash reconciliation",table:"project_cash_reconciliation",order:"transaction_reference",columns:[["transaction_reference","Reference"],["transaction_type","Type"],["currency_code","Currency"],["transaction_date","Date"],["amount","Confirmed amount"],["applied_amount","Allocated"],["unallocated_amount","Unallocated"]]},{title:"Payment allocation history",table:"invoice_payment_allocations",order:"allocation_date",columns:[["invoice_id","Invoice ID"],["cash_transaction_id","Cash transaction ID"],["allocated_amount","Allocated amount"],["allocation_date","Date"],["status","Status"],["allocation_reason","Allocation reason"],["reversed_at","Reversed at"],["reversal_reason","Reversal reason"]]}],
 "Risks":[{title:"Top 5 scored risks without a resolution date",table:"project_risks",topRisks:true,columns:[["risk_reference","Reference"],["title","Risk"],["risk_score","Configured score"],["status","Status"],["review_date","Review date"],["is_escalated","Escalated"]]},{title:"Risk register",table:"project_risks",order:"risk_reference",columns:[["risk_reference","Reference"],["title","Risk"],["probability_level","Probability"],["impact_level","Impact"],["risk_score","Configured score"],["status","Status"],["mitigation_plan","Mitigation"],["review_date","Review date"],["target_resolution_date","Target resolution"],["resolved_date","Actual resolution"],["trend","Trend"],["is_escalated","Escalated"]]}],
 "Licenses":[{title:"License register",table:"project_licenses",order:"license_reference",columns:[["license_reference","Reference"],["license_name","License"],["provider","Provider"],["quantity","Quantity"],["expiry_date","Expiry"],["renewal_notice_date","Renewal notice"],["status","Status"]]}],
 "Team":[{title:"Project team directory",rpc:true,columns:[["display_name","Team member"],["project_role","Role"],["job_title","Job title"]]}],
 "Weekly Updates":[{title:"Weekly updates",table:"project_weekly_updates",order:"week_start",columns:[["week_start","Week start"],["week_end","Week end"],["status","Status"],["overall_progress_percent","Progress (%)"],["reported_health_status","PM-reported health"],["reported_health_reason","Health reason"],["achievements","Achievements"],["issues_and_blockers","Issues / blockers"],["decisions_required","Decisions required"]]}],
 "Documents":[{title:"Document register",table:"project_documents",order:"document_date",columns:[["title","Document"],["category","Category"],["classification","Classification"],["document_date","Date"],["status","Status"]]}],
 "Decisions":[{title:"Management decisions",table:"project_management_decisions",order:"decision_reference",columns:[["decision_reference","Reference"],["title","Decision"],["priority","Priority"],["status","Status"],["required_by_date","Required by"],["decision_text","Decision outcome"]]}]
};
const groups=[["Delivery",["Schedule & Activities","Milestones","Deliverables","Change Requests"]],["Commercial",["Contract","Finance","Payments"]],["Governance & Resources",["Risks","Licenses","Team","Weekly Updates","Documents","Decisions"]]] as const;
type Row=Record<string,unknown>;
const PAGE=25;

export default function ProjectDetails({projectId,initialTab,initialRecordId}:{projectId:string;initialTab?:string;initialRecordId?:string}){
 const [tab,setTab]=useState(initialTab&&modules[initialTab]?initialTab:"Schedule & Activities");
 const [focus,setFocus]=useState(initialRecordId??"");
 const [phase,setPhase]=useState("Loading…");
 const [refresh,setRefresh]=useState(0);
 useEffect(()=>{
   let live=true;
   async function load(){
     try{
       const supabase=createClient();
       const a=await supabase.from("project_lifecycle_assignments").select("current_phase_id,status").eq("project_id",projectId).eq("status","active").maybeSingle();
       if(!live)return;
       if(a.error){setPhase("Unavailable");return;}
       if(!a.data?.current_phase_id){setPhase("Not assigned or not visible");return;}
       const p=await supabase.from("project_lifecycle_phases").select("phase_name").eq("id",a.data.current_phase_id).maybeSingle();
       if(live)setPhase(p.error?"Unavailable":p.data?.phase_name??"Not visible");
     }catch{if(live)setPhase("Unavailable");}
   }
   void load();return ()=>{live=false;};
 },[projectId]);
 return <div style={{marginTop:24}}>
   <p><strong>Current project phase:</strong> {phase}</p>
   <div style={{display:"grid",gap:12,margin:"16px 0"}}>
    {groups.map(([group,items])=><div key={group}><strong>{group}</strong><div role="group" aria-label={group} style={{display:"flex",flexWrap:"wrap",gap:8,marginTop:6}}>{items.map(item=><button type="button" key={item} className="secondary-button" aria-pressed={tab===item} style={{fontWeight:tab===item?700:400,borderColor:tab===item?"#0d9488":undefined}} onClick={()=>{setTab(item);setFocus("");}}>{item}</button>)}</div></div>)}
   </div>
   <h2>{tab}</h2><p>Operational records · actions and visibility controlled by your assigned permissions.</p>
   {tab==="Payments"&&<PaymentWorkflow key={projectId+":"+refresh} projectId={projectId} onChanged={()=>setRefresh(r=>r+1)}/>}
   {focus&&<p>Selected record from portfolio register. <button type="button" className="secondary-button" onClick={()=>setFocus("")}>Show all records</button></p>}
   {modules[tab].map((source,index)=><Records key={projectId+":"+source.title+":"+refresh+":"+(index===0?focus:"")} projectId={projectId} source={source} focusId={index===0?focus:undefined} onChanged={()=>setRefresh(r=>r+1)}/>)}
 </div>;
}
function Records({projectId,source,focusId,onChanged}:{projectId:string;source:Source;focusId?:string;onChanged:()=>void}){
 const [page,setPage]=useState(0);
 const [rows,setRows]=useState<Row[]>([]);
 const [total,setTotal]=useState<number|null>(null);
 const [state,setState]=useState<"loading"|"ready"|"error">("loading");
 const [revision,setRevision]=useState(0);
 const kind=source.table==="project_activities"?"activity":source.table==="project_milestones"?"milestone":null;
 const [canManage,setCanManage]=useState(false);
 const commercial=commercialTables.includes(source.table??"");
 const finance=commercial&&source.table!=="project_contracts";
 const [commercialOpen,setCommercialOpen]=useState(false);
 const [commercialRecord,setCommercialRecord]=useState<Row|undefined>(undefined);
 const commercialEditable=source.table==="project_invoices"||source.table==="project_cash_transactions";
 const governance=governanceTables.includes(source.table??"");
 const governanceEditable=["project_licenses","project_weekly_updates","project_management_decisions"].includes(source.table??"");
 const [governanceEditor,setGovernanceEditor]=useState<{record?:Row}|null>(null);
 const governed=source.table==="project_weekly_updates"||source.table==="project_management_decisions";
 const documents=source.table==="project_documents";
 const [documentRecord,setDocumentRecord]=useState<Row|null>(null);
 const [governanceAction,setGovernanceAction]=useState<Row|null>(null);
 const isCR=source.table==="project_change_requests";
 const isRisk=source.table==="project_risks"&&!source.topRisks;
 const [riskEditor,setRiskEditor]=useState<{record?:Row}|null>(null);
 const [crEditor,setCREditor]=useState<{record?:Row}|null>(null);
 const workflow=source.table==="project_milestone_rebaseline_requests"?"rebaseline":source.table==="contract_deliverables"?"deliverable":null;
 const [workflowRecord,setWorkflowRecord]=useState<Row|null>(null);
 const [editor,setEditor]=useState<{mode:"create"|"edit"|"rebaseline";record?:Row}|null>(null);
 const [notice,setNotice]=useState("");
 useEffect(()=>{
   let live=true;setCanManage(false);
   if(!kind&&!isCR&&!isRisk&&!commercial&&!governance)return;
   async function check(){try{
     const supabase=createClient();const a=await supabase.auth.getClaims();const uid=a.data?.claims?.sub;if(a.error||!uid)return;
     const now=new Date().toISOString();
     const [roles,members]=await Promise.all([
       supabase.from("user_global_role_assignments").select("effective_to").eq("user_id",uid).in("role_code",finance?["platform_admin","finance_admin"]:["platform_admin"]).eq("status","active").lte("effective_from",now),
       supabase.from("project_memberships").select("effective_to").eq("user_id",uid).eq("project_id",projectId).eq("project_role",finance?"finance":"project_manager").eq("status","active").lte("effective_from",now)
     ]);
     if(live&&!roles.error&&!members.error)setCanManage([...(roles.data??[]),...(members.data??[])].some(r=>!r.effective_to||Date.parse(r.effective_to)>Date.parse(now)));
   }catch{if(live)setCanManage(false);}}
   void check();return ()=>{live=false;};
 },[projectId,kind,isCR,isRisk,commercial,finance,governance]);
 useEffect(()=>{
   let live=true;
   setState("loading");setRows([]);setTotal(null);
   async function load(){
     try{
       const supabase=createClient();
       if(source.rpc){
         const r=await supabase.rpc("get_project_team_directory",{p_project_id:projectId});
         if(!live)return;
         if(r.error){setState("error");return;}
         const data=(r.data??[]) as Row[];
         setTotal(data.length);setRows(data.slice(page*PAGE,(page+1)*PAGE));
       }else{
         if(source.topRisks){
           const r=await supabase.from("project_risks").select(source.columns.map(c=>c[0]).join(",")).eq("project_id",projectId).is("resolved_date",null).not("risk_score","is",null).order("risk_score",{ascending:false,nullsFirst:false}).order("id",{ascending:true}).limit(5);
           if(!live)return;if(r.error){setState("error");return;}setRows((r.data??[]) as unknown as Row[]);setTotal(r.data?.length??0);setState("ready");return;
         }
         let query=supabase.from(source.table!).select([...new Set([...source.columns.map(c=>c[0]),...(kind?["id","updated_at"]:[]),...(governanceEditable?["id","updated_at",...governanceFields(source.table!)]:[]),...(documents?["id","created_by"]:[]),...(governed?["workflow_reason",...(source.table==="project_weekly_updates"?["submitted_by","reviewed_by","submitted_at","reviewed_at"]:["requested_by","decided_by","decided_at"])]:[]),...(source.table==="project_invoices"?["id","updated_at","submission_date","subtotal_amount","tax_amount","retention_amount","description"]:source.table==="project_cash_transactions"?["id","payer_payee","bank_reference","notes"]:[]),...(isRisk?["id","updated_at","description","category","cause","consequence","response_strategy","contingency_plan","owner_user_id","identified_date"]:[]),...(isCR?["id","description","justification","requested_by","assigned_to","workflow_version_id","implementation_owner_id","contract_id","contract_variation_id"]:[]),...(workflow==="rebaseline"?["id","requested_by"]:workflow==="deliverable"?["id","status","owner_user_id","reviewer_user_id"]:[])])].join(","),{count:"exact"}).eq("project_id",projectId);
         if(focusId)query=query.eq("id",focusId);
         const r=await query.order(source.order??"id",{ascending:true}).order(source.table==="project_invoice_balances"?"invoice_id":"id",{ascending:true}).range(page*PAGE,(page+1)*PAGE-1);
         if(!live)return;
         if(r.error){setState("error");return;}
         setRows((r.data??[]) as unknown as Row[]);setTotal(r.count);
       }
       setState("ready");
     }catch{if(live)setState("error");}
   }
   void load();return ()=>{live=false;};
 },[projectId,source,page,revision,kind,workflow,isCR,isRisk,governanceEditable,governed,documents,focusId]);
 return <section style={{margin:"20px 0"}}>
   <div className="panel-heading"><h3>{source.title}</h3>{governance&&canManage&&!governanceEditor&&<button type="button" className="secondary-button" onClick={()=>setGovernanceEditor({})}>Register record</button>}{commercial&&canManage&&!commercialOpen&&<button type="button" className="secondary-button" onClick={()=>{setCommercialRecord(undefined);setCommercialOpen(true);}}>Register record</button>}{isRisk&&canManage&&!riskEditor&&<button type="button" className="secondary-button" onClick={()=>setRiskEditor({})}>Add risk</button>}{isCR&&canManage&&!crEditor&&<button type="button" className="secondary-button" onClick={()=>setCREditor({})}>Add change request</button>}{kind&&canManage&&!editor&&<button type="button" className="secondary-button" onClick={()=>{setNotice("");setEditor({mode:"create"});}}>Add {kind}</button>}<button type="button" className="secondary-button" onClick={()=>setRevision(r=>r+1)}>Refresh</button></div>
   {notice&&<p role="status">{notice}</p>}
   {kind&&canManage&&editor&&<ScheduleEditor key={editor.mode+String(editor.record?.id??"new")} projectId={projectId} kind={kind} mode={editor.mode} record={editor.record} onCancel={()=>setEditor(null)} onSaved={()=>{setNotice(editor.mode==="rebaseline"?"Rebaseline request submitted.":"Record saved.");setEditor(null);onChanged();}}/>}
   {workflow&&workflowRecord&&<WorkflowAction key={String(workflowRecord.id)} mode={workflow} projectId={projectId} record={workflowRecord} onClose={()=>setWorkflowRecord(null)} onSaved={()=>{setWorkflowRecord(null);onChanged();}}/>}
   {isCR&&crEditor&&<ChangeRequestEditor projectId={projectId} record={crEditor.record} onClose={()=>setCREditor(null)} onSaved={()=>{setCREditor(null);onChanged();}}/>}
   {isRisk&&canManage&&riskEditor&&<RiskEditor key={String(riskEditor.record?.id??"new")} projectId={projectId} record={riskEditor.record} onClose={()=>setRiskEditor(null)} onSaved={()=>{setRiskEditor(null);onChanged();}}/>}
   {source.topRisks&&<p>Ranked by the configured database score. Risks with missing scores are excluded, not treated as low risk.</p>}
   {commercial&&canManage&&commercialOpen&&<CommercialEditor table={source.table!} projectId={projectId} record={commercialRecord} onClose={()=>setCommercialOpen(false)} onSaved={()=>{setCommercialOpen(false);onChanged();}}/>}
   {governance&&canManage&&governanceEditor&&<GovernanceEditor key={String(governanceEditor.record?.id??"new")} table={source.table!} projectId={projectId} record={governanceEditor.record} onClose={()=>setGovernanceEditor(null)} onSaved={()=>{setGovernanceEditor(null);onChanged();}}/>}
   {governed&&governanceAction&&<GovernanceAction key={String(governanceAction.id)} table={source.table!} projectId={projectId} record={governanceAction} onClose={()=>setGovernanceAction(null)} onSaved={()=>{setGovernanceAction(null);onChanged();}}/>}
   {documents&&documentRecord&&<DocumentVersions key={String(documentRecord.id)} projectId={projectId} record={documentRecord} onClose={()=>setDocumentRecord(null)}/>}
   {state==="loading"&&<p role="status">Loading authorized records…</p>}
   {state==="error"&&<p role="alert">Records could not be loaded. Access may be restricted or the service unavailable.</p>}
   {state==="ready"&&rows.length===0&&<p>No records visible to your account. This does not indicate that no records exist.</p>}
   {state==="ready"&&rows.length>0&&<div style={{overflowX:"auto"}}><table style={{width:"100%",borderCollapse:"collapse",textAlign:"left"}}><thead><tr>{source.columns.map(([field,label])=><th key={field} scope="col" style={{padding:10,verticalAlign:"top"}}>{label}</th>)}{((kind&&canManage)||workflow||isCR||(isRisk&&canManage)||(commercialEditable&&canManage)||(governanceEditable&&canManage)||documents)&&<th scope="col">Actions</th>}</tr></thead><tbody>{rows.map((record,i)=><tr key={i} style={{borderTop:"1px solid #e7ebf1"}}>{source.columns.map(([field])=><td key={field} style={{padding:10,verticalAlign:"top",minWidth:90,whiteSpace:"pre-wrap",overflowWrap:"anywhere"}}>{record[field]===null||record[field]===undefined||record[field]===""?(field==="risk_score"?"Not calculated":"Not reported"):String(record[field])}</td>)}{kind&&canManage&&<td style={{padding:10}}><button type="button" className="secondary-button" disabled={!!editor} onClick={()=>{setNotice("");setEditor({mode:"edit",record});}}>Edit</button>{kind==="milestone"&&<button type="button" className="secondary-button" disabled={!!editor} onClick={()=>{setNotice("");setEditor({mode:"rebaseline",record});}}>Request rebaseline</button>}</td>}{workflow&&<td style={{padding:10}}><button type="button" className="secondary-button" disabled={!!workflowRecord} onClick={()=>setWorkflowRecord(record)}>{workflow==="rebaseline"?"Review request":"Submission & acceptance"}</button></td>}{isCR&&<td style={{padding:10}}><button type="button" className="secondary-button" disabled={!!crEditor} onClick={()=>setCREditor({record})}>Open change request</button></td>}{governanceEditable&&canManage&&<td style={{padding:10}}>{(source.table==="project_licenses"||(source.table==="project_weekly_updates"&&["draft","returned"].includes(String(record.status)))||(source.table==="project_management_decisions"&&record.status==="open"))&&<button type="button" className="secondary-button" disabled={!!governanceEditor||!!governanceAction} onClick={()=>setGovernanceEditor({record})}>Edit</button>}{governed&&<button type="button" className="secondary-button" disabled={!!governanceEditor||!!governanceAction} onClick={()=>setGovernanceAction(record)}>Workflow</button>}</td>}{documents&&<td style={{padding:10}}><button type="button" className="secondary-button" disabled={!!documentRecord} onClick={()=>setDocumentRecord(record)}>Versions & files</button></td>}{commercialEditable&&canManage&&<td style={{padding:10}}>{((source.table==="project_invoices"&&record.status==="draft")||(source.table==="project_cash_transactions"&&record.status==="pending"))&&<button type="button" className="secondary-button" disabled={commercialOpen} onClick={()=>{setCommercialRecord(record);setCommercialOpen(true);}}>Edit</button>}</td>}{isRisk&&canManage&&<td style={{padding:10}}><button type="button" className="secondary-button" disabled={!!riskEditor} onClick={()=>setRiskEditor({record})}>Edit risk</button></td>}</tr>)}</tbody></table></div>}
   {state==="ready"&&(page>0||(total??0)>PAGE)&&<div style={{display:"flex",gap:12,alignItems:"center",marginTop:12}}><button type="button" className="secondary-button" disabled={page===0} onClick={()=>setPage(p=>p-1)}>Previous</button><span>Page {page+1} · {total??"Unknown"} visible records</span><button type="button" className="secondary-button" disabled={total!==null?(page+1)*PAGE>=total:rows.length<PAGE} onClick={()=>setPage(p=>p+1)}>Next</button></div>}
 </section>;
}
