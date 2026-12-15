import assert from "node:assert/strict";
import {randomUUID,randomBytes} from "node:crypto";
import {readFile} from "node:fs/promises";
import {pathToFileURL} from "node:url";
import {createClient} from "@supabase/supabase-js";

const url=process.env.NEXT_PUBLIC_SUPABASE_URL,key=process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,service=process.env.PPM_LOCAL_SERVICE_KEY;
const base="http://127.0.0.1:3000";
if(url!=="http://127.0.0.1:54321"||!key||!service||process.env.PPM_DISPOSABLE_LOCAL!=="1")throw Error("Refusing non-disposable or non-loopback browser test");
const {chromium}=await import(pathToFileURL(process.env.PPM_PLAYWRIGHT_MODULE).href);
const opts={auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false}};
const svc=createClient(url,service,opts);
function ok(r,label){if(r.error)throw Error(label+": "+r.error.message);return r.data;}
async function account(label,role=null){
 const email="ppm-browser-"+randomUUID()+"@example.com",password=randomBytes(24).toString("hex")+"!Aa9";
 const {user}=ok(await svc.auth.admin.createUser({email,password,email_confirm:true}),"local account creation");
 ok(await svc.from("user_profiles").insert({user_id:user.id,display_name:label,is_active:true}),"local profile");
 if(role)ok(await svc.from("user_global_role_assignments").insert({user_id:user.id,role_code:role,reason:"Disposable browser fixture"}),"local role");
 const api=createClient(url,key,opts);
 ok(await api.auth.signInWithPassword({email,password}),"real password sign-in");
 return {id:user.id,email,password,api};
}
const admin=await account("Browser Admin","platform_admin");
const pm=await account("Browser PM");
const viewer=await account("Browser Viewer");
const outsider=await account("Browser Outsider");
const project=ok(await admin.api.rpc("create_project_register_entry",{p_project_code:"BROWSER-LOCAL",p_name:"Browser fixture project",p_client_id:null,p_portfolio_id:null,p_project_manager_id:pm.id,p_team_lead_id:null,p_start_date:null,p_target_end_date:null,p_timezone:"UTC",p_currency_code:"USD"}),"create project");
ok(await admin.api.rpc("manage_ppm_access",{p_action:"grant_project_role",p_payload:{user_id:viewer.id,project_id:project,role_code:"project_viewer"},p_reason:"Disposable viewer fixture"}),"grant viewer");
const doc=ok(await pm.api.from("project_documents").insert({project_id:project,title:"Browser fixture document",category:"test",classification:"project"}).select("id").single(),"create document");
const secret=ok(await pm.api.from("project_documents").insert({project_id:project,title:"Restricted browser finance document",category:"test",classification:"finance"}).select("id").single(),"create finance document");
assert.equal(ok(await outsider.api.from("projects").select("id").eq("id",project),"outsider project scope").length,0);
assert.equal(ok(await viewer.api.from("project_documents").select("id").eq("id",secret.id),"finance document scope").length,0);
const anonymous=createClient(url,key,opts);
const anon=await anonymous.from("projects").select("id").eq("id",project);
assert.ok(anon.error||anon.data.length===0,"anonymous access denied");
console.log("REAL_AUTH_AND_API_SCOPE_PASSED");

