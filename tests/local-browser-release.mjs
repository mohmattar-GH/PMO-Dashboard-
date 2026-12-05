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
 await page.getByRole("navigation",{name:"Primary navigation"}).getByRole("button",{name:new RegExp(name.replace(/[.*+?^${}()|[\]\\]/g,"\\$&")+"$")}).click();
 await page.getByRole("heading",{name,exact:true,level:1}).waitFor();
}
try{
 const context=await browser.newContext({acceptDownloads:true});
 const page=await context.newPage();
 const errors=[];page.on("pageerror",e=>errors.push(e.message));
 await signIn(page,admin);
 await nav(page,"Administration");
 await page.getByRole("heading",{name:"User and role administration"}).waitFor();
 await page.getByText("Browser Viewer",{exact:true}).waitFor();
 await nav(page,"Configuration");
 await page.getByRole("heading",{name:"Configuration",level:1}).waitFor();
 await nav(page,"Reports & Snapshots");
 await page.getByRole("heading",{name:"Reports & Snapshots",level:1}).waitFor();
 await page.getByRole("button",{name:"Presentation Mode",exact:true}).click();
 await page.getByRole("heading",{name:"CEO Presentation Mode"}).waitFor();
 for(const [label,magic] of [["Export Excel","PK"],["Export PDF","%PDF-"]]){
   const button=page.getByRole("button",{name:label,exact:true});await button.waitFor();const event=page.waitForEvent("download",{timeout:60000});await button.click({timeout:30000});const download=await event;const data=await readFile(await download.path());assert.equal(data.subarray(0,magic.length).toString(),magic,label+" binary");
 }
 await page.getByRole("button",{name:"Exit presentation",exact:true}).click();
 await nav(page,"Projects Register");
 await page.getByRole("button",{name:"Browser fixture project",exact:true}).click();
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
