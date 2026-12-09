/* ---------- HWPX 내보내기(브라우저): 회색파랑이 한글 양식(HWPX_B64, build가 넣음)을 풀어 본문 쪽을 한글 문단·표로 바꿔 넣고 .hwpx로 내려받는다.
   scripts/export-hwpx.ps1을 그대로 옮긴 것이다. 한글 모양 규칙을 바꿀 때는 두 곳을 함께 고친다.
   입력은 지금 터미널 화면의 문서(직접 편집·추가 문단·넣은 그림 반영, 지운 부분·형식에서 숨긴 부분 제외) ---------- */
const HWPX_B64=/*{{HWPX}}*/'';
const HWPX=(()=>{
const HPX=75,TEXTW=48190;
const esc=s=>String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;').replace(/'/g,'&apos;');
const decT=document.createElement('textarea');
const dec=s=>{decT.innerHTML=s;return decT.value;};
const num=d=>String(+(+d).toFixed(6));
const te=new TextEncoder(),td=new TextDecoder();

/* ---------- zip ---------- */
async function pipe(u8,ts){return new Uint8Array(await new Response(new Blob([u8]).stream().pipeThrough(ts)).arrayBuffer());}
const inflate=u8=>pipe(u8,new DecompressionStream('deflate-raw'));
const deflate=u8=>pipe(u8,new CompressionStream('deflate-raw'));
function b64(s){const b=atob(s),u=new Uint8Array(b.length);for(let i=0;i<b.length;i++)u[i]=b.charCodeAt(i);return u;}
async function unzip(u8){
  const dv=new DataView(u8.buffer,u8.byteOffset,u8.byteLength);let e=u8.length-22;while(e>=0&&dv.getUint32(e,true)!==0x06054b50)e--;
  if(e<0)throw new Error('양식 압축 파일을 읽지 못했습니다');
  const n=dv.getUint16(e+10,true);let p=dv.getUint32(e+16,true);const out=[];
  for(let i=0;i<n;i++){
    const meth=dv.getUint16(p+10,true),csz=dv.getUint32(p+20,true),nl=dv.getUint16(p+28,true),xl=dv.getUint16(p+30,true),cl=dv.getUint16(p+32,true),off=dv.getUint32(p+42,true);
    const name=td.decode(u8.subarray(p+46,p+46+nl)),s=off+30+dv.getUint16(off+26,true)+dv.getUint16(off+28,true),raw=u8.subarray(s,s+csz);
    out.push({name,data:meth===0?raw.slice():await inflate(raw)});p+=46+nl+xl+cl;}
  return out;
}
let CT=null;
function crc(b){if(!CT){CT=new Uint32Array(256);for(let i=0;i<256;i++){let c=i;for(let k=0;k<8;k++)c=c&1?0xEDB88320^(c>>>1):c>>>1;CT[i]=c>>>0;}}
  let r=0xFFFFFFFF;for(let i=0;i<b.length;i++)r=CT[(r^b[i])&0xFF]^(r>>>8);return (r^0xFFFFFFFF)>>>0;}
/* mimetype은 맨 앞·무압축(method 0)이어야 한글이 연다 */
async function zip(entries){
  const parts=[],cen=[];let off=0;const d=new Date();
  const dt=((d.getFullYear()-1980)<<9)|((d.getMonth()+1)<<5)|d.getDate(),tm=(d.getHours()<<11)|(d.getMinutes()<<5)|(d.getSeconds()>>1);
  for(const e of entries){
    const store=e.name==='mimetype',raw=e.data,data=store?raw:await deflate(raw),nm=te.encode(e.name),c=crc(raw),flag=store?0:0x0800,meth=store?0:8;
    const h=new DataView(new ArrayBuffer(30));
    h.setUint32(0,0x04034b50,true);h.setUint16(4,20,true);h.setUint16(6,flag,true);h.setUint16(8,meth,true);h.setUint16(10,tm,true);h.setUint16(12,dt,true);
    h.setUint32(14,c,true);h.setUint32(18,data.length,true);h.setUint32(22,raw.length,true);h.setUint16(26,nm.length,true);h.setUint16(28,0,true);
    parts.push(new Uint8Array(h.buffer),nm,data);
    const g=new DataView(new ArrayBuffer(46));
    g.setUint32(0,0x02014b50,true);g.setUint16(4,20,true);g.setUint16(6,20,true);g.setUint16(8,flag,true);g.setUint16(10,meth,true);g.setUint16(12,tm,true);g.setUint16(14,dt,true);
    g.setUint32(16,c,true);g.setUint32(20,data.length,true);g.setUint32(24,raw.length,true);g.setUint16(28,nm.length,true);g.setUint32(42,off,true);
    cen.push(new Uint8Array(g.buffer),nm);off+=30+nm.length+data.length;}
  const cdLen=cen.reduce((s,a)=>s+a.length,0),end=new DataView(new ArrayBuffer(22));
  end.setUint32(0,0x06054b50,true);end.setUint16(8,entries.length,true);end.setUint16(10,entries.length,true);end.setUint32(12,cdLen,true);end.setUint32(16,off,true);
  return new Blob([...parts,...cen,new Uint8Array(end.buffer)],{type:'application/hwp+zip'});
}

/* ---------- HTML 도우미 ---------- */
const VOID=['img','br','col','hr','input','meta','link','wbr'];
function children(html){
  const out=[];let i=0;const n=html.length;
  while(i<n){
    const lt=html.indexOf('<',i);if(lt<0)break;
    if(html.startsWith('<!--',lt)){const e=html.indexOf('-->',lt);if(e<0)break;i=e+3;continue;}
    const m=/^<([a-zA-Z][\w-]*)([^>]*)>/.exec(html.slice(lt));if(!m){i=lt+1;continue;}
    const tag=m[1].toLowerCase(),attrs=m[2],openEnd=lt+m[0].length;
    if(VOID.includes(tag)||attrs.trimEnd().endsWith('/')){out.push({tag,attrs,inner:'',outer:m[0]});i=openEnd;continue;}
    let depth=1,j=openEnd,closeStart=n;const re=new RegExp('<(/?)'+tag+'\\b[^>]*>','gi');re.lastIndex=openEnd;let mm;
    while(depth>0){mm=re.exec(html);if(!mm){j=n;break;}if(mm[1]==='/')depth--;else if(!mm[0].endsWith('/>'))depth++;j=mm.index+mm[0].length;if(depth===0)closeStart=mm.index;}
    out.push({tag,attrs,inner:html.slice(openEnd,closeStart),outer:html.slice(lt,j)});i=j;
  }
  return out;
}
function attr(a,name){const m=new RegExp('\\b'+name+'\\s*=\\s*"([^"]*)"').exec(a);if(m)return m[1];if(new RegExp('\\b'+name+'(\\s|$|>)').test(a))return '';return null;}
const hasClass=(a,c)=>{const v=attr(a,'class');return v!=null&&(' '+v+' ').includes(' '+c+' ');};
const textOf=h=>dec(h.replace(/<br\s*\/?>/gi,' ').replace(/<[^>]+>/g,'')).trim().replace(/\s+/g,' ');

function convert(tpl,pages,imgs){
  const F=new Map(tpl.map(f=>[f.name,f.data])),T=n=>td.decode(F.get(n));
  let header=T('Contents/header.xml');const secXml=T('Contents/section0.xml');let hpf=T('Contents/content.hpf');
  /* 양식 문단(맨 위 수준) */
  const PROTO=[];{let i=secXml.indexOf('<hp:p ');while(i>=0){let d=0,j=secXml.length;const re=/<hp:p\b[^>]*?(\/?)>|<\/hp:p>/g;re.lastIndex=i;let m;
    while((m=re.exec(secXml))){if(m[0].startsWith('</'))d--;else if(m[1]!=='/')d++;if(d===0){j=re.lastIndex;break;}}PROTO.push(secXml.slice(i,j));i=secXml.indexOf('<hp:p ',j);}}
  const findProto=(f,what)=>{const p=PROTO.find(f);if(!p)throw new Error('양식에서 찾지 못함: '+what);return p;};
  const pFirst=PROTO[0];
  let secRun=(/<hp:run [^>]*>\s*<hp:secPr[\s\S]*?<\/hp:run>/.exec(pFirst)||[''])[0];
  const pnum=(/<hp:ctrl><hp:pageNum [^>]*\/><\/hp:ctrl>/.exec(pFirst)||[''])[0];
  if(!secRun)throw new Error('양식의 구역 설정을 찾지 못했습니다');
  secRun+='<hp:run charPrIDRef="9">'+pnum+'</hp:run>';
  const pHead=findProto(p=>/colCnt="2"/.test(p)&&/styleIDRef="2"/.test(p)&&/binaryItemIDRef/.test(p),'머리표');
  const pL1=findProto(p=>/<hp:rect/.test(p)&&/styleIDRef="3"/.test(p),'개요 1');
  const pL2=findProto(p=>/<hp:rect/.test(p)&&/styleIDRef="4"/.test(p),'개요 2');
  const pL3=findProto(p=>/<hp:rect/.test(p)&&/styleIDRef="5"/.test(p),'개요 3');
  const pBoxTitle=findProto(p=>/rowCnt="4" colCnt="3"/.test(p)&&/<hp:tc [^>]*borderFillIDRef="9"/.test(p),'제목 상자');
  const pBoxDash=findProto(p=>/rowCnt="1" colCnt="1"/.test(p)&&/<hp:tc [^>]*borderFillIDRef="41"/.test(p),'점선 상자');

  let uid=1800000000;const nextId=()=>++uid;
  const renewIds=x=>x.replace(/instid="\d+"/g,()=>'instid="'+nextId()+'"').replace(/(<hp:(?:container|rect|tbl|pic) id=")(\d{3,})"/g,(m,a)=>a+nextId()+'"');
  const setTexts=(x,texts)=>{let i=0;return x.replace(/<hp:t>[^<]*<\/hp:t>/g,m=>{const k=i++;return k<texts.length&&texts[k]!=null?'<hp:t>'+esc(texts[k])+'</hp:t>':m;});};

  /* 머리(header.xml)에 더할 글자·문단 모양, 테두리 */
  const count=tag=>+((new RegExp('<hh:'+tag+' itemCnt="(\\d+)"').exec(header)||[0,0])[1]);
  const CHAR0=count('charProperties');let charNext=CHAR0,paraNext=count('paraProperties'),bfNext=count('borderFills')+1;
  let addChar='',addPara='',addBf='';const cache=new Map();
  const baseXml=(kind,id)=>{const re=new RegExp('<hh:'+kind+' id="'+id+'"[\\s\\S]*?</hh:'+kind+'>');const m=re.exec(header)||re.exec(addChar+addPara);if(!m)throw new Error(kind+' '+id+' 없음');return m[0];};
  function charPr(base,o){o=o||{};const k='c|'+base+'|'+!!o.bold+'|'+(o.color||'')+'|'+(o.shade||'')+'|'+(o.height||0);
    if(cache.has(k))return cache.get(k);
    let x=baseXml('charPr',base);const isBold=/<hh:bold\/>/.test(x);
    if(!o.bold&&!o.color&&!o.shade&&!o.height&&!isBold){cache.set(k,base);return base;}
    const id=charNext++;x=x.replace(/^<hh:charPr id="\d+"/,'<hh:charPr id="'+id+'"');
    if(o.height)x=x.replace(/ height="\d+"/,' height="'+o.height+'"');
    if(o.color)x=x.replace(/textColor="[^"]*"/,'textColor="'+o.color+'"');
    if(o.shade)x=x.replace(/shadeColor="[^"]*"/,'shadeColor="'+o.shade+'"');
    if(o.bold&&!isBold)x=x.replace('<hh:underline','<hh:bold/><hh:underline');
    if(!o.bold&&isBold)x=x.replace('<hh:bold/>','');
    addChar+=x;cache.set(k,id);return id;}
  function paraPr(base,o){o=o||{};const k='p|'+base+'|'+JSON.stringify(o);if(cache.has(k))return cache.get(k);
    let x=baseXml('paraPr',base);const id=paraNext++;x=x.replace(/^<hh:paraPr id="\d+"/,'<hh:paraPr id="'+id+'"');
    if(o.align)x=x.replace(/<hh:align horizontal="\w+"/,'<hh:align horizontal="'+o.align+'"');
    if(o.line)x=x.replace(/<hh:lineSpacing type="PERCENT" value="\d+"/g,'<hh:lineSpacing type="PERCENT" value="'+o.line+'"');
    if(o.left!=null)x=x.replace(/<hc:left value="-?\d+"/g,'<hc:left value="'+o.left+'"');
    if(o.intent!=null)x=x.replace(/<hc:intent value="-?\d+"/g,'<hc:intent value="'+o.intent+'"');
    if(o.heading)x=x.replace(/<hh:heading [^>]*\/>/,o.heading);
    if(o.wrap)x=x.replace(/lineWrap="\w+"/,'lineWrap="'+o.wrap+'"');
    addPara+=x;cache.set(k,id);return id;}
  function borderFill(l,r,t,b,fill){const k='b|'+l+'|'+r+'|'+t+'|'+b+'|'+(fill||'');if(cache.has(k))return cache.get(k);
    const side=(nm,v)=>{if(!v||v==='NONE')return '<hh:'+nm+' type="NONE" width="0.12 mm" color="#000000"/>';const p=v.split('|');return '<hh:'+nm+' type="'+p[0]+'" width="'+p[1]+' mm" color="'+p[2]+'"/>';};
    const id=bfNext++;
    let x='<hh:borderFill id="'+id+'" threeD="0" shadow="0" centerLine="NONE" breakCellSeparateLine="0"><hh:slash type="NONE" Crooked="0" isCounter="0"/><hh:backSlash type="NONE" Crooked="0" isCounter="0"/>'+
      side('leftBorder',l)+side('rightBorder',r)+side('topBorder',t)+side('bottomBorder',b)+'<hh:diagonal type="SOLID" width="0.1 mm" color="#000000"/>';
    if(fill)x+='<hc:fillBrush><hc:winBrush faceColor="'+fill+'" hatchColor="'+fill+'" alpha="0"/></hc:fillBrush>';
    addBf+=x+'</hh:borderFill>';cache.set(k,id);return id;}

  /* 양식 번호(회색파랑이): 본문 글자 9, 표 글자 「표」 스타일(스타일 id 1: 문단 25 + 글자 10), 글머리 ❑❍(번호 32) -ㆍ(번호 5) */
  const C_BODY=9,C_CELL=27,C_CELLB=29,S_CELL=1,C_TCELL=10,P_PLAIN=55;
  const P_BUL={'d-b2':72,'d-b3':75,'d-b4':76};P_BUL['d-b1']=paraPr(72,{heading:'<hh:heading type="NUMBER" idRef="32" level="1"/>'});
  const P_BN=paraPr(55,{left:4050,intent:-1950});
  const P_CELL_L=paraPr(25,{align:'LEFT'}),P_CELL_C=paraPr(25,{align:'CENTER'}),P_CELL_R=paraPr(25,{align:'RIGHT'}),P_CELL_J=paraPr(25,{align:'JUSTIFY'});
  const P_FIG={c:paraPr(50,{align:'CENTER'}),l:paraPr(50,{align:'LEFT'}),r:paraPr(50,{align:'RIGHT'})};
  const P_CAP=paraPr(55,{align:'CENTER',line:130}),P_OBJ=paraPr(50,{align:'LEFT'});
  const ALIGN={l:'LEFT',c:'CENTER',r:'RIGHT',j:'JUSTIFY',d:'DISTRIBUTE'};

  /* 그림 */
  let imgNo=Math.max(0,...[...hpf.matchAll(/id="image(\d+)"/g)].map(m=>+m[1]));
  const imgMap=new Map(),newFiles=[];let hpfAdd='';
  function addImg(key){if(imgMap.has(key))return imgMap.get(key);const g=imgs[key];if(!g)return null;
    imgNo++;const bid='image'+imgNo;newFiles.push({name:'BinData/'+bid+'.'+g.ext,data:g.bytes});
    hpfAdd+='<opf:item id="'+bid+'" href="BinData/'+bid+'.'+g.ext+'" media-type="image/'+g.ext+'" isEmbeded="1"/>';
    const r={id:bid,w:g.w,h:g.h};imgMap.set(key,r);return r;}
  function pic(img,w){const ow=img.w*HPX,oh=img.h*HPX,h=Math.round(w*img.h/img.w),sx=num(w/ow),sy=num(h/oh);
    return '<hp:pic id="'+nextId()+'" zOrder="0" numberingType="PICTURE" textWrap="TOP_AND_BOTTOM" textFlow="BOTH_SIDES" lock="0" dropcapstyle="None" href="" groupLevel="0" instid="'+nextId()+'" reverse="0">'+
    '<hp:offset x="0" y="0"/><hp:orgSz width="'+ow+'" height="'+oh+'"/><hp:curSz width="'+w+'" height="'+h+'"/><hp:flip horizontal="0" vertical="0"/>'+
    '<hp:rotationInfo angle="0" centerX="'+Math.round(w/2)+'" centerY="'+Math.round(h/2)+'" rotateimage="1"/>'+
    '<hp:renderingInfo><hc:transMatrix e1="1" e2="0" e3="0" e4="0" e5="1" e6="0"/><hc:scaMatrix e1="'+sx+'" e2="0" e3="0" e4="0" e5="'+sy+'" e6="0"/><hc:rotMatrix e1="1" e2="0" e3="0" e4="0" e5="1" e6="0"/></hp:renderingInfo>'+
    '<hc:img binaryItemIDRef="'+img.id+'" bright="0" contrast="0" effect="REAL_PIC" alpha="0"/>'+
    '<hp:imgRect><hc:pt0 x="0" y="0"/><hc:pt1 x="'+ow+'" y="0"/><hc:pt2 x="'+ow+'" y="'+oh+'"/><hc:pt3 x="0" y="'+oh+'"/></hp:imgRect>'+
    '<hp:imgClip left="0" right="'+ow+'" top="0" bottom="'+oh+'"/><hp:inMargin left="0" right="0" top="0" bottom="0"/><hp:imgDim dimwidth="'+ow+'" dimheight="'+oh+'"/><hp:effects/>'+
    '<hp:sz width="'+w+'" widthRelTo="ABSOLUTE" height="'+h+'" heightRelTo="ABSOLUTE" protect="0"/>'+
    '<hp:pos treatAsChar="1" affectLSpacing="0" flowWithText="1" allowOverlap="0" holdAnchorAndSO="0" vertRelTo="PARA" horzRelTo="PARA" vertAlign="TOP" horzAlign="LEFT" vertOffset="0" horzOffset="0"/>'+
    '<hp:outMargin left="0" right="0" top="0" bottom="0"/></hp:pic>';}

  /* 글 안쪽 → 문단 목록(문단 = 글 조각 {t,b,tbd,red,blue,note}) */
  function inline(html){
    const paras=[];let cur=[];const stack=[];
    for(const m of html.matchAll(/<[^>]+>|[^<]+/g)){const v=m[0];
      if(v[0]==='<'){
        if(/^<br/i.test(v)){paras.push(cur);cur=[];continue;}
        if(/^<\//.test(v)){if(stack.length){const top=stack.pop();if(top==='note'){paras.push(cur);cur=[];}}continue;}
        if(/^<(img|col|wbr)/i.test(v))continue;
        let f='';
        if(/^<(b|strong)[\s>]/i.test(v))f='b';
        else if(/class="[^"]*\btbd\b/.test(v))f='tbd';
        else if(/class="[^"]*\b(d-red|d-c-red)\b/.test(v))f='red';
        else if(/class="[^"]*\bd-c-blue\b/.test(v))f='blue';
        else if(/class="[^"]*\bd-cnote\b/.test(v)){f='note';paras.push(cur);cur=[];}
        stack.push(f);continue;}
      const t=dec(v).replace(/[\r\n\t]+/g,' ');if(!t)continue;
      cur.push({t,b:stack.includes('b'),tbd:stack.includes('tbd'),red:stack.includes('red'),blue:stack.includes('blue'),note:stack.includes('note')});}
    paras.push(cur);
    const res=[];for(const p of paras){if(p.length){p[0].t=p[0].t.replace(/^\s+/,'');p[p.length-1].t=p[p.length-1].t.replace(/\s+$/,'');}
      if(p.map(r=>r.t).join('').trim())res.push(p);}
    if(!res.length)res.push([]);return res;}
  function runs(rs,baseChar,noteChar){let s='';
    for(const r of rs){if(!r.t)continue;const b=r.note&&noteChar?noteChar:baseChar;let color='',shade='';
      if(r.red)color='#FF0000';if(r.blue)color='#03689D';if(r.tbd){shade='#FEF3C7';color='#92400E';}
      /* 굵은 바탕 글자(표 머리 등)는 굵게 유지 */
      const bb=/<hh:bold\/>/.test(baseXml('charPr',b));
      s+='<hp:run charPrIDRef="'+charPr(b,{bold:!!r.b||bb,color,shade})+'"><hp:t>'+esc(r.t)+'</hp:t></hp:run>';}
    return s||'<hp:run charPrIDRef="'+baseChar+'"><hp:t/></hp:run>';}
  /* 한글이 저장한 문단엔 늘 줄 배치(linesegarray)가 있다. 없으면 보안 확인에 걸려 열리지 않으므로 자리표시 값을 넣는다 */
  const LINESEG='<hp:linesegarray><hp:lineseg textpos="0" vertpos="0" vertsize="1400" textheight="1400" baseline="1190" spacing="1400" horzpos="0" horzsize="48188" flags="393216"/></hp:linesegarray>';
  const para=(pp,rx,pb,style)=>'<hp:p id="0" paraPrIDRef="'+pp+'" styleIDRef="'+(style||0)+'" pageBreak="'+(pb?1:0)+'" columnBreak="0" merged="0">'+rx+LINESEG+'</hp:p>';
  const objPara=(obj,pp)=>para(pp||P_OBJ,'<hp:run charPrIDRef="'+C_BODY+'">'+obj+'<hp:t/></hp:run>');

  /* 표 */
  function table(cells,colW,rowH,tblBf,margin,marginLR){if(margin==null)margin=141;if(marginLR==null)marginLR=510;
    const rows=rowH.length,cols=colW.length,W=colW.reduce((a,b)=>a+b,0),H=rowH.reduce((a,b)=>a+b,0);
    let s='<hp:tbl id="'+nextId()+'" zOrder="0" numberingType="TABLE" textWrap="TOP_AND_BOTTOM" textFlow="BOTH_SIDES" lock="0" dropcapstyle="None" pageBreak="CELL" repeatHeader="1" rowCnt="'+rows+'" colCnt="'+cols+'" cellSpacing="0" borderFillIDRef="'+tblBf+'" noAdjust="0">'+
      '<hp:sz width="'+W+'" widthRelTo="ABSOLUTE" height="'+H+'" heightRelTo="ABSOLUTE" protect="0"/>'+
      '<hp:pos treatAsChar="1" affectLSpacing="0" flowWithText="1" allowOverlap="0" holdAnchorAndSO="0" vertRelTo="PARA" horzRelTo="PARA" vertAlign="TOP" horzAlign="LEFT" vertOffset="0" horzOffset="0"/>'+
      '<hp:outMargin left="0" right="0" top="0" bottom="0"/><hp:inMargin left="'+marginLR+'" right="'+marginLR+'" top="'+margin+'" bottom="'+margin+'"/>';
    for(let r=0;r<rows;r++){s+='<hp:tr>';
      for(const c of cells.filter(x=>x.r===r).sort((a,b)=>a.c-b.c)){let w=0,h=0;for(let k=c.c;k<c.c+c.cs;k++)w+=colW[k]||0;for(let k=c.r;k<c.r+c.rs;k++)h+=rowH[k]||0;
        s+='<hp:tc name="" header="'+(r===0&&c.head?1:0)+'" hasMargin="0" protect="0" editable="0" dirty="0" borderFillIDRef="'+c.bf+'">'+
          '<hp:subList id="" textDirection="HORIZONTAL" lineWrap="BREAK" vertAlign="'+(c.va||'CENTER')+'" linkListIDRef="0" linkListNextIDRef="0" textWidth="0" textHeight="0" hasTextRef="0" hasNumRef="0">'+c.paras+'</hp:subList>'+
          '<hp:cellAddr colAddr="'+c.c+'" rowAddr="'+c.r+'"/><hp:cellSpan colSpan="'+c.cs+'" rowSpan="'+c.rs+'"/><hp:cellSz width="'+w+'" height="'+h+'"/><hp:cellMargin left="'+marginLR+'" right="'+marginLR+'" top="'+margin+'" bottom="'+margin+'"/></hp:tc>';}
      s+='</hp:tr>';}
    return s+'</hp:tbl>';}
  const colWidths=h=>[...h.matchAll(/<col\b([^>]*)>/g)].map(m=>{const x=/width:\s*([\d.]+)px/.exec(m[1]);return x?+x[1]:-1;});
  function fitWidths(px,ncols,total){px=px.slice();while(px.length<ncols)px.push(-1);
    const fixed=px.filter(v=>v>0).reduce((a,b)=>a+b,0),free=px.filter(v=>v<=0).length,restPx=Math.max(40,642-fixed);
    const w=px.map(v=>v>0?v:restPx/Math.max(1,free)),sum=w.reduce((a,b)=>a+b,0);
    const res=w.map(v=>Math.floor(v*total/sum));res[res.length-1]+=total-res.reduce((a,b)=>a+b,0);return res;}
  function estHeight(text,cellW,charH){const inner=Math.max(1000,cellW-1020);let len=0;for(const ch of text)len+=ch.codePointAt(0)>0x2E80?charH:Math.round(charH*0.55);
    return Math.round(Math.max(1,Math.ceil(len/inner))*charH*1.3+600);}
  function cellParas(html,al,head,cellW,oneLine){
    const base=head?charPr(C_TCELL,{bold:true}):C_TCELL;
    let pp=P_CELL_L;if(head||al==='c')pp=P_CELL_C;else if(al==='r')pp=P_CELL_R;else if(al==='j'||al==='d')pp=P_CELL_J;
    const note=charPr(C_TCELL,{height:900,color:'#333333'});let s='';
    for(const fm of html.matchAll(/<figure\b[\s\S]*?<\/figure>/g)){const k=(/\{\{(\w+)\}\}/.exec(fm[0])||[])[1];const img=k?addImg(k):null;
      if(img)s+=objPara(pic(img,Math.round((cellW-1020)*0.95)),P_FIG.c);}
    html=html.replace(/<figure\b[\s\S]*?<\/figure>/g,'');
    for(const p of inline(html)){const ppl=oneLine?paraPr(pp,{wrap:'SQUEEZE'}):pp;s+=para(ppl,runs(p,base,note),false,S_CELL);}
    return s;}
  /* 일반 표(table.d-t): 회색 머리 행, 안쪽 가는 #999 선, 바깥 세로선 없음 */
  function convTable(outer,timeline){
    const grid=[...outer.matchAll(/<tr\b[^>]*>([\s\S]*?)<\/tr>/g)].map(r=>[...r[1].matchAll(/<(t[hd])\b([^>]*)>([\s\S]*?)<\/t[hd]>/g)]);
    let ncols=0;for(const row of grid){let c=0;for(const cm of row){const cs=attr(cm[2],'colspan');c+=cs?+cs:1;}ncols=Math.max(ncols,c);}
    const colW=fitWidths(colWidths(outer),ncols,TEXTW),cells=[],rowH=[];
    const kFill=['#E6EEF7','#C1D6ED','#A0BEE0','#719FD1','#2B5686','#18304B','#0E1C2C'];
    for(let r=0;r<grid.length;r++){let c=0,maxH=0;
      for(const cm of grid[r]){const tag=cm[1],at=cm[2];let inn=cm[3];
        const cs=+(attr(at,'colspan')||1),rs=+(attr(at,'rowspan')||1),head=tag==='th',first=c===0,last=c+cs>=ncols;
        const line='SOLID|0.12|#999999',topLine=r===0?'SOLID|0.4|#333333':line;let bf;
        if(head)bf=borderFill(first?'NONE':line,last?'NONE':line,topLine,'SOLID|0.12|#999999','#E5E5E5');
        else if(timeline&&hasClass(at,'k'))bf=borderFill('NONE','NONE',line,line,kFill[Math.min(r-1,kFill.length-1)]);
        else bf=borderFill(first||(timeline&&c===1)?'NONE':line,last?'NONE':line,line,line);
        let w=0;for(let k=c;k<Math.min(ncols,c+cs);k++)w+=colW[k];
        let al=attr(at,'data-al');if(timeline&&hasClass(at,'d')){al='c';inn='<b>'+inn+'</b>';}
        const paras=cellParas(inn,al,head,w,attr(at,'data-fit')!=null);
        const va={t:'TOP',b:'BOTTOM'}[attr(at,'data-va')]||'CENTER';
        cells.push({r,c,rs,cs,bf,paras,va,head});
        let hh=estHeight(textOf(inn),w,1100);if(/<figure/.test(inn))hh=2000;if(rs===1&&hh>maxH)maxH=hh;c+=cs;}
      if(timeline&&r>0)maxH=Math.max(maxH,4650);rowH.push(Math.max(maxH,1700));}
    return objPara(table(cells,colW,rowH,borderFill('NONE','NONE','NONE','NONE'),141,510));}
  /* 흐름도(div.d-flow) */
  function convFlow(inner){
    const st=children(inner).filter(e=>hasClass(e.attrs,'st')),n=st.length;if(!n)return '';
    const arW=900,boxW=Math.floor((TEXTW-arW*(n-1))/n),colW=[];for(let i=0;i<n;i++){colW.push(boxW);if(i<n-1)colW.push(arW);}
    colW[colW.length-1]+=TEXTW-colW.reduce((a,b)=>a+b,0);
    const gray='SOLID|0.12|#999999',blue='SOLID|0.12|#03689D';
    const cLab=charPr(C_CELLB,{height:950,bold:true}),cLabK=charPr(C_CELLB,{height:950,bold:true,color:'#FFFFFF'}),cBody=charPr(C_CELL,{height:1000}),cAr=charPr(C_CELL,{height:1000,color:'#03689D'});
    const cells=[];const NB=borderFill('NONE','NONE','NONE','NONE');
    for(let i=0;i<n;i++){const k=hasClass(st[i].attrs,'k'),lab=(/<i\b[^>]*>([\s\S]*?)<\/i>/.exec(st[i].inner)||[,''])[1],body=(/<b\b[^>]*>([\s\S]*?)<\/b>/.exec(st[i].inner)||[,''])[1];
      const ln=k?blue:gray,bfL=borderFill(ln,ln,ln,ln,k?'#03689D':'#E5E5E5'),bfB=borderFill(ln,ln,ln,ln),col=i*2;
      let lp='';for(const p of inline(lab))lp+=para(P_CELL_C,runs(p,k?cLabK:cLab));
      let bp='';for(const p of inline(body))bp+=para(P_CELL_C,runs(p,cBody));
      cells.push({r:0,c:col,rs:1,cs:1,bf:bfL,paras:lp},{r:1,c:col,rs:1,cs:1,bf:bfB,paras:bp});
      if(i<n-1)cells.push({r:0,c:col+1,rs:2,cs:1,bf:NB,paras:para(P_CELL_C,'<hp:run charPrIDRef="'+cAr+'"><hp:t>\u25B6</hp:t></hp:run>')});}
    return objPara(table(cells,colW,[1700,3200],NB,100,100));}
  const figKey=o=>(/\{\{(\w+)\}\}/.exec(o)||[])[1]||'';
  const figPct=o=>{const m=/<img\b[^>]*style="[^"]*width:\s*([\d.]+)%/.exec(o);return m?+m[1]:60;};
  const capOf=o=>(/<figcaption[^>]*>([\s\S]*?)<\/figcaption>/.exec(o)||[,''])[1];
  function convFigure(el){const k=figKey(el.outer),img=k?addImg(k):null;if(!img)return '';
    let al=attr(el.attrs,'data-al');if(!al||!P_FIG[al])al='c';
    let x=objPara(pic(img,Math.round(TEXTW*figPct(el.outer)/100)),P_FIG[al]);const cap=capOf(el.outer);
    if(cap)x+=para(P_CAP,runs(inline(cap)[0],charPr(C_CELL,{height:1000,color:'#333333'})));return x;}
  function convFigRow(el){const figs=children(el.inner).filter(e=>e.tag==='figure');if(!figs.length)return '';
    const m=/width:\s*([\d.]+)%/.exec(el.attrs),pct=m?+m[1]:100,total=Math.round(TEXTW*pct/100),gap=1050;
    const flex=figs.map(f=>{const x=/flex:\s*([\d.]+)/.exec(f.attrs);return x?+x[1]:1;}),sumF=flex.reduce((a,b)=>a+b,0),avail=total-gap*(figs.length-1);
    const cells=[],colW=[],NB=borderFill('NONE','NONE','NONE','NONE');let maxH=0,col=0;
    figs.forEach((f,i)=>{const w=Math.round(avail*flex[i]/sumF),k=figKey(f.outer),img=k?addImg(k):null,pw=Math.round(w*figPct(f.outer)/100);
      let cx=img?objPara(pic(img,pw),P_FIG.c):para(P_CELL_C,'');const cap=capOf(f.outer);
      if(cap)cx+=para(P_CAP,runs(inline(cap)[0],charPr(C_CELL,{height:1000,color:'#333333'})));
      if(img){const hh=Math.round(pw*img.h/img.w);if(hh>maxH)maxH=hh;}
      cells.push({r:0,c:col,rs:1,cs:1,bf:NB,paras:cx,va:'TOP'});colW.push(w);col++;
      if(i<figs.length-1){cells.push({r:0,c:col,rs:1,cs:1,bf:NB,paras:para(P_CELL_C,'')});colW.push(gap);col++;}});
    return objPara(table(cells,colW,[Math.max(1000,maxH)],NB,0,0),P_FIG.c);}
  /* 약식 머리표: 양식의 머리표를 복제해 글만 바꾼다. 폭 47600(본문 폭에 딱 맞지 않게), 가운데 */
  function convReportHead(outer){
    const title=textOf((/<td[^>]*class="t"[^>]*>([\s\S]*?)<\/td>/.exec(outer)||[,''])[1]);
    const r1=(/<tr[^>]*class="r1"[^>]*>([\s\S]*?)<\/tr>/.exec(outer)||[,''])[1];
    const tds=[...r1.matchAll(/<td\b[^>]*>([\s\S]*?)<\/td>/g)].map(m=>m[1]);
    const label=tds.length>0?textOf(tds[0]):null;let dept=null,date=null;
    if(tds.length>1){date=textOf((/<span[^>]*d-red[^>]*>([\s\S]*?)<\/span>/.exec(tds[1])||[,''])[1]);dept=textOf(tds[1].replace(/<span[^>]*d-red[^>]*>[\s\S]*?<\/span>/g,''));}
    let x=renewIds(setTexts(pHead,[title,label,dept,date]));
    const HEADW=47600,mW=/(<hp:tbl [^>]*>\s*<hp:sz width=")(\d+)"/.exec(x);
    if(mW){const d=+mW[2]-HEADW;if(d){x=x.replace(mW[0],mW[1]+HEADW+'"');
      x=x.replace(/(<hp:cellAddr colAddr="1" rowAddr="\d+"\s*\/>\s*<hp:cellSpan [^>]*\/>\s*<hp:cellSz width=")(\d+)/g,(m,a,v)=>a+(+v-d));}}
    const pid0=(/^<hp:p [^>]*paraPrIDRef="(\d+)"/.exec(x)||[])[1];
    if(pid0)x=x.replace(/^(<hp:p [^>]*paraPrIDRef=")\d+/,'$1'+paraPr(+pid0,{align:'CENTER'}));
    return x;}
  function convHeading(el){let t=textOf((/<span[^>]*class="t"[^>]*>([\s\S]*?)<\/span>/.exec(el.inner)||[,''])[1]);if(!t)t=textOf(el.inner);
    let proto=pL1;if(hasClass(el.attrs,'l2'))proto=pL2;else if(hasClass(el.attrs,'l3'))proto=pL3;
    else if(hasClass(el.attrs,'l4'))return para(paraPr(55),runs([{t,b:true}],C_BODY));
    return renewIds(setTexts(proto,[t])).replace(/ pageBreak="1"/g,' pageBreak="0"');}
  /* 참고 상자: 머리줄(.hd) 있으면 양식의 제목 상자, 없으면 점선 상자를 복제해 채운다 */
  function fillCell(tbl,col,row,paras,height){
    const re=new RegExp('<hp:tc [^>]*>(?:(?!</hp:tc>)[\\s\\S])*?<hp:cellAddr colAddr="'+col+'" rowAddr="'+row+'"\\s*/>[\\s\\S]*?</hp:tc>');
    const m=re.exec(tbl);if(!m)throw new Error('상자 칸 '+col+','+row+' 없음');
    let tc=m[0].replace(/(<hp:subList [^>]*>)[\s\S]*?(<\/hp:subList>)/,(z,a,b)=>a+paras+b);
    if(height)tc=tc.replace(/(<hp:cellSz width="\d+" height=")\d+"/,'$1'+height+'"');
    return tbl.slice(0,m.index)+tc+tbl.slice(m.index+m[0].length);}
  function convBox(el){
    const ch=children(el.inner),hd=ch.find(e=>e.tag==='div'&&hasClass(e.attrs,'hd')),lines=ch.filter(e=>e.tag==='p'),useTitle=!!hd;
    const proto=useTitle?pBoxTitle:pBoxDash;
    const bodyCell=useTitle?((/<hp:tc [^>]*>(?:(?!<\/hp:tc>)[\s\S])*?<hp:cellAddr colAddr="0" rowAddr="3"\s*\/>/.exec(proto)||[''])[0]):proto;
    let cNorm=+((/charPrIDRef="(\d+)"/.exec(bodyCell)||[,0])[1]),pBase=+((/paraPrIDRef="(\d+)"/.exec(bodyCell)||[,0])[1]);
    if(useTitle){cNorm=10;pBase=25;}
    const pLine=paraPr(pBase,{align:'LEFT',left:0,intent:-900}),pHd=paraPr(pBase,{align:'LEFT',left:0,intent:0});
    const hdRuns=[];
    if(hd){const sp=/<span[^>]*>([\s\S]*?)<\/span>/.exec(hd.inner),main=textOf(hd.inner.replace(/<span[^>]*>[\s\S]*?<\/span>/g,''));
      if(main)hdRuns.push({t:main,b:true});if(sp)hdRuns.push({t:' '+textOf(sp[1]),b:false});}
    let bodyXml='',len=0;
    if(hd&&!useTitle){bodyXml+=para(pHd,runs(hdRuns,cNorm));len+=1;}
    for(const p of lines)for(const rs of inline(p.inner)){rs.unshift({t:'- '});bodyXml+=para(pLine,runs(rs,cNorm));len+=Math.max(1,Math.ceil(rs.map(r=>r.t).join('').length/44));}
    if(!bodyXml)bodyXml=para(pLine,runs([],cNorm));
    const bodyH=Math.round(len*1100*1.75+800);let x,top;
    if(useTitle){x=fillCell(proto,1,0,para(pHd,runs(hdRuns,24)));x=fillCell(x,0,3,bodyXml,bodyH);top=2431;}
    else{x=fillCell(proto,0,0,bodyXml,bodyH);top=0;}
    x=x.replace(/(<hp:tbl [^>]*>\s*<hp:sz width="\d+" widthRelTo="\w+" height=")\d+"/,'$1'+(top+bodyH)+'"').replace(/ pageBreak="1"/g,' pageBreak="0"');
    return renewIds(x);}

  /* ---------- 본문 ---------- */
  let body='',text='',firstPara=true,secNo=0;const warn=[];
  for(const pg of pages){secNo++;let startOfPage=true,afterHead=false;
    for(const el of children(pg)){const a=el.attrs;let x='';
      if(attr(a,'data-pno')!=null||hasClass(a,'d-pno'))continue;
      if(el.tag==='table'&&hasClass(a,'d-rh'))x=convReportHead(el.outer);
      else if(el.tag==='div'&&hasClass(a,'d-h')){if(hasClass(a,'l1')&&!startOfPage&&!afterHead)body+=para(P_PLAIN,runs([],C_BODY));x=convHeading(el);}
      else if(el.tag==='p'){let pp=P_PLAIN,pre='';for(const b of ['d-b1','d-b2','d-b3','d-b4'])if(hasClass(a,b))pp=P_BUL[b];
        if(hasClass(a,'d-bn')){pp=P_BN;pre='\u203B ';}
        const al=attr(a,'data-al');
        for(const p of inline(el.inner)){if(pre){p.unshift({t:pre});pre='';}
          let ppx=pp;if(al&&ALIGN[al])ppx=paraPr(pp,{align:ALIGN[al]});if(attr(a,'data-fit')!=null)ppx=paraPr(ppx,{wrap:'SQUEEZE'});
          x+=para(ppx,runs(p,C_BODY));}}
      else if(el.tag==='table'&&hasClass(a,'d-tl'))x=convTable(el.outer,true);
      else if(el.tag==='table')x=convTable(el.outer,false);
      else if(el.tag==='figure')x=convFigure(el);
      else if(el.tag==='div'&&hasClass(a,'d-figrow'))x=convFigRow(el);
      else if(el.tag==='div'&&hasClass(a,'d-flow'))x=convFlow(el.inner);
      else if(el.tag==='div'&&hasClass(a,'d-refbox'))x=convBox(el);
      else{const t=textOf(el.inner);if(t){warn.push('<'+el.tag+' '+(attr(a,'class')||'')+'>');x=para(P_PLAIN,runs(inline(el.inner)[0],C_BODY));}}
      if(!x)continue;
      if(startOfPage&&secNo>1)x=x.replace(/^(<hp:p [^>]*?)pageBreak="0"/,'$1pageBreak="1"');
      if(firstPara){x=x.replace(/^(<hp:p [^>]*>)/,m=>m+secRun).replace(/^(<hp:p [^>]*?)pageBreak="1"/,'$1pageBreak="0"');firstPara=false;}
      body+=x;const t2=textOf(el.inner);if(t2)text+=t2+'\r\n';
      startOfPage=false;afterHead=el.tag==='table'&&hasClass(a,'d-rh');}}
  if(firstPara)throw new Error('본문 쪽이 없습니다');

  /* ---------- 부분 파일 ---------- */
  const out=new Map();
  out.set('Contents/section0.xml',secXml.slice(0,secXml.indexOf('<hp:p '))+body+'</hs:sec>');
  const addItems=(xml,tag,items,cnt)=>xml.replace(new RegExp('<hh:'+tag+' itemCnt="\\d+"'),'<hh:'+tag+' itemCnt="'+cnt+'"').replace('</hh:'+tag+'>',items+'</hh:'+tag+'>');
  header=addItems(header,'charProperties',addChar,charNext);header=addItems(header,'paraProperties',addPara,paraNext);header=addItems(header,'borderFills',addBf,bfNext-1);
  out.set('Contents/header.xml',header);
  hpf=hpf.replace('<opf:item id="section0"',hpfAdd+'<opf:item id="section0"').replace(/<opf:item id="(historylastdoc|versionlog\d+)"[^>]*\/>/g,'');
  const tt=(/<td[^>]*class="t"[^>]*>([\s\S]*?)<\/td>/.exec(pages.join(''))||[])[1];
  if(tt)hpf=hpf.replace(/<opf:title>[^<]*<\/opf:title>/,'<opf:title>'+esc(textOf(tt))+'</opf:title>');
  out.set('Contents/content.hpf',hpf);
  out.set('Preview/PrvText.txt',text.slice(0,1000));
  if(F.has('settings.xml'))out.set('settings.xml',T('settings.xml').replace(/paraIDRef="\d+"/g,'paraIDRef="0"'));
  return {out,newFiles,warn,secNo,images:imgMap.size,chars:charNext-CHAR0};
}

/* 양식 미리보기 그림은 양식 글이 찍혀 있으므로 같은 크기의 흰 그림으로 바꾼다 */
async function blankPng(u8){const dv=new DataView(u8.buffer,u8.byteOffset,u8.byteLength),w=dv.getUint32(16),h=dv.getUint32(20);
  const c=document.createElement('canvas');c.width=w||200;c.height=h||283;const g=c.getContext('2d');g.fillStyle='#fff';g.fillRect(0,0,c.width,c.height);
  return new Uint8Array(await (await new Promise(r=>c.toBlob(r,'image/png'))).arrayBuffer());}
function dataBytes(src){const m=/^data:image\/(\w+);base64,(.*)$/.exec(src);if(!m)return null;let ext=m[1].toLowerCase();if(ext==='jpeg')ext='jpg';if(ext==='svg+xml')return null;return {ext,bytes:b64(m[2])};}
function dims(img){return new Promise(ok=>{if(img.naturalWidth)return ok([img.naturalWidth,img.naturalHeight]);const im=new Image();im.onload=()=>ok([im.naturalWidth,im.naturalHeight]);im.onerror=()=>ok([0,0]);im.src=img.src;});}

/* pages: 내보낼 쪽 요소들(section.page). 반환: Blob(.hwpx) */
async function make(pageEls){
  if(!HWPX_B64)throw new Error('이 터미널에는 한글 양식이 들어 있지 않습니다(build로 다시 만드세요)');
  const tpl=await unzip(b64(HWPX_B64));
  /* 쪽 복제본 정리: 숨긴 것(지운 부분·형식에서 뺀 부분·삭제 예정 문단) 빼기, 한 줄 입력 감싸개 풀기, 그림은 {{k번호}}로 */
  const imgs={},srcKey=new Map(),pages=[];let k=0;
  for(const p of pageEls){const c=p.cloneNode(true);
    c.querySelectorAll('[hidden],.np-rm').forEach(e=>e.remove());
    c.querySelectorAll('.fitx').forEach(e=>e.replaceWith(...e.childNodes));
    const origImgs=[...p.querySelectorAll('img')],cl=[...c.querySelectorAll('img')];
    for(const im of cl){const src=im.getAttribute('src')||'';let key=srcKey.get(src);
      if(!key){const d=dataBytes(src);if(!d)continue;const o=origImgs.find(x=>x.getAttribute('src')===src)||im;const [w,h]=await dims(o);if(!w)continue;
        key='k'+(++k);srcKey.set(src,key);imgs[key]=Object.assign(d,{w,h});}
      im.setAttribute('src','{{'+key+'}}');}
    pages.push(c.innerHTML);}
  const R=convert(tpl,pages,imgs);
  /* XML이 깨지지 않았는지 확인 */
  for(const [n,s] of R.out)if(/\.(xml|hpf|rdf)$/.test(n)){const d=new DOMParser().parseFromString(s,'application/xml');if(d.querySelector('parsererror'))throw new Error('XML 오류: '+n);}
  const entries=[];
  for(const f of tpl){if(f.name.startsWith('DocHistory/'))continue;
    let data=R.out.has(f.name)?te.encode(R.out.get(f.name)):f.data;
    if(f.name==='Preview/PrvImage.png')data=await blankPng(f.data);
    entries.push({name:f.name,data});}
  if(!entries.some(e=>e.name==='Preview/PrvText.txt'))entries.push({name:'Preview/PrvText.txt',data:te.encode(R.out.get('Preview/PrvText.txt'))});
  entries.push(...R.newFiles);
  entries.sort((a,b)=>(b.name==='mimetype')-(a.name==='mimetype'));
  const blob=await zip(entries);
  return {blob,info:R};
}
return {make,ready:()=>!!HWPX_B64};
})();