const browser=await chromium.launch({headless:true});
async function signIn(page,account){
 await page.goto(base);
 await page.getByLabel("Work email",{exact:true}).fill(account.email);
 await page.getByLabel("Password",{exact:true}).fill(account.password);
 await page.getByRole("button",{name:"Sign in",exact:true}).click();
 await page.getByRole("heading",{name:"Executive Overview",exact:true}).waitFor({timeout:30000});
}
async function nav(page,name){
 await page.getByRole("navigation",{name:"Primary navigation"}).getByRole("button").filter({hasText:name}).click();
 await page.getByRole("heading",{name,exact:true,level:1}).waitFor();
}
try{
 const context=await browser.newContext({acceptDownloads:true,timezoneId:"UTC"});
 const page=await context.newPage();
 const errors=[];page.on("pageerror",e=>errors.push(e.message));
 await signIn(page,admin);
 await nav(page,"Administration");
 await page.getByRole("heading",{name:"User and role administration"}).waitFor();
 await page.getByText("Browser Viewer",{exact:true}).first().waitFor();
 await nav(page,"Configuration");
 await page.getByRole("heading",{name:"Configuration",level:1}).waitFor();
 await nav(page,"Reports & Snapshots");
 await page.getByRole("heading",{name:"Reports & Snapshots",level:1}).waitFor();
 await page.getByRole("button",{name:"Presentation Mode",exact:true}).click();
 await page.getByRole("heading",{name:"CEO Presentation Mode"}).waitFor();
 let pdfFixture;
 for(const [label,magic] of [["Export Excel","PK"],["Export PDF","%PDF-"]]){
   const button=page.getByRole("button",{name:label,exact:true});await button.waitFor();const event=page.waitForEvent("download",{timeout:60000});await button.click({timeout:30000});const download=await event;const data=await readFile(await download.path());assert.equal(data.subarray(0,magic.length).toString(),magic,label+" binary");if(label==="Export PDF")pdfFixture=data;
 }

 // U25: the existing SQL integration suite leaves a finalized disposable
 // snapshot. Read it through the real authenticated presentation UI.
 const historical=ok(await admin.api.from("portfolio_snapshot_index").select("id,reporting_cycle_id").eq("snapshot_status","finalized").order("generated_at",{ascending:false}).limit(1).single(),"historical fixture");
 const historicalCycle=ok(await admin.api.from("reporting_cycles").select("cycle_code,as_of_date").eq("id",historical.reporting_cycle_id).single(),"historical cycle");
 await page.locator(".presentation-controls select").selectOption(historical.id);
 await page.getByText("Finalized snapshot "+historical.id,{exact:true}).waitFor({timeout:30000});
 assert.ok((await page.locator(".presentation-meta").innerText()).includes(historicalCycle.cycle_code));
 assert.ok((await page.locator(".presentation-meta").innerText()).includes(historicalCycle.as_of_date));
 await page.getByRole("heading",{name:"Historical executive summary",exact:true}).waitFor();
 assert.equal(await page.getByText("Include authorized financial indicators",{exact:true}).count(),0,"historical finance opt-in unavailable");
 await page.getByRole("button",{name:"Next section",exact:true}).click();
 await page.getByRole("button",{name:"Previous section",exact:true}).click();
 await page.getByRole("heading",{name:"Historical executive summary",exact:true}).waitFor();
 for(const [label,magic] of [["Export Excel","PK"],["Export PDF","%PDF-"]]){
   const event=page.waitForEvent("download",{timeout:60000});
   await page.getByRole("button",{name:label,exact:true}).click();
   const data=await readFile(await (await event).path());assert.equal(data.subarray(0,magic.length).toString(),magic,"historical "+label);
 }
 await page.getByRole("button",{name:"Toggle fullscreen",exact:true}).click();
 await page.waitForFunction(()=>!!document.fullscreenElement||document.body.innerText.includes("Browser fullscreen unavailable")||document.body.innerText.includes("Browser fullscreen was not permitted."));
 if(await page.evaluate(()=>!!document.fullscreenElement)){
   await page.getByRole("button",{name:"Toggle fullscreen",exact:true}).click();
   await page.waitForFunction(()=>!document.fullscreenElement);
   console.log("UAT_PRESENTATION_FULLSCREEN_PASSED");
 }else console.log("UAT_PRESENTATION_FULLSCREEN_FALLBACK_CONFIRMED");
 console.log("UAT_HISTORICAL_PRESENTATION_AND_EXPORT_PASSED");
 await page.getByRole("button",{name:"Exit presentation",exact:true}).click();

 // U24: exercise real browser -> local Edge Function -> database workflow.
 // The prior SQL fixture superseded its config; publish a new synthetic one
 // using the established service-only governance RPC in this disposable stack.
 const snapshotReason="Disposable snapshot browser acceptance";
 const cfg=(p_action,p_payload)=>svc.rpc("manage_reporting_configuration",{p_actor_user_id:admin.id,p_action,p_payload,p_reason:snapshotReason});
 const draftConfig=ok(await cfg("create_draft",{scope_type:"global",configuration_code:"BROWSER-SNAPSHOT",name:"Browser snapshot regression",effective_from:new Date(Date.now()-86400000).toISOString()}),"snapshot configuration draft");
 const cfgId=draftConfig.version.id;
 ok(await cfg("save_draft_rules",{configuration_version_id:cfgId,dimensions:[{dimension_code:"delivery",name:"Delivery",weight:1}],kpis:[{dimension_code:"delivery",kpi_code:"milestone_count",name:"Milestone count",calculation_method:"count",formula_template:"count_v1",parameters:{source:"milestones"},weight:1}]}),"snapshot configuration rules");
 for(const action of ["submit","approve","publish"])ok(await cfg(action,{configuration_version_id:cfgId}),"snapshot configuration "+action);
 ok(await pm.api.from("project_milestones").insert({project_id:project,milestone_code:"SNAPSHOT-BEFORE",name:"Before closure"}).select("id").single(),"preclosure milestone");
 const now=new Date(),day=now.toISOString().slice(0,10),startDay=new Date(now.getTime()-6*86400000).toISOString().slice(0,10),cutoff=new Date(now.getTime()-60000).toISOString().slice(0,16);
 const cycleCode="BROWSER-SNAPSHOT-UAT";
 const payloadCycle={cycle_code:cycleCode,period_start:startDay,period_end:day,as_of_date:day,cutoff_at:cutoff+":00Z",timezone:"UTC",reason:snapshotReason};
 const endpoint=url+"/functions/v1/weekly-reporting-snapshots";
 const anonymousResponse=await fetch(endpoint,{method:"POST",headers:{apikey:key,"Content-Type":"application/json"},body:JSON.stringify({action:"create_cycle",...payloadCycle})});
 assert.equal(anonymousResponse.status,401,"anonymous edge action denied");
 const rejected=await outsider.api.functions.invoke("weekly-reporting-snapshots",{body:{action:"create_cycle",...payloadCycle}});
 assert.ok(rejected.error,"outsider edge action denied");assert.equal(rejected.error.context?.status,403,"outsider authorization response");
 const panel=page.locator("section").filter({has:page.getByRole("heading",{name:"Weekly reporting cycles",exact:true})});
 await panel.getByRole("button",{name:"Create cycle",exact:true}).click();
 const form=panel.locator("form").filter({has:page.locator('input[name="code"]')});
 for(const [name,value] of Object.entries({code:cycleCode,start:startDay,end:day,asof:day,cutoff,timezone:"UTC"}))await form.locator('input[name="'+name+'"]').fill(value);
 await form.locator('textarea[name="reason"]').fill(snapshotReason);
 const createResponse=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==="POST");
 await form.getByRole("button",{name:"Create reporting cycle",exact:true}).click();
 const createdResponse=await createResponse;assert.ok(createdResponse.ok(),"create cycle Edge HTTP "+createdResponse.status());
 await panel.getByText("Reporting cycle created.",{exact:true}).waitFor({timeout:30000});
 const createdCycle=ok(await admin.api.from("reporting_cycles").select("id,status").eq("cycle_code",cycleCode).single(),"created reporting cycle");
 assert.equal(createdCycle.status,"open");
 const cycleSelect=panel.locator("label").filter({hasText:/^Reporting cycle/}).locator("select");
 await cycleSelect.selectOption(createdCycle.id);
 async function snapshotAction(label,action){
   const button=panel.getByRole("button",{name:label,exact:true});await button.waitFor();
   await panel.getByRole("textbox",{name:"Reason",exact:true}).fill(snapshotReason);
   await panel.getByRole("checkbox",{name:"I confirm the selected reporting action."}).check();
   const response=page.waitForResponse(r=>r.url()===endpoint&&r.request().method()==="POST");
   await button.click();
   const received=await response;assert.ok(received.ok(),action+" Edge HTTP "+received.status()+" "+(received.ok()?"":await received.text()));
   await panel.getByText(action.replaceAll("_"," ")+" completed.",{exact:true}).waitFor({timeout:30000});
 }
 await snapshotAction("Close selected cycle","close_cycle");
 const closed=ok(await admin.api.from("reporting_cycles").select("status,closed_at").eq("id",createdCycle.id).single(),"closed cycle");
 assert.equal(closed.status,"closed");assert.ok(closed.closed_at);
 ok(await pm.api.from("project_milestones").insert({project_id:project,milestone_code:"SNAPSHOT-AFTER",name:"After closure"}).select("id").single(),"postclosure milestone");
 ok(await cfg("supersede",{configuration_version_id:cfgId}),"supersede captured configuration after closure");
 await snapshotAction("Build selected cycle snapshot","build_snapshot");
 const built=ok(await admin.api.from("portfolio_snapshot_index").select("id,snapshot_status,source_watermark").eq("reporting_cycle_id",createdCycle.id).single(),"built snapshot");
 assert.equal(built.snapshot_status,"building");assert.equal(built.source_watermark,closed.closed_at);
 const captured=ok(await admin.api.from("snapshot_config_links").select("configuration_version_id").eq("portfolio_snapshot_id",built.id),"captured lineage");
 assert.ok(captured.some(l=>l.configuration_version_id===cfgId),"superseded configuration retained");
 const projectSnapshot=ok(await admin.api.from("project_snapshot_index").select("id").eq("portfolio_snapshot_id",built.id).eq("project_id",project).single(),"captured project");
 const metric=ok(await admin.api.from("snapshot_metric_values").select("numeric_value,configuration_version_id").eq("project_snapshot_id",projectSnapshot.id).eq("kpi_code","milestone_count").single(),"captured milestone KPI");
 assert.equal(Number(metric.numeric_value),1,"postclosure milestone excluded");assert.equal(metric.configuration_version_id,cfgId);
 await snapshotAction("Finalize selected snapshot","finalize_snapshot");
 const finalized=ok(await admin.api.from("portfolio_snapshot_index").select("snapshot_status").eq("id",built.id).single(),"finalized snapshot");
 assert.equal(finalized.snapshot_status,"finalized");
 assert.equal(ok(await admin.api.from("reporting_cycles").select("status").eq("id",createdCycle.id).single(),"snapshotted cycle").status,"snapshotted");
 const fixtureRow=panel.getByRole("row").filter({hasText:"Browser fixture project"});
 await fixtureRow.getByRole("button",{name:"KPI results",exact:true}).click();
 await panel.getByRole("heading",{name:"Stored KPI results",exact:true}).waitFor();
 await panel.getByText("milestone_count",{exact:true}).waitFor();
 assert.match(await panel.getByText("milestone_count",{exact:true}).locator("..").innerText(),/milestone_count.*1/);
 assert.ok((await svc.from("snapshot_metric_values").update({numeric_value:99}).eq("project_snapshot_id",projectSnapshot.id).eq("kpi_code","milestone_count").select("id")).error,"finalized metric immutable even via service fixture");
 const duplicate=await admin.api.functions.invoke("weekly-reporting-snapshots",{body:{action:"build_snapshot",reporting_cycle_id:createdCycle.id,reason:snapshotReason}});
 assert.ok(duplicate.error,"duplicate build denied");
 assert.equal(ok(await outsider.api.from("portfolio_snapshot_index").select("id").eq("id",built.id),"outsider snapshot scope").length,0);
 const csvEvent=page.waitForEvent("download",{timeout:30000});await panel.getByRole("button",{name:"Export snapshot CSV",exact:true}).click();const csv=await readFile(await (await csvEvent).path(),"utf8");
 assert.ok(csv.includes(built.id)&&csv.includes(createdCycle.id)&&csv.includes(project),"snapshot CSV contains historical identity");
 await panel.getByRole("button",{name:"Presentation view",exact:true}).click();
 // Presentation mode removes the Weekly reporting cycles heading; scope by the new heading.
 const presentationPanel=page.locator("section").filter({has:page.getByRole("heading",{name:"Executive reporting presentation",exact:true})});
 await presentationPanel.getByRole("heading",{name:"Executive reporting presentation",exact:true}).waitFor();
 await presentationPanel.getByText(cycleCode,{exact:true}).waitFor();
 await presentationPanel.getByRole("button",{name:"Exit presentation",exact:true}).click();
 await panel.getByRole("heading",{name:"Snapshot details",exact:true}).waitFor();
 console.log("UAT_SNAPSHOT_BROWSER_EDGE_CLOSURE_LINEAGE_FINALIZATION_PASSED");

 await nav(page,"Projects Register");
 await page.getByRole("button",{name:"Browser fixture project",exact:true}).click();

 // U15/U16: exercise the financial action UI using real authenticated browser
 // requests. Fixtures are created through the authenticated API, never service role.
 const invoice=ok(await admin.api.from("project_invoices").insert({project_id:project,invoice_reference:"UAT-INV-100",currency_code:"USD",subtotal_amount:100,total_amount:100}).select("id").single(),"draft invoice");
 const receipt=ok(await admin.api.from("project_cash_transactions").insert({project_id:project,transaction_reference:"UAT-CASH-80",transaction_type:"payment",transaction_date:"2026-11-01",currency_code:"USD",amount:80}).select("id").single(),"pending receipt");
 const foreign=ok(await admin.api.from("project_cash_transactions").insert({project_id:project,transaction_reference:"UAT-EUR-80",transaction_type:"payment",transaction_date:"2026-11-01",currency_code:"EUR",amount:80}).select("id").single(),"foreign currency receipt");
 ok(await admin.api.from("project_cash_transactions").update({status:"confirmed",confirmation_reason:"Disposable currency isolation test"}).eq("id",foreign.id).select("id").single(),"confirm foreign currency");
 await page.getByRole("button",{name:"Payments",exact:true}).click();
 const controls=page.getByRole("heading",{name:"Financial transaction controls",exact:true}).locator("..");
 await controls.getByRole("heading",{name:"Financial transaction controls",exact:true}).waitFor();
 // Wrapped select labels can include option text in their accessible names.
 // Match the leading label text and target the actual form control.
 const reason="Disposable commercial regression";
 async function transact(action,{invoiceId,cashId,allocationId,amount}={},errorPattern){
   await controls.locator("label").filter({hasText:/^Action\b/}).locator("select").selectOption(action);
   if(invoiceId)await controls.locator("label").filter({hasText:/^Invoice\b/}).locator("select").selectOption(invoiceId);
   if(cashId)await controls.locator("label").filter({hasText:/^Cash transaction\b/}).locator("select").selectOption(cashId);
   if(allocationId)await controls.locator("label").filter({hasText:/^Active allocation\b/}).locator("select").selectOption(allocationId);
   if(amount)await controls.locator("label").filter({hasText:/^Allocation amount\b/}).locator("input").fill(String(amount));
   await controls.locator("label").filter({hasText:/^Reason\b/}).locator("textarea").fill(reason);
   await controls.getByRole("checkbox").check();
   await controls.getByRole("button",{name:"Execute action",exact:true}).click();
   if(errorPattern){
     const alert=controls.getByRole("alert");
     await alert.waitFor({timeout:30000});
     assert.match(await alert.innerText(),errorPattern);
   }else{
     // Successful actions remount the controls and clear the reason.
     await controls.locator("label").filter({hasText:/^Reason\b/}).locator("textarea").waitFor({timeout:30000});
     await page.waitForFunction(()=>Array.from(document.querySelectorAll("textarea")).some(t=>t.closest("section")?.querySelector("h3")?.textContent==="Financial transaction controls"&&t.value===""),null,{timeout:30000});
     assert.equal(await controls.getByRole("alert").count(),0);
   }
 }
 await transact("approve",{invoiceId:invoice.id});
 await transact("confirm",{cashId:receipt.id});
 const approved=ok(await admin.api.from("project_invoices").select("status,approved_by,approved_at,approval_reason,total_amount").eq("id",invoice.id).single(),"approved invoice");
 assert.equal(approved.status,"approved");assert.equal(approved.approved_by,admin.id);assert.ok(approved.approved_at);assert.equal(approved.approval_reason,reason);
 const confirmed=ok(await admin.api.from("project_cash_transactions").select("status,confirmed_by,confirmed_at,confirmation_reason,amount").eq("id",receipt.id).single(),"confirmed receipt");
 assert.equal(confirmed.status,"confirmed");assert.equal(confirmed.confirmed_by,admin.id);assert.ok(confirmed.confirmed_at);assert.equal(confirmed.confirmation_reason,reason);
 await controls.locator("label").filter({hasText:/^Action\b/}).locator("select").selectOption("allocate");
 await controls.locator("label").filter({hasText:/^Invoice\b/}).locator("select").selectOption(invoice.id);
 assert.equal(await controls.locator("label").filter({hasText:/^Cash transaction\b/}).locator("select").locator("option").filter({hasText:"UAT-EUR-80"}).count(),0,"foreign currency hidden by selector");
 const mismatch=await admin.api.rpc("allocate_invoice_cash",{p_project_id:project,p_invoice_id:invoice.id,p_cash_transaction_id:foreign.id,p_amount:1,p_reason:reason});
 assert.ok(mismatch.error,"cross-currency allocation denied by database");
 await transact("allocate",{invoiceId:invoice.id,cashId:receipt.id,amount:40});
 const balance=ok(await admin.api.from("project_invoice_balances").select("applied_amount,outstanding_amount").eq("invoice_id",invoice.id).single(),"invoice reconciliation");
 assert.equal(Number(balance.applied_amount),40);assert.equal(Number(balance.outstanding_amount),60);
 const cashBalance=ok(await admin.api.from("project_cash_reconciliation").select("applied_amount,unallocated_amount").eq("id",receipt.id).single(),"cash reconciliation");
 assert.equal(Number(cashBalance.applied_amount),40);assert.equal(Number(cashBalance.unallocated_amount),40);
 const allocation=ok(await admin.api.from("invoice_payment_allocations").select("id,status,allocated_amount").eq("invoice_id",invoice.id).single(),"allocation history");
 assert.equal(allocation.status,"active");assert.equal(Number(allocation.allocated_amount),40);
 assert.equal(ok(await viewer.api.from("project_invoices").select("id").eq("id",invoice.id),"viewer finance scope").length,0);
 assert.ok((await viewer.api.rpc("allocate_invoice_cash",{p_project_id:project,p_invoice_id:invoice.id,p_cash_transaction_id:receipt.id,p_amount:1,p_reason:reason})).error,"viewer allocation denied");
 await transact("cancel_invoice",{invoiceId:invoice.id},/reverse active allocations/i);
 await transact("correct_cash",{cashId:receipt.id},/reverse active allocations/i);
 await transact("reverse",{allocationId:allocation.id});
 const reversed=ok(await admin.api.from("invoice_payment_allocations").select("status,allocated_amount,reversal_reason,reversed_by").eq("id",allocation.id).single(),"reversed allocation history");
 assert.equal(reversed.status,"reversed");assert.equal(Number(reversed.allocated_amount),40);assert.equal(reversed.reversed_by,admin.id);assert.equal(reversed.reversal_reason,reason);
 await transact("cancel_invoice",{invoiceId:invoice.id});
 await transact("correct_cash",{cashId:receipt.id});
 const correctedInvoice=ok(await admin.api.from("project_invoices").select("status,total_amount,approved_by,approved_at,approval_reason,correction_reason,corrected_by").eq("id",invoice.id).single(),"cancelled invoice history");
 assert.equal(correctedInvoice.status,"cancelled");assert.equal(Number(correctedInvoice.total_amount),100);assert.equal(correctedInvoice.approved_by,approved.approved_by);assert.equal(correctedInvoice.approved_at,approved.approved_at);assert.equal(correctedInvoice.approval_reason,approved.approval_reason);assert.equal(correctedInvoice.corrected_by,admin.id);assert.equal(correctedInvoice.correction_reason,reason);
 const correctedCash=ok(await admin.api.from("project_cash_transactions").select("status,amount,confirmed_by,confirmed_at,confirmation_reason,correction_reason,corrected_by").eq("id",receipt.id).single(),"reversed cash history");
 assert.equal(correctedCash.status,"reversed");assert.equal(Number(correctedCash.amount),80);assert.equal(correctedCash.confirmed_by,confirmed.confirmed_by);assert.equal(correctedCash.confirmed_at,confirmed.confirmed_at);assert.equal(correctedCash.confirmation_reason,confirmed.confirmation_reason);assert.equal(correctedCash.corrected_by,admin.id);assert.equal(correctedCash.correction_reason,reason);
 assert.equal(ok(await admin.api.from("project_invoice_balances").select("invoice_id").eq("invoice_id",invoice.id),"cancelled balance exclusion").length,0);
 assert.equal(ok(await admin.api.from("project_cash_reconciliation").select("id").eq("id",receipt.id),"reversed cash exclusion").length,0);
 console.log("BROWSER_COMMERCIAL_RECONCILIATION_AND_CORRECTIONS_PASSED");
 await page.getByRole("button",{name:"Documents",exact:true}).click();
 const row=page.getByRole("row").filter({hasText:"Browser fixture document"});
 await row.getByRole("button",{name:"Versions & files"}).click();
 const payload=Buffer.from("Disposable authenticated document transfer.\n");
 await page.getByLabel("New version").setInputFiles({name:"browser-test.txt",mimeType:"text/plain",buffer:payload});
 await page.getByRole("button",{name:"Upload new version",exact:true}).click();
 await page.getByText("Document version 1 uploaded and finalized.",{exact:true}).waitFor({timeout:30000});
 const dlEvent=page.waitForEvent("download",{timeout:30000});await page.getByRole("button",{name:"Download",exact:true}).click();const download=await dlEvent;assert.deepEqual(await readFile(await download.path()),payload);
 const version=ok(await admin.api.from("project_document_versions").select("storage_path,status").eq("document_id",doc.id).single(),"version verification");
 assert.equal(version.status,"uploaded");
 assert.ok((await outsider.api.storage.from("project-documents").download(version.storage_path)).error,"outsider file access denied");
 const viewerFile=ok(await viewer.api.storage.from("project-documents").download(version.storage_path),"authorized viewer file download");
 assert.deepEqual(Buffer.from(await viewerFile.arrayBuffer()),payload);
 assert.ok((await viewer.api.storage.from("project-documents").upload(version.storage_path,payload,{contentType:"text/plain",upsert:true})).error,"overwrite denied");

 // U21: upload an actual PDF generated by the live export above, then force
 // a Storage request failure locally and verify that pending cannot download
 // or finalize until the original uploader records the failed reservation.
 assert.ok(pdfFixture?.length>0,"generated PDF fixture");
 await page.getByLabel("New version").setInputFiles({name:"browser-test.pdf",mimeType:"application/pdf",buffer:pdfFixture});
 await page.getByRole("button",{name:"Upload new version",exact:true}).click();
 await page.getByText("Document version 2 uploaded and finalized.",{exact:true}).waitFor({timeout:30000});
 const pdfRow=page.locator("article").filter({hasText:"v2 · browser-test.pdf"});
 const pdfDownload=page.waitForEvent("download",{timeout:30000});
 await pdfRow.getByRole("button",{name:"Download",exact:true}).click();
 assert.deepEqual(await readFile(await (await pdfDownload).path()),pdfFixture,"PDF roundtrip bytes");
 const pattern=u=>u.origin===url&&u.pathname.startsWith("/storage/v1/object/project-documents/")&&u.pathname.endsWith("/interrupted.txt");
 let interruptedRequests=0;
 await page.route(pattern,async route=>{
   if(route.request().method()==="POST"){interruptedRequests++;await route.abort("failed");}
   else await route.continue();
 });
 try{
   await page.getByLabel("New version").setInputFiles({name:"interrupted.txt",mimeType:"text/plain",buffer:Buffer.from("Synthetic interrupted upload")});
   await page.getByRole("button",{name:"Upload new version",exact:true}).click();
   await page.getByRole("alert").filter({hasText:/A pending version may remain/}).waitFor({timeout:30000});
   assert.ok(interruptedRequests>0,"expected actual interrupted Storage POST");
 }finally{await page.unroute(pattern);}
 const interrupted=page.locator("article").filter({hasText:"v3 · interrupted.txt"});
 await interrupted.getByRole("button",{name:"Retry finalization",exact:true}).waitFor();
 await page.getByRole("alert").filter({hasText:/A pending version may remain/}).waitFor();
 const reservation=ok(await admin.api.from("project_document_versions").select("id,status,storage_path").eq("document_id",doc.id).eq("version_number",3).single(),"interrupted reservation");
 assert.equal(reservation.status,"pending");
 assert.ok((await admin.api.storage.from("project-documents").download(reservation.storage_path)).error,"pending object not downloadable");

 assert.equal(await interrupted.getByRole("button",{name:"Download",exact:true}).count(),0);
 await interrupted.getByRole("button",{name:"Retry finalization",exact:true}).click();
 await page.getByRole("alert").filter({hasText:/Uploaded document object must exist before finalization/i}).waitFor({timeout:30000});
 assert.equal(ok(await admin.api.from("project_document_versions").select("status").eq("id",reservation.id).single(),"rejected finalization").status,"pending");

 await interrupted.getByRole("button",{name:"Record failure",exact:true}).click();
 await page.getByLabel("Failure reason").fill("Disposable interrupted upload test");
 await page.getByRole("button",{name:"Confirm failed version",exact:true}).click();
 await page.getByText("Failure recorded; reserved version retained.",{exact:true}).waitFor({timeout:30000});
 const failed=ok(await admin.api.from("project_document_versions").select("status,failure_reason,storage_path").eq("document_id",doc.id).eq("version_number",3).single(),"failed reservation retained");
 assert.equal(failed.status,"failed");assert.equal(failed.failure_reason,"Disposable interrupted upload test");
 assert.equal(await interrupted.getByRole("button",{name:"Download",exact:true}).count(),0);
 assert.ok((await admin.api.storage.from("project-documents").download(failed.storage_path)).error,"failed object not downloadable");
 console.log("UAT_PDF_ROUNDTRIP_AND_INTERRUPTED_UPLOAD_PASSED");
 await page.getByRole("button",{name:"Sign out",exact:true}).click();await page.getByRole("button",{name:"Sign in",exact:true}).waitFor();
 assert.deepEqual(errors,[],"browser runtime errors");
 console.log("BROWSER_ADMIN_EXPORT_AND_DOCUMENT_TRANSFER_PASSED");
 const limited=await browser.newContext();
 const vpage=await limited.newPage();
 await signIn(vpage,viewer);
 await nav(vpage,"Projects Register");
 await vpage.getByRole("button",{name:"Browser fixture project",exact:true}).waitFor();
 assert.equal(await vpage.getByRole("button",{name:"Add project",exact:true}).count(),0);
 ok(await admin.api.rpc("manage_ppm_access",{p_action:"deactivate_profile",p_payload:{user_id:viewer.id},p_reason:"Disposable deactivation test"}),"deactivate viewer");
 assert.equal(ok(await viewer.api.from("projects").select("id").eq("id",project),"stale JWT scope").length,0);
 assert.ok((await viewer.api.storage.from("project-documents").download(version.storage_path)).error,"inactive stale JWT file denied");
 await vpage.reload();
 await vpage.getByText("Account access setup is incomplete.",{exact:true}).waitFor();
 assert.equal(await vpage.getByRole("button",{name:"Presentation Mode",exact:true}).count(),0);
 assert.ok(await vpage.getByRole("navigation",{name:"Primary navigation"}).getByRole("button",{name:/Projects Register$/}).isDisabled());
 await limited.close();
 await context.close();
 console.log("BROWSER_DEACTIVATION_AND_STALE_JWT_PASSED");
}finally{await browser.close();}


