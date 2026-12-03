export type ReportCell=string|number|null;
export type ReportSection={id:string;title:string;note:string;headers:string[];rows:ReportCell[][]};
export type ExecutiveReport={title:string;period:string;source:string;createdAt:string;sections:ReportSection[]};
function save(blob:Blob,name:string){const url=URL.createObjectURL(blob);const a=document.createElement("a");a.href=url;a.download=name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);}
export async function buildWorkbook(report:ExecutiveReport):Promise<Blob>{
 const library=await import("exceljs");const Workbook=library.Workbook??(library as unknown as {default:typeof library}).default.Workbook;const wb=new Workbook();
 wb.creator="Executive PPM Platform";wb.created=new Date(report.createdAt);
 const metadata=wb.addWorksheet("Report information");metadata.columns=[{width:24},{width:100}];metadata.addRows([["Executive management report",report.title],["Reporting period",report.period],["Source",report.source],["Retrieved at",report.createdAt],["Scope","Visible records only; no inferred Green or cross-currency totals."]]);
 metadata.getColumn(2).alignment={wrapText:true,vertical:"top"};
 for(const s of report.sections){const ws=wb.addWorksheet(s.id.slice(0,31));ws.columns=s.headers.map(h=>({width:Math.min(48,Math.max(18,h.length+5))}));ws.addRow([s.title]);ws.mergeCells(1,1,1,s.headers.length);ws.getRow(1).font={bold:true,size:16,color:{argb:"FF101D33"}};ws.addRow([s.note]);ws.mergeCells(2,1,2,s.headers.length);ws.getRow(2).alignment={wrapText:true,vertical:"top"};ws.getRow(2).height=42;const head=ws.addRow(s.headers);head.font={bold:true,color:{argb:"FFFFFFFF"}};head.fill={type:"pattern",pattern:"solid",fgColor:{argb:"FF172844"}};head.alignment={wrapText:true,vertical:"middle"};head.height=32;
 for(const row of s.rows){const r=ws.addRow(row.map(v=>v===null?"Not reported / visible":typeof v==="number"&&Number.isFinite(v)?v:String(v)));r.alignment={wrapText:true,vertical:"top"};}
 ws.views=[{state:"frozen",ySplit:3}];if(s.rows.length)ws.autoFilter={from:{row:3,column:1},to:{row:3+s.rows.length,column:s.headers.length}};}
 const buffer=await wb.xlsx.writeBuffer();const bytes=new Uint8Array(buffer);return new Blob([bytes],{type:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"});
}
export async function exportWorkbook(report:ExecutiveReport){save(await buildWorkbook(report),"ppm-executive-report.xlsx");}
function wrap(ctx:CanvasRenderingContext2D,text:string,max:number){const lines:string[]=[];for(const paragraph of text.split(/\r?\n/)){let line="";for(const word of paragraph.split(/\s+/)){const next=line?line+" "+word:word;if(ctx.measureText(next).width<=max){line=next;continue;}if(line){lines.push(line);line="";}for(const char of Array.from(word)){if(line&&ctx.measureText(line+char).width>max){lines.push(line);line="";}line+=char;}}lines.push(line);}return lines.length?lines:[""];}
export async function buildPdf(report:ExecutiveReport):Promise<Blob>{
 // Rasterized pages use the browser's Unicode font shaping, not untrusted HTML.
 if(report.sections.reduce((sum,s)=>sum+s.rows.length,0)>2000)throw Error("PDF supports at most 2,000 report rows. Use Excel for the full report.");
 const {jsPDF}=await import("jspdf");const doc=new jsPDF({orientation:"landscape",unit:"mm",format:"a4",compress:true});
 const canvas=document.createElement("canvas");canvas.width=1684;canvas.height=1190;const context=canvas.getContext("2d");if(!context)throw Error("PDF rendering unavailable.");const ctx:CanvasRenderingContext2D=context;
 const W=canvas.width,H=canvas.height,M=62,LINE=25;let y=0,page=0;
 function flush(){if(++page>250)throw Error("PDF page limit exceeded; use Excel instead.");ctx.fillStyle="#65758c";ctx.font="18px Arial, sans-serif";ctx.fillText("Authorized records only | Page "+page,M,H-32);if(page>1)doc.addPage();doc.addImage(canvas.toDataURL("image/jpeg",0.92),"JPEG",0,0,297,210);}
 function textLines(text:string,x:number,top:number,max:number,font:string,color:string){ctx.font=font;ctx.fillStyle=color;const lines=wrap(ctx,text,max);for(let i=0;i<lines.length;i++)ctx.fillText(lines[i],x,top+i*LINE);return lines.length*LINE;}
 function start(s:ReportSection){ctx.fillStyle="#ffffff";ctx.fillRect(0,0,W,H);ctx.fillStyle="#101d33";ctx.fillRect(0,0,W,94);ctx.font="bold 32px Arial, sans-serif";ctx.fillStyle="#fff";ctx.fillText("EXECUTIVE PPM  /  MANAGEMENT REPORT",M,58);y=128;y+=textLines(report.period+" | "+report.source,M,y,W-2*M,"20px Arial, sans-serif","#475569")+10;y+=textLines("Retrieved: "+report.createdAt,M,y,W-2*M,"18px Arial, sans-serif","#475569")+12;y+=textLines(s.title,M,y,W-2*M,"bold 28px Arial, sans-serif","#101d33")+8;y+=textLines(s.note,M,y,W-2*M,"19px Arial, sans-serif","#475569")+12;header(s);}
 function header(s:ReportSection){const width=(W-2*M)/s.headers.length;ctx.font="bold 20px Arial, sans-serif";const lines=s.headers.map(h=>wrap(ctx,h,width-20));const height=Math.max(...lines.map(l=>l.length))*LINE+20;ctx.fillStyle="#172844";ctx.fillRect(M,y,width*s.headers.length,height);ctx.fillStyle="#ffffff";for(let c=0;c<lines.length;c++)for(let l=0;l<lines[c].length;l++)ctx.fillText(lines[c][l],M+c*width+10,y+25+l*LINE);y+=height;}
 for(const s of report.sections){start(s);const width=(W-2*M)/s.headers.length;let rowIndex=0;
 for(const row of s.rows){ctx.font="20px Arial, sans-serif";const cells=row.map(v=>wrap(ctx,v===null?"Not reported / visible":String(v),width-20));let remaining=Math.max(...cells.map(l=>l.length)),offset=0;while(remaining>0){let capacity=Math.floor((H-82-y-18)/LINE);if(capacity<1){flush();start(s);capacity=Math.floor((H-82-y-18)/LINE);if(capacity<1)throw Error("Report header too large.");}const n=Math.min(remaining,capacity),height=n*LINE+18;ctx.fillStyle=rowIndex%2?"#f1f5f9":"#ffffff";ctx.fillRect(M,y,width*s.headers.length,height);ctx.strokeStyle="#e2e8f0";ctx.strokeRect(M,y,width*s.headers.length,height);ctx.font="20px Arial, sans-serif";ctx.fillStyle="#172033";for(let c=0;c<cells.length;c++){for(let l=0;l<n;l++){const t=cells[c][offset+l];if(t!==undefined)ctx.fillText(t,M+c*width+10,y+25+l*LINE);}}y+=height;offset+=n;remaining-=n;if(remaining){flush();start(s);}}
 rowIndex++;}
 if(!s.rows.length){ctx.font="22px Arial, sans-serif";ctx.fillStyle="#475569";ctx.fillText("No visible records.",M,y+45);}flush();}
 return doc.output("blob");
}

export async function exportPdf(report:ExecutiveReport){save(await buildPdf(report),"ppm-executive-report.pdf");}
