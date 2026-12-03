import {test} from "node:test";
import assert from "node:assert/strict";
import {createRequire} from "node:module";
import {buildWorkbook,buildPdf} from "../lib/executive-report-export.ts";
const require=createRequire(import.meta.url);
const {Workbook}=require("exceljs");
const report={title:"Executive report",period:"Synthetic period",source:"Synthetic fixtures only",createdAt:"2026-12-03T00:00:00Z",sections:[{id:"portfolio_summary",title:"Summary",note:"No inferred values",headers:["Indicator","Value"],rows:[["=1+1",null],["مشروع تجريبي",7],["@SUM(1,2)",0]]}]};
test("native XLSX opens, preserves Unicode, numeric values and literal formula-like strings",async()=>{
 const blob=await buildWorkbook(report);const bytes=Buffer.from(await blob.arrayBuffer());
 assert.equal(bytes.subarray(0,2).toString(),"PK");
 const wb=new Workbook();await wb.xlsx.load(bytes);const sheet=wb.getWorksheet("portfolio_summary");
 assert.equal(wb.worksheets.length,2);assert.equal(sheet.getCell("A4").value,"=1+1");assert.equal(sheet.getCell("B4").value,"Not reported / visible");assert.equal(sheet.getCell("A5").value,"مشروع تجريبي");assert.equal(sheet.getCell("B5").value,7);assert.equal(sheet.getCell("A6").value,"@SUM(1,2)");assert.equal(sheet.getCell("B6").value,0);
});
test("native PDF binary and pagination with mocked canvas; browser visual rendering not covered",async()=>{
 const jpeg="/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAEAAQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD3+iiigD//2Q==";
 const old=globalThis.document;let pages=0;const ctx={font:"",fillStyle:"",strokeStyle:"",measureText:s=>({width:Array.from(s).length*10}),fillRect(){},strokeRect(){},fillText(){}};
 globalThis.document={createElement:()=>({width:0,height:0,getContext:()=>ctx,toDataURL:()=>{pages++;return "data:image/jpeg;base64,"+jpeg;}})};
 try{const large={...report,sections:[{...report.sections[0],rows:Array.from({length:75},(_,i)=>["Row "+i,i])}]};const blob=await buildPdf(large);const bytes=Buffer.from(await blob.arrayBuffer());assert.equal(bytes.subarray(0,5).toString(),"%PDF-");assert.ok(bytes.toString("latin1").includes("%%EOF"));assert.ok(pages>1);assert.match(bytes.toString("latin1"),new RegExp("/Count "+pages+"\\b"));await assert.rejects(()=>buildPdf({...report,sections:[{...report.sections[0],rows:Array.from({length:2001},()=>["x",0])}]}),/2,000/);}finally{if(old===undefined)delete globalThis.document;else globalThis.document=old;}
});