// Extended UAT API regression. This inherits the strict loopback/disposable guard
// above, uses real Auth sessions, and never writes fixtures to the remote project.
{
 const why="Disposable acceptance regression";
 async function denied(promise,label,pattern){
   const r=await promise;assert.ok(r.error||Array.isArray(r.data)&&r.data.length===0,label+" unexpectedly succeeded");
   if(pattern)assert.match(r.error?.message??"",pattern,label);
 }
 async function one(api,table,columns,id){return ok(await api.from(table).select(columns).eq("id",id).single(),table+" state");}
 const contract=ok(await admin.api.from("project_contracts").insert({project_id:project,contract_reference:"UAT-CONTRACT",contract_title:"Disposable contract",currency_code:"USD",original_contract_value:1000}).select("id").single(),"register contract");
 ok(await admin.api.from("project_financial_terms").insert({project_id:project,currency_code:"USD",original_contract_value:1000}).select("id").single(),"register financial terms");
 const milestone=ok(await pm.api.from("project_milestones").insert({project_id:project,milestone_code:"UAT-M1",name:"Disposable milestone",baseline_start_date:"2027-01-01",baseline_due_date:"2027-01-31",forecast_due_date:"2027-02-02"}).select("id").single(),"register milestone");
 const activity=ok(await pm.api.from("project_activities").insert({project_id:project,milestone_id:milestone.id,activity_code:"UAT-A1",name:"Disposable activity",baseline_start_date:"2027-01-01",baseline_due_date:"2027-01-15",forecast_due_date:"2027-01-17"}).select("id").single(),"register activity");
 assert.equal((await one(pm.api,"project_activities","baseline_due_date,forecast_due_date",activity.id)).forecast_due_date,"2027-01-17");
 const dimensions=["scope","schedule","cost","resources","risk","contractual","licenses","operational_readiness"];
 const wf=ok(await admin.api.rpc("create_ppm_workflow_draft",{p_template_id:null,p_module_code:"change_request",p_template_name:"Disposable eight-impact UAT",p_project_id:project,p_stages:[{stage_code:"review",stage_name:"Review",sequence_no:1,required_role_codes:["project_manager"]},{stage_code:"accepted",stage_name:"Accepted",sequence_no:2,is_terminal:true,decision_outcome:"approved"}],p_transitions:[{from_stage:"review",to_stage:"accepted",action_code:"approve",action_label:"Approve",allowed_role_codes:["project_manager"]}],p_dimensions:dimensions.map((d,i)=>({dimension_code:d,dimension_label:d,sequence_no:i+1,is_required:true}))}),"create impact-only draft");
 const version=wf.workflow_version_id;
 ok(await admin.api.rpc("publish_ppm_workflow_version",{p_workflow_version_id:version}),"publish impact-only test configuration");
 await denied(admin.api.from("ppm_workflow_impact_dimensions").update({dimension_label:"Tampered"}).eq("workflow_version_id",version).select("id"),"published config immutable");
 async function draft(actor,ref,linked=true){
   return ok(await actor.api.from("project_change_requests").insert({project_id:project,cr_reference:ref,title:ref,description:"Disposable CR description",justification:"Disposable CR justification",requested_by:actor.id,assigned_to:pm.id,workflow_version_id:version,contract_id:linked?contract.id:null}).select("id").single(),"draft "+ref).id;
 }
 async function assess(actor,id,delta=0){
   ok(await actor.api.from("project_change_request_impacts").insert(dimensions.map(d=>({project_id:project,change_request_id:id,impact_dimension:d,assessment_status:"assessed",impact_summary:"Disposable "+d+" assessment",cost_delta:d==="cost"&&delta?delta:null,currency_code:d==="cost"&&delta?"USD":null}))).select("id"),"eight assessed dimensions");
 }
 const submit=(actor,id)=>actor.api.rpc("submit_project_change_request",{p_change_request_id:id,p_reason:why});
 const decide=(actor,id,p_decision)=>actor.api.rpc("decide_project_change_request",{p_change_request_id:id,p_decision,p_reason:why});
 const variation=async id=>ok(await admin.api.rpc("create_change_request_contract_variation",{p_change_request_id:id}),"link draft variation").contract_variation_id;
 async function schedule(id,due){
   return ok(await admin.api.from("project_change_request_schedule_changes").insert({project_id:project,change_request_id:id,target_type:"milestone",milestone_id:milestone.id,proposed_due_date:due,change_reason:why}).select("id,expected_due_date").single(),"capture baseline proposal");
 }
 const first=await draft(admin,"UAT-CR-FIRST");
 await denied(submit(admin,first),"missing mandatory assessments",/every required impact/i);
 await denied(admin.api.from("project_change_request_impacts").insert({project_id:project,change_request_id:first,impact_dimension:"scope",assessment_status:"not_applicable"}).select("id"),"missing N/A reason");
 await assess(admin,first,150);
 await denied(submit(admin,first),"unlinked financial impact",/matching draft contract variation/i);
 const firstVar=await variation(first);
 const proposal=await schedule(first,"2027-02-10");assert.equal(proposal.expected_due_date,"2027-01-31");
 const stale=await draft(admin,"UAT-CR-STALE");
 await assess(admin,stale,50);const staleVar=await variation(stale);
 const staleProposal=await schedule(stale,"2027-02-20");assert.equal(staleProposal.expected_due_date,"2027-01-31");
 ok(await submit(admin,first),"submit first CR");ok(await submit(admin,stale),"submit competing CR");
 await denied(decide(admin,first,"accept"),"requester cannot decide");
 await denied(decide(outsider,first,"accept"),"outsider cannot decide");
 ok(await decide(pm,first,"accept"),"PM accepts first CR");
 const revised=await one(admin.api,"project_milestones","baseline_due_date,approved_revised_due_date,forecast_due_date",milestone.id);
 assert.equal(revised.baseline_due_date,"2027-01-31");assert.equal(revised.approved_revised_due_date,"2027-02-10");assert.equal(revised.forecast_due_date,"2027-02-02");
 assert.equal((await one(admin.api,"project_contract_variations","status",firstVar)).status,"approved");
 async function terms(){return ok(await admin.api.from("project_financial_terms").select("original_contract_value,approved_variations,revised_contract_value").eq("project_id",project).single(),"contract totals");}
 let total=await terms();assert.equal(Number(total.original_contract_value),1000);assert.equal(Number(total.approved_variations),150);assert.equal(Number(total.revised_contract_value),1150);
 await denied(decide(pm,stale,"accept"),"stale baseline rejected",/baseline changed|target completed/i);
 assert.equal((await one(admin.api,"project_change_requests","status",stale)).status,"submitted");
 assert.equal((await one(admin.api,"project_contract_variations","status",staleVar)).status,"draft");
 assert.equal((await one(admin.api,"project_change_request_schedule_changes","applied_at",staleProposal.id)).applied_at,null);
 assert.equal(Number((await terms()).revised_contract_value),1150);
 ok(await decide(pm,stale,"reject"),"reject stale CR");
 assert.equal((await one(admin.api,"project_contract_variations","status",staleVar)).status,"rejected");
 const self=await draft(pm,"UAT-CR-SELF",false);await assess(pm,self);ok(await submit(pm,self),"submit self-request");
 await denied(decide(pm,self,"accept"),"PM cannot approve own CR",/requester cannot/i);
 const replacement=await draft(admin,"UAT-CR-REPLACE");await assess(admin,replacement,20);
 const withdrawn=await variation(replacement);
 ok(await admin.api.rpc("withdraw_cr_draft_variation",{p_change_request_id:replacement,p_reason:why}),"withdraw draft variation");
 assert.equal((await one(admin.api,"project_contract_variations","status",withdrawn)).status,"rejected");
 const replaced=await variation(replacement);assert.notEqual(replaced,withdrawn);
 ok(await submit(admin,replacement),"submit replacement CR");ok(await decide(pm,replacement,"reject"),"reject replacement CR");
 assert.equal((await one(admin.api,"project_contract_variations","status",replaced)).status,"rejected");
 assert.equal(Number((await terms()).revised_contract_value),1150);
 await denied(pm.api.rpc("close_project_change_request",{p_change_request_id:first,p_closure_evidence:why}),"premature closure");
 ok(await pm.api.rpc("update_project_change_request_implementation",{p_change_request_id:first,p_implementation_owner_id:pm.id,p_implementation_due_date:"2027-02-10",p_implementation_status:"in_progress",p_reason:why}),"start CR implementation");
 ok(await pm.api.rpc("update_project_change_request_implementation",{p_change_request_id:first,p_implementation_owner_id:pm.id,p_implementation_due_date:"2027-02-10",p_implementation_status:"completed",p_reason:why}),"complete CR implementation");
 ok(await pm.api.rpc("verify_project_change_request",{p_change_request_id:first,p_verification_evidence:why}),"verify CR");
 ok(await pm.api.rpc("close_project_change_request",{p_change_request_id:first,p_closure_evidence:why}),"close verified CR");
 assert.equal((await one(admin.api,"project_change_requests","status",first)).status,"closed");
 console.log("UAT_CR_IMPACT_APPLICATION_STALE_BASELINE_AND_CLOSURE_PASSED");

 // U08: independent rebaseline; preserve original and prior revised dates.
 const rebase=ok(await pm.api.rpc("request_milestone_rebaseline",{p_milestone_id:milestone.id,p_proposed_start_date:null,p_proposed_due_date:"2027-02-15",p_reason:why}),"request standalone rebaseline");
 const rebaseDecision=actor=>actor.api.rpc("decide_milestone_rebaseline",{p_request_id:rebase.request_id,p_decision:"approve",p_decision_reason:why});
 await denied(rebaseDecision(pm),"rebaseline self-approval denied",/requester cannot/i);
 ok(await rebaseDecision(admin),"independent rebaseline approval");
 const afterRebase=await one(admin.api,"project_milestones","baseline_due_date,approved_revised_due_date",milestone.id);
 assert.equal(afterRebase.baseline_due_date,"2027-01-31");assert.equal(afterRebase.approved_revised_due_date,"2027-02-15");
 const history=ok(await admin.api.from("project_milestone_baseline_history").select("previous_due_date,new_due_date").eq("rebaseline_request_id",rebase.request_id).single(),"baseline history");
 assert.equal(history.previous_due_date,"2027-02-10");assert.equal(history.new_due_date,"2027-02-15");
 await denied(pm.api.from("project_milestones").update({baseline_due_date:"2027-03-01"}).eq("id",milestone.id).select("id"),"original baseline immutable");
 // U09: return and resubmit; review does not replace formal PM acceptance.
 const deliverable=ok(await pm.api.from("contract_deliverables").insert({project_id:project,contract_id:contract.id,deliverable_code:"UAT-D1",name:"Disposable deliverable",owner_user_id:pm.id}).select("id").single(),"register deliverable");
 const send=async()=>ok(await pm.api.rpc("submit_contract_deliverable",{p_deliverable_id:deliverable.id,p_document_id:null,p_document_version_id:null,p_submission_notes:why}),"submit deliverable version").submission_id;
 const review=(submission,p_outcome)=>pm.api.rpc("review_contract_deliverable_submission",{p_submission_id:submission,p_outcome,p_comments:why,p_rejection_reason:null});
 const accept=actor=>actor.api.rpc("accept_contract_deliverable",{p_deliverable_id:deliverable.id});
 const s1=await send();await denied(accept(pm),"acceptance before review denied");
 ok(await review(s1,"changes_required"),"return deliverable");const s2=await send();assert.notEqual(s1,s2);
 ok(await review(s2,"accepted"),"review revised deliverable");
 assert.equal((await one(pm.api,"contract_deliverables","acceptance_status",deliverable.id)).acceptance_status,"unaccepted");
 await denied(accept(outsider),"outsider cannot formally accept");
 ok(await accept(pm),"formal PM acceptance");
 const delivered=await one(pm.api,"contract_deliverables","acceptance_status,accepted_by,accepted_at",deliverable.id);
 assert.equal(delivered.acceptance_status,"accepted");assert.equal(delivered.accepted_by,pm.id);assert.ok(delivered.accepted_at);
 const versions=ok(await pm.api.from("contract_deliverable_submissions").select("submission_no").eq("deliverable_id",deliverable.id).order("submission_no"),"deliverable version history");
 assert.deepEqual(versions.map(v=>v.submission_no),[1,2]);
 console.log("UAT_DELIVERY_REBASELINE_AND_FORMAL_ACCEPTANCE_PASSED");

 // U19/U20: workflow authorization, review/return and immutable decisions.
 const weekly=ok(await pm.api.from("project_weekly_updates").insert({project_id:project,week_start:"2027-01-04",week_end:"2027-01-10",achievements:"Disposable weekly update"}).select("id").single(),"create weekly draft");
 async function transition(actor,module,table,id,p_status,outcome=null){
   const before=await one(actor.api,table,"updated_at",id);
   return actor.api.rpc("transition_governance_record",{p_module:module,p_id:id,p_expected_updated_at:before.updated_at,p_status,p_reason:why,p_decision_text:outcome});
 }
 const weeklyAction=(actor,status)=>transition(actor,"weekly_update","project_weekly_updates",weekly.id,status);
 ok(await weeklyAction(pm,"submitted"),"PM submits weekly update");
 await denied(weeklyAction(pm,"reviewed"),"PM cannot review own update");
 await denied(pm.api.from("project_weekly_updates").update({achievements:"Tampered submitted content"}).eq("id",weekly.id).select("id"),"submitted content locked");
 ok(await weeklyAction(admin,"returned"),"admin returns weekly update");
 ok(await pm.api.from("project_weekly_updates").update({achievements:"Revised weekly update"}).eq("id",weekly.id).select("id").single(),"revise returned content");
 ok(await weeklyAction(pm,"submitted"),"resubmit weekly update");ok(await weeklyAction(admin,"reviewed"),"independent review");
 const weeklyFinal=await one(admin.api,"project_weekly_updates","status,submitted_by,reviewed_by,achievements",weekly.id);
 assert.equal(weeklyFinal.status,"reviewed");assert.equal(weeklyFinal.submitted_by,pm.id);assert.equal(weeklyFinal.reviewed_by,admin.id);assert.equal(weeklyFinal.achievements,"Revised weekly update");
 const decision=ok(await pm.api.from("project_management_decisions").insert({project_id:project,decision_reference:"UAT-DEC1",title:"Disposable decision",owner_user_id:pm.id}).select("id").single(),"register management decision");
 const decisionAction=(actor,status,outcome=null)=>transition(actor,"management_decision","project_management_decisions",decision.id,status,outcome);
 ok(await decisionAction(pm,"in_review"),"request independent decision");
 await denied(decisionAction(pm,"decided","Unauthorized outcome"),"requester cannot decide");
 ok(await decisionAction(admin,"decided","Approved synthetic decision"),"record independent decision");
 await denied(admin.api.from("project_management_decisions").update({decision_text:"Tampered outcome"}).eq("id",decision.id).select("id"),"recorded outcome immutable");
 ok(await decisionAction(pm,"closed"),"close decided item");
 const finalDecision=await one(admin.api,"project_management_decisions","status,decision_text,decided_by",decision.id);
 assert.equal(finalDecision.status,"closed");assert.equal(finalDecision.decision_text,"Approved synthetic decision");assert.equal(finalDecision.decided_by,admin.id);
 console.log("UAT_WEEKLY_REPORTING_AND_MANAGEMENT_DECISIONS_PASSED");

 // U02/U03/U05: independent account onboarding and cross-project isolation.
 const newEmail="ppm-uat-"+randomUUID()+"@example.com",newPassword=randomBytes(24).toString("hex")+"!Aa9";
 const {user:newUser}=ok(await svc.auth.admin.createUser({email:newEmail,password:newPassword,email_confirm:true}),"create disposable Auth-only account");
 const newApi=createClient(url,key,opts);ok(await newApi.auth.signInWithPassword({email:newEmail,password:newPassword}),"new account sign-in");
 const manage=(api,p_action,p_payload)=>api.rpc("manage_ppm_access",{p_action,p_payload,p_reason:why});
 await denied(manage(newApi,"onboard_profile",{user_id:newUser.id,display_name:"Unauthorized profile"}),"self-onboarding denied");
 ok(await manage(admin.api,"onboard_profile",{user_id:newUser.id,display_name:"UAT PM B",job_title:"Project Manager"}),"governed profile onboarding");
 await denied(manage(newApi,"grant_global_role",{user_id:newUser.id,role_code:"platform_admin"}),"self-escalation denied");
 const projectB=ok(await admin.api.rpc("create_project_register_entry",{p_project_code:"UAT-PROJECT-B",p_name:"Second disposable project",p_client_id:null,p_portfolio_id:null,p_project_manager_id:newUser.id,p_team_lead_id:null,p_start_date:null,p_target_end_date:null,p_timezone:"UTC",p_currency_code:"USD"}),"create independent project B");
 assert.equal((await one(newApi,"projects","project_manager_id",projectB)).project_manager_id,newUser.id);
 assert.equal(ok(await pm.api.from("projects").select("id").eq("id",projectB),"PM A project B scope").length,0);
 assert.equal(ok(await newApi.from("projects").select("id").eq("id",project),"PM B project A scope").length,0);
 assert.equal(ok(await newApi.from("project_change_requests").select("id").eq("project_id",project),"PM B CR isolation").length,0);
 await denied(newApi.from("project_milestones").update({name:"Unauthorized edit"}).eq("id",milestone.id).select("id"),"cross-project mutation denied");
 console.log("UAT_ONBOARDING_AND_CROSS_PROJECT_ISOLATION_PASSED");

 // U06/U26: publish the seeded lifecycle in disposable CI; prohibit skipped phases.
 const lifecycle=ok(await admin.api.from("project_lifecycle_template_versions").select("id").eq("status","draft").is("project_id",null).single(),"seeded lifecycle draft");
 const phases=ok(await admin.api.from("project_lifecycle_phases").select("id,phase_code").eq("version_id",lifecycle.id).order("display_order"),"lifecycle phases");
 assert.deepEqual(phases.map(p=>p.phase_code),["DISCOVERY","INITIATION","PLANNING","EXECUTION","TESTING","GO_LIVE","CLOSURE"]);
 const now=new Date().toISOString();
 ok(await admin.api.from("project_lifecycle_template_versions").update({status:"published",published_at:now,published_by:admin.id,effective_from:now}).eq("id",lifecycle.id).select("id").single(),"publish lifecycle");
 const assign=(actor,phase)=>actor.rpc("assign_project_lifecycle",{p_project_id:project,p_version_id:lifecycle.id,p_initial_phase_id:phase,p_assignment_reason:why});
 await denied(assign(pm.api,phases[0].id),"PM cannot assign lifecycle");
 await denied(assign(admin.api,phases[2].id),"invalid initial phase");
 ok(await assign(admin.api,phases[0].id),"assign Discovery");
 const move=(actor,phase,reason)=>actor.rpc("transition_project_phase",{p_project_id:project,p_to_phase_id:phase,p_reason:reason});
 await denied(move(pm.api,phases[2].id,why),"skipped phase denied");
 await denied(move(pm.api,phases[1].id,""),"blank transition reason denied");
 ok(await move(pm.api,phases[1].id,why),"transition to Initiation");
 const phase=ok(await pm.api.from("project_current_phase").select("phase_code").eq("project_id",project).single(),"current phase");
 assert.equal(phase.phase_code,"INITIATION");
 const phaseHistory=ok(await pm.api.from("project_phase_history").select("phase_id,exited_at").eq("project_id",project).order("entered_at"),"phase history");
 assert.equal(phaseHistory.length,2);assert.equal(phaseHistory[0].phase_id,phases[0].id);assert.ok(phaseHistory[0].exited_at);assert.equal(phaseHistory[1].phase_id,phases[1].id);
 await denied(admin.api.from("project_lifecycle_phases").update({phase_name:"Tampered"}).eq("id",phases[0].id).select("id"),"published lifecycle immutable");
 console.log("UAT_LIFECYCLE_TRANSITIONS_PASSED");

 // U17: executive access must be explicit, scoped, and revocable.
 const exec=await account("UAT executive","executive_viewer");
 async function indicators(){return ok(await exec.api.from("project_executive_financial_indicators").select("currency_code,revised_contract_value").eq("project_id",project),"executive indicators");}
 assert.equal((await indicators()).length,0,"executive default finance denied");
 const grant=ok(await admin.api.from("executive_financial_access_grants").insert({user_id:exec.id,project_id:project,reason:why,granted_by:admin.id}).select("id").single(),"grant scoped finance visibility");
 const visible=await indicators();assert.equal(Number(visible.find(v=>v.currency_code.trim()==="USD")?.revised_contract_value),1150);
 assert.equal(visible.find(v=>v.currency_code.trim()==="EUR")?.revised_contract_value,null,"no cross currency value");
 ok(await admin.api.from("executive_financial_access_grants").update({revoked_at:new Date().toISOString(),revoked_by:admin.id,revocation_reason:why}).eq("id",grant.id).select("id").single(),"revoke executive finance");
 assert.equal((await indicators()).length,0,"revocation effective without session refresh");
 console.log("UAT_EXECUTIVE_FINANCIAL_SCOPE_AND_REVOCATION_PASSED");

 // U18/U23: missing risk scoring remains unknown; timeline dates retain provenance.
 const risk=ok(await pm.api.from("project_risks").insert({project_id:project,risk_reference:"UAT-R1",title:"Disposable risk",description:"Risk description",probability_level:3,impact_level:4,review_date:"2027-01-20"}).select("id,risk_score").single(),"register risk");
 assert.equal(risk.risk_score,null,"no approved risk scoring");
 const license=ok(await pm.api.from("project_licenses").insert({project_id:project,license_reference:"UAT-L1",license_name:"Disposable license",expiry_date:"2027-06-30"}).select("id,expiry_date").single(),"register license");
 assert.equal(license.expiry_date,"2027-06-30");
 const privateLicense=await exec.api.from("project_licenses").select("renewal_cost").eq("id",license.id);
 assert.ok(privateLicense.error||privateLicense.data?.every(r=>r.renewal_cost==null),"license renewal amounts restricted");
 const timeline=ok(await pm.api.from("project_master_schedule_timeline").select("date_basis,event_end_date").eq("project_id",project).eq("source_record_id",milestone.id),"milestone timeline");
 assert.equal(timeline.find(r=>r.date_basis==="baseline")?.event_end_date,"2027-01-31");
 assert.equal(timeline.find(r=>r.date_basis==="approved_revised")?.event_end_date,"2027-02-15");
 assert.equal(timeline.find(r=>r.date_basis==="forecast")?.event_end_date,"2027-02-02");
 const comparison=ok(await pm.api.from("ppm_portfolio_comparison").select("id,phase_code,accepted_deliverable_count").eq("id",project).single(),"portfolio comparison");
 assert.equal(comparison.phase_code,"INITIATION");assert.equal(Number(comparison.accepted_deliverable_count),1);
 assert.equal(ok(await newApi.from("ppm_portfolio_comparison").select("id").eq("id",project),"portfolio project scope").length,0);
 console.log("UAT_RISK_LICENSE_AND_PORTFOLIO_READ_MODELS_PASSED");

 // U22: configure one project-specific event rule; only its recipient may acknowledge.
 const rule=ok(await admin.api.from("ppm_notification_rules").insert({project_id:project,rule_code:"UAT-CR-SUBMIT",rule_name:"Disposable CR submission alert",module_code:"change_request",event_code:"cr_submitted",is_enabled:true,recipient_rules:{include_target_users:true,exclude_actor:true},requires_acknowledgement:true,created_by:admin.id}).select("id").single(),"enable disposable notification rule");
 const notificationCR=await draft(admin,"UAT-CR-NOTIFY",false);await assess(admin,notificationCR);
 ok(await submit(admin,notificationCR),"trigger CR submission notification");
 const notifications=ok(await pm.api.from("ppm_user_notifications").select("id,is_read,requires_acknowledgement,acknowledged_at").eq("rule_id",rule.id).eq("source_record_id",notificationCR),"PM notification");
 assert.equal(notifications.length,1);const notice=notifications[0];assert.equal(notice.is_read,false);assert.equal(notice.requires_acknowledgement,true);
 await denied(submit(admin,notificationCR),"repeat CR submission denied");
 assert.equal(ok(await pm.api.from("ppm_user_notifications").select("id").eq("source_record_id",notificationCR).eq("rule_id",rule.id),"notification deduplication").length,1);
 assert.equal(ok(await newApi.from("ppm_user_notifications").select("id").eq("id",notice.id),"notification recipient scope").length,0);
 await denied(newApi.from("ppm_user_notifications").update({is_read:true}).eq("id",notice.id).select("id"),"foreign acknowledgement denied");
 const acknowledged=ok(await pm.api.from("ppm_user_notifications").update({is_read:true,acknowledged_at:new Date().toISOString()}).eq("id",notice.id).select("is_read,acknowledged_at").single(),"recipient acknowledges");
 assert.equal(acknowledged.is_read,true);assert.ok(acknowledged.acknowledged_at);
 console.log("UAT_NOTIFICATION_RECIPIENT_AND_ACKNOWLEDGEMENT_PASSED");

 // U14 complementary parallel review test; sequential, expiry/revoke and SLA
 // scenarios are also exercised by the existing isolated SQL regression.
 const finance=await account("UAT finance");
 ok(await manage(admin.api,"grant_project_role",{user_id:finance.id,project_id:project,role_code:"finance"}),"grant independent finance reviewer");
 const parallel=ok(await admin.api.rpc("create_ppm_workflow_draft",{p_template_id:null,p_module_code:"change_request",p_template_name:"Disposable parallel review",p_project_id:project,p_stages:[{stage_code:"parallel_review",stage_name:"Parallel review",sequence_no:1,required_role_codes:["finance","project_manager"],approval_mode:"parallel",sla_hours:24},{stage_code:"approved",stage_name:"Approved",sequence_no:2,is_terminal:true,decision_outcome:"approved"}],p_transitions:[{from_stage:"parallel_review",to_stage:"approved",action_code:"approve",action_label:"Approve",allowed_role_codes:["finance","project_manager"],requires_comment:true,prevents_self_approval:true}],p_dimensions:[{dimension_code:"scope",dimension_label:"Scope",sequence_no:1,is_required:true}]}),"create parallel configuration");
 const parallelVersion=parallel.workflow_version_id;
 ok(await admin.api.from("ppm_workflow_template_versions").update({execution_mode:"staged_review"}).eq("id",parallelVersion).select("id").single(),"enable staged review");
 ok(await admin.api.rpc("publish_ppm_workflow_version",{p_workflow_version_id:parallelVersion}),"publish parallel workflow");
 const staged=ok(await admin.api.from("project_change_requests").insert({project_id:project,cr_reference:"UAT-CR-PARALLEL",title:"Parallel approval CR",description:"Disposable parallel review",justification:"Disposable parallel justification",requested_by:admin.id,assigned_to:pm.id,workflow_version_id:parallelVersion}).select("id").single(),"create parallel CR");
 ok(await admin.api.from("project_change_request_impacts").insert({project_id:project,change_request_id:staged.id,impact_dimension:"scope",assessment_status:"assessed",impact_summary:why}).select("id").single(),"assess parallel CR");
 ok(await submit(admin,staged.id),"submit parallel CR");
 const slots=ok(await admin.api.from("project_change_request_approvals").select("id,approver_role_code,activated_at,due_at").eq("change_request_id",staged.id),"parallel approval slots");
 assert.equal(slots.length,2);assert.ok(slots.every(s=>s.activated_at&&s.due_at));
 const pmSlot=slots.find(s=>s.approver_role_code==="project_manager"),financeSlot=slots.find(s=>s.approver_role_code==="finance");
 await denied(decide(pm,staged.id,"accept"),"early final acceptance denied",/configured review approvals/i);
 await denied(admin.api.rpc("manage_cr_review_delegation",{p_approval_id:pmSlot.id,p_action:"grant",p_from_user:pm.id,p_to_user:finance.id,p_expires_at:new Date(Date.now()+3600000).toISOString(),p_reason:why}),"PM review delegation denied",/cannot be delegated/i);
 const reviewSlot=(actor,slot)=>actor.api.rpc("review_cr_stage_approval",{p_approval_id:slot.id,p_decision:"approved",p_reason:why});
 await denied(reviewSlot(admin,financeSlot),"requester review denied");
 ok(await reviewSlot(finance,financeSlot),"independent finance review");
 await denied(decide(pm,staged.id,"accept"),"one pending slot blocks acceptance");
 ok(await reviewSlot(pm,pmSlot),"PM review slot");ok(await decide(pm,staged.id,"accept"),"PM final acceptance after parallel reviews");
 assert.equal((await one(admin.api,"project_change_requests","status",staged.id)).status,"accepted");
 console.log("UAT_PARALLEL_REVIEW_AND_PM_FINAL_DECISION_PASSED");
}
