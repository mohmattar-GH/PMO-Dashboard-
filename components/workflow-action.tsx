"use client";
import { useEffect, useState, type FormEvent } from "react";
import { createClient } from "@/lib/supabase/client";
type Row=Record<string,unknown>;
type Mode="rebaseline"|"deliverable";
export default function WorkflowAction({mode,projectId,record,onClose,onSaved}:{mode:Mode;projectId:string;record:Row;onClose:()=>void;onSaved:()=>void}){
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState("");
 const [uid,setUid]=useState("");
 const [member,setMember]=useState(false);
 const [pm,setPM]=useState(false);
 const [admin,setAdmin]=useState(false);
 const [loading,setLoading]=useState(true);
 const [submissions,setSubmissions]=useState<Row[]>([]);
 const [reviews,setReviews]=useState<Row[]>([]);
 const [action,setAction]=useState("");
 useEffect(()=>{
   let live=true;
   async function load(){
     try{
       const supabase=createClient();
       const auth=await supabase.auth.getClaims();
       const user=auth.data?.claims?.sub;
       if(auth.error||!user)throw Error("Authentication required");
       const now=new Date().toISOString();
       const [roles,members]=await Promise.all([
         supabase.from("user_global_role_assignments").select("effective_to").eq("user_id",user).eq("role_code","platform_admin").eq("status","active").lte("effective_from",now),
         supabase.from("project_memberships").select("project_role,effective_to").eq("project_id",projectId).eq("user_id",user).eq("status","active").lte("effective_from",now)
       ]);
       if(roles.error||members.error)throw Error("Permissions unavailable");
       if(!live)return;
       const active=(members.data??[]).filter(r=>!r.effective_to||Date.parse(r.effective_to)>Date.parse(now));
       setUid(user);setMember(active.length>0);setPM(active.some(r=>r.project_role==="project_manager"));setAdmin((roles.data??[]).some(r=>!r.effective_to||Date.parse(r.effective_to)>Date.parse(now)));
       if(mode==="deliverable"){
         const [s,r]=await Promise.all([
           supabase.from("contract_deliverable_submissions").select("id,submission_no,submitted_at,status,submission_notes").eq("project_id",projectId).eq("deliverable_id",String(record.id)).order("submission_no",{ascending:false}),
           supabase.from("contract_deliverable_reviews").select("submission_id,outcome,comments,rejection_reason,reviewed_at").eq("project_id",projectId).eq("deliverable_id",String(record.id)).order("reviewed_at",{ascending:false})
         ]);
         if(s.error||r.error)throw Error("Submission history unavailable");
         if(live){setSubmissions(s.data??[]);setReviews(r.data??[]);}
       }
     }catch{if(live)setError("Unable to verify access or retrieve workflow history.");}
     finally{if(live)setLoading(false);}
   }
   void load();return ()=>{live=false;};
 },[projectId,record.id,mode]);
 const latest=submissions[0];
 const canDecide=mode==="rebaseline"&&(admin||pm)&&record.status==="submitted"&&record.requested_by!==uid;
 const canSubmit=mode==="deliverable"&&(pm||(member&&record.owner_user_id===uid))&&["planned","in_progress","changes_required"].includes(String(record.status));
 const canReview=mode==="deliverable"&&(pm||(member&&record.reviewer_user_id===uid))&&record.status==="submitted"&&latest?.status==="submitted";
 const canAccept=mode==="deliverable"&&pm&&record.status==="reviewed"&&record.acceptance_status!=="accepted"&&latest?.status==="reviewed"&&reviews.some(r=>r.submission_id===latest.id&&r.outcome==="accepted");
 async function save(e:FormEvent<HTMLFormElement>){
   e.preventDefault();if(busy||loading)return;
   const fd=new FormData(e.currentTarget);const reason=String(fd.get("reason")??"").trim();const notes=String(fd.get("notes")??"").trim();
   setBusy(true);setError("");
   try{
     const supabase=createClient();
     let result;
     if(mode==="rebaseline"&&canDecide&&["approve","reject"].includes(action)){
       if(reason.length<8){setError("Provide a decision reason of at least eight characters.");return;}
       result=await supabase.rpc("decide_milestone_rebaseline",{p_request_id:record.id,p_decision:action,p_decision_reason:reason});
     }else if(action==="submit"&&canSubmit){
       result=await supabase.rpc("submit_contract_deliverable",{p_deliverable_id:record.id,p_document_id:null,p_document_version_id:null,p_submission_notes:notes||null});
     }else if(canReview&&["accepted","changes_required","rejected"].includes(action)){
       if(action==="rejected"&&reason.length<8){setError("Provide a rejection reason of at least eight characters.");return;}
       result=await supabase.rpc("review_contract_deliverable_submission",{p_submission_id:latest.id,p_outcome:action,p_comments:notes||null,p_rejection_reason:action==="rejected"?reason:null});
     }else if(action==="accept"&&canAccept&&fd.get("confirm")==="yes"){
       result=await supabase.rpc("accept_contract_deliverable",{p_deliverable_id:record.id});
     }else{setError("Choose an authorized action and confirm acceptance when required.");return;}
     if(result.error||!result.data){setError(result.error?.message??"Action was not confirmed.");return;}
     onSaved();
   }catch{setError("Action could not be confirmed. Refresh before retrying.");}
   finally{setBusy(false);}
 }
 const options=canDecide?[["approve","Approve revised baseline"],["reject","Reject request"]]:canSubmit?[["submit","Submit new version"]]:canReview?[["accepted","Accept review (not formal PM acceptance)"],["changes_required","Return for changes"],["rejected","Reject submission"]]:canAccept?[["accept","Formally accept deliverable"]]:[];
 return <section style={{margin:"16px 0"}}>
 <h3>{mode==="rebaseline"?"Rebaseline decision":"Deliverable workflow"} · {String(record.request_reference??record.deliverable_code??"")}</h3>
 {loading&&<p role="status">Checking permissions…</p>}
 {mode==="deliverable"&&!loading&&<><h4>Submission and review history</h4>{submissions.length===0?<p>No submissions visible.</p>:submissions.map(s=><div key={String(s.id)} style={{borderTop:"1px solid #ddd",padding:8}}><strong>Version {String(s.submission_no)} · {String(s.status)}</strong><p>{String(s.submitted_at??"")} · {String(s.submission_notes??"No notes")}</p>{reviews.filter(r=>r.submission_id===s.id).map((r,i)=><p key={i}>Review: {String(r.outcome)} · {String(r.comments??r.rejection_reason??"No comments")}</p>)}</div>)}</>}
 {!loading&&options.length>0&&<form onSubmit={save} style={{display:"grid",gap:10,maxWidth:600}}>
 <label>Action <select required value={action} onChange={e=>setAction(e.target.value)} disabled={busy}><option value="">Select action</option>{options.map(([v,l])=><option value={v} key={v}>{l}</option>)}</select></label>
 {(mode==="rebaseline"||action==="rejected")&&<label>Reason <textarea name="reason" minLength={8} required disabled={busy}/></label>}
 {mode==="deliverable"&&action!=="accept"&&<label>Notes / comments <textarea name="notes" maxLength={4000} disabled={busy}/></label>}
 {action==="submit"&&<p>This form submits notes only; document-version attachment is not yet connected.</p>}
 {action==="accept"&&<label><input type="checkbox" name="confirm" value="yes" required disabled={busy}/> I explicitly accept this deliverable as its Project Manager.</label>}
 <button type="submit" className="secondary-button" disabled={busy||!action}>{busy?"Saving…":"Confirm action"}</button>
 </form>}
 {!loading&&options.length===0&&<p>No authorized workflow action is currently available.</p>}
 {error&&<p role="alert">{error}</p>}
 <button type="button" className="secondary-button" disabled={busy} onClick={onClose}>Close</button>
 </section>;
}
