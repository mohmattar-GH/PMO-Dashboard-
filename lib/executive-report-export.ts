export type ReportCell=string|number|null;
export type ReportSection={id:string;title:string;note:string;headers:string[];rows:ReportCell[][]};
export type ExecutiveReport={title:string;period:string;source:string;createdAt:string;sections:ReportSection[]};
function save(blob:Blob,name:string){const url=URL.createObjectURL(blob);const a=document.createElement("a");a.href=url;a.download=name;document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);}
const NS="http://schemas.openxmlformats.org/spreadsheetml/2006/main";
const REL="http://schemas.openxmlformats.org/officeDocument/2006/relationships";
const PKGREL="http://schemas.openxmlformats.org/package/2006/relationships";
const declaration='<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
function xml(v:string){return v.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\uFFFE\uFFFF]/g,"").replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;").replace(/"/g,"&quot;").replace(/'/g,"&apos;");}
function col(n:number){let result="";for(;n>0;n=Math.floor((n-1)/26))result=String.fromCharCode(65+(n-1)%26)+result;return result;}
function cell(value:ReportCell,r:number,c:number,style=0){const ref=col(c)+r;if(typeof value==="number"&&Number.isFinite(value))return '<c r="'+ref+'" s="'+style+'"><v>'+value+'</v></c>';const str=value===null?"Not reported / visible":String(value);return '<c r="'+ref+'" s="'+style+'" t="inlineStr"><is><t xml:space="preserve">'+xml(str)+'</t></is></c>';}
function row(values:ReportCell[],n:number,style=0,height?:number){return '<row r="'+n+'"'+(height?' ht="'+height+'" customHeight="1"':'')+'>'+values.map((v,i)=>cell(v,n,i+1,style)).join("")+'</row>';}
const styles=declaration+'<styleSheet xmlns="'+NS+'"><fonts count="3"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="16"/><color rgb="FF101D33"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font></fonts><fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF172844"/><bgColor indexed="64"/></patternFill></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/><xf numFmtId="0" fontId="2" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment vertical="center" wrapText="1"/></xf></cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
export async function buildWorkbook(report:ExecutiveReport):Promise<Blob>{
 const {default:JSZip}=await import("jszip");const zip=new JSZip();
 const names=["Report information"],sheets:string[]=[];
 const base=(body:string)=>declaration+'<worksheet xmlns="'+NS+'">'+body+'</worksheet>';
 const widths=(w:number[])=>'<cols>'+w.map((v,i)=>'<col min="'+(i+1)+'" max="'+(i+1)+'" width="'+v+'" customWidth="1"/>').join("")+'</cols>';
 const metadata:ReportCell[][]=[["Executive management report",report.title],["Reporting period",report.period],["Source",report.source],["Retrieved at",report.createdAt],["Scope","Visible records only; no inferred Green or cross-currency totals."]];
 sheets.push(base(widths([24,100])+'<sheetData>'+metadata.map((r,i)=>row(r,i+1)).join("")+'</sheetData>'));
 for(const s of report.sections){
  if(!s.headers.length||s.headers.length>16384||s.rows.length>1048573||s.rows.some(r=>r.length!==s.headers.length))throw Error("Invalid worksheet dimensions");
  let name=s.id.replace(/[\[\]:*?/\\]/g,"_").replace(/^'+|'+$/g,"").slice(0,31)||"Report";const original=name;for(let n=2;names.some(x=>x.toLowerCase()===name.toLowerCase());n++)name=original.slice(0,31-String(n).length-1)+"_"+n;
  names.push(name);const end=col(s.headers.length),last=3+s.rows.length;
  const rows=row([s.title],1,1)+row([s.note],2,0,42)+row(s.headers,3,2,32)+s.rows.map((r,i)=>row(r,i+4)).join("");
  const views='<sheetViews><sheetView workbookViewId="0"><pane ySplit="3" topLeftCell="A4" activePane="bottomLeft" state="frozen"/><selection pane="bottomLeft" activeCell="A4" sqref="A4"/></sheetView></sheetViews>';
  sheets.push(base(views+widths(s.headers.map(h=>Math.min(48,Math.max(18,h.length+5))))+'<sheetData>'+rows+'</sheetData>'+(s.rows.length?'<autoFilter ref="A3:'+end+last+'"/>':'')+(s.headers.length>1?'<mergeCells count="2"><mergeCell ref="A1:'+end+'1"/><mergeCell ref="A2:'+end+'2"/></mergeCells>':'')));
 }
 const rel=(id:string,type:string,target:string)=>'<Relationship Id="'+id+'" Type="'+REL+'/'+type+'" Target="'+target+'"/>';
 zip.file("[Content_Types].xml",declaration+'<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'+sheets.map((_,i)=>'<Override PartName="/xl/worksheets/sheet'+(i+1)+'.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>').join("")+'</Types>');
 zip.file("_rels/.rels",declaration+'<Relationships xmlns="'+PKGREL+'">'+rel("rId1","officeDocument","xl/workbook.xml")+'</Relationships>');
 zip.file("xl/workbook.xml",declaration+'<workbook xmlns="'+NS+'" xmlns:r="'+REL+'"><sheets>'+names.map((n,i)=>'<sheet name="'+xml(n)+'" sheetId="'+(i+1)+'" r:id="rId'+(i+1)+'"/>').join("")+'</sheets></workbook>');
 zip.file("xl/_rels/workbook.xml.rels",declaration+'<Relationships xmlns="'+PKGREL+'">'+sheets.map((_,i)=>rel("rId"+(i+1),"worksheet","worksheets/sheet"+(i+1)+".xml")).join("")+rel("rId"+(sheets.length+1),"styles","styles.xml")+'</Relationships>');
 zip.file("xl/styles.xml",styles);sheets.forEach((s,i)=>zip.file("xl/worksheets/sheet"+(i+1)+".xml",s));
 const buffer=await zip.generateAsync({type:"arraybuffer",compression:"DEFLATE"});return new Blob([buffer],{type:"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"});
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
