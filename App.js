const tabs=['Checklist','CPU analysis','Storage','Coverage','Evidence'];
const {rows,checks,inventory,policy}=db;
const colors={Fail:'#c95546',Warning:'#db9633',Pass:'#338b83','No Data':'#a3b5cb',Error:'#805397',Excluded:'#dfe6eb'};
const ranked=a=>[...a].sort((x,y)=>['Fail','Error','Warning','No Data','Pass','Excluded'].indexOf(x.Status)-['Fail','Error','Warning','No Data','Pass','Excluded'].indexOf(y.Status)||(x.Pct??-x.P95)-(y.Pct??-y.P95));
const cpu=rows.filter(r=>r.Kind==='CPU'),disks=rows.filter(r=>r.Kind==='Guest'),stores=rows.filter(r=>r.Kind==='Datastore');
const pct=n=>n==null?'—':Number(n.toFixed(2))+'%';
const names=a=>new Set(a.map(r=>r.Name)).size;
const issue=r=>['Fail','Warning'].includes(r.Status);
const rowButton=r=>btn(esc(r.Name),'detail',r.Name);
let kind='All checks',status='All states',period='Both windows',pool='All pools';
const pools=['All pools',...stores.map(r=>r.Name)];
const issues=a=>table(['Target','Detail','P95 load','Ready','Free GiB','Free %','Result'],a.map(r=>[rowButton(r),esc(r.Detail),pct(r.P95),pct(r.Ready),esc(r.Free),pct(r.Pct),pill(r.Status)]));
const checklist=()=>head('Environment health',esc(db.site)+' · '+inventory.length+' virtual machines · '+stores.length+' datastores',btn('Export checklist ↓','checks','','primary'))+
 `<div class="cards">${card('Overall',db.overall,'Inspect failed checks','status','Fail')}
 ${card('CPU pressure',names(cpu.filter(issue)),'Distinct VMs across both windows','tab',1)}
 ${card('Guest disk issues',disks.filter(issue).length,'Volumes below both limits','kind','Guest')}
 ${card('Evidence gaps',count(rows,r=>['Error','No Data'].includes(r.Status)),'Collection errors and missing rows','tab',3)}</div>`+
 panel('Operational checklist',table(['Check','Status','Affected targets','Fail','Warning','Pass','No data','Errors','Excluded'],checks.map(c=>[btn(c.Kind,'kind',c.Kind),pill(c.Status),c.Findings,c.Fail,c.Warning,c.Pass,c.Missing,c.Errors,c.Excluded])),btn('All evidence →','kind','All checks'))+
 '<div class="split">'+panel('CPU pressure by VM',table(['Peak window','P95 load','P95 ready','Status'],worst().slice(0,6).map(r=>[rowButton(r)+' · '+r.Detail,pct(r.P95),pct(r.Ready),pill(r.Status)])),btn('Analyze →','tab',1))+
 panel('Datastore free space','<div class="plotbox">'+stores.slice(0,6).map(r=>btn(`<span>${r.Name}</span><span class="track"><i style="width:${r.Pct}%;background:${colors[r.Status]}"></i></span><b>${pct(r.Pct)}</b>`,'detail',r.Name,'bar')).join('')+legend(Object.entries(colors).slice(0,3))+'</div>',btn('Storage →','tab',2))+'</div>'+
 '<div class="note">CPU results count each window separately. Affected targets count each VM once. Missing or excluded rows remain visible even when the checklist has a result.</div>';
function worst(){
 const m=new Map();
 for(const r of cpu.filter(issue)){
  const prev=m.get(r.Name);if(!prev||prev.P95<r.P95)m.set(r.Name,r);
 }
 return [...m.values()].sort((a,b)=>b.P95-a.P95)
}
function chart(r){
 const series=db.telemetry[r.Name+'/'+r.Detail];
 if(!series)return '<p>'+esc(r.Reason)+'</p>';
 const lines=[['CPU usage (%)','#126ca2',series.load]];
 if(series.ms.length)lines.push(['Ready per vCPU (%)','#d0762b',series.ms.map(n=>n/(r.Interval*10*r.vCPU))]);
 return plot(lines,Math.max(100,Math.ceil(r.Max/10)*10),r.Detail+' ago','Snapshot')+
 `<p>${r.Samples} samples · ${r.Interval}s interval · ${r.vCPU} vCPUs · Peak ${pct(r.Max)} · Ready peak ${pct(r.MaxReady)}</p>`
}
function compute(){
 const r=worst()[0]||cpu.find(x=>x.Samples);
 return head('CPU pressure','Nearest-rank P95 · ready milliseconds normalized by interval and vCPU count',btn('Browse both windows','kind','CPU','primary'))+
 (r?panel('Peak demand · '+r.Name+' / '+r.Detail,'<div class="plotbox">'+chart(r)+'</div>',btn('Inspect VM →','detail',r.Name)):'')+
 panel('Compare thresholds',`<div class="tools pad">${[['LoadFail','Load fail %'],['ReadyFail','Ready fail %'],['LoadWarn','Load warning %'],['ReadyWarn','Ready warning %']].map(([k,l])=>`<label>${l}<input id="${k}" type="number" min="0" step=".1" value="${policy[k]}"></label>`).join('')}${btn('Compare','compare','','primary')}</div><div id="compare" class="plotbox">Failure requires both P95 limits. Either warning limit is enough for a warning. The two peaks may occur at different times.</div>`)+
 panel('Highest load per affected VM',issues(worst()))}
function storage(){
 return head('Storage review','Datastore availability and guest filesystems use independent policies.',btn('Guest evidence →','kind','Guest','primary'))+
 panel('Datastores',issues(ranked(stores)))+
 `<div class="note">Available storage fails below ${policy.StoreFail}% and warns below ${policy.StoreWarn}%. Detached stores are reviewed separately. Guest volumes fail below both ${policy.DiskFail}% and ${policy.GiBFail} GiB. The warning pair is ${policy.DiskWarn}% and ${policy.GiBWarn} GiB.</div>`+
 panel('Guest volumes requiring review',issues(ranked(disks.filter(issue))))}
function coverage(){
 const gaps=rows.filter(r=>['No Data','Error','Excluded'].includes(r.Status));
 return head('Evidence coverage','Only powered-on workloads outside the system VM exclusions enter the audit.',btn('Export inventory ↓','inventory','','primary'))+
 '<div class="cards">'+['Audited','Powered off','System VM'].map(s=>card(s,count(inventory,v=>v.State===s),'View VM inventory','list',s)).join('')+card('Missing Ready',count(cpu,r=>r.Samples&&!r.ReadySamples),'Usage available without Ready','kind','CPU')+'</div>'+
 panel('Unmatched exclusion rules','<div class="plotbox">'+(db.corrections.map(esc).join(' · ')||'All rules matched')+'</div>')+
 panel('Excluded and unavailable evidence',table(['Target','Stage','Detail','Reason','Result'],gaps.map(r=>[rowButton(r),r.Kind,esc(r.Detail),esc(r.Reason),pill(r.Status)])))}
function selected(){
 return ranked(rows.filter(r=>(kind==='All checks'||r.Kind===kind)&&(status==='All states'||r.Status===status||status==='Findings'&&issue(r))&&(period==='Both windows'||r.Detail===period)&&(pool==='All pools'||r.Pool===pool||r.Name===pool)&&[r.Name,r.Detail,r.Reason,r.Pool,r.Tools].join(' ').toLowerCase().includes(q.toLowerCase())))
}
function grid(){const data=selected();return issues(data.slice(pg*25,pg*25+25))+paging(data.length)}
function explore(){
 return head('Evidence explorer','Filter rows, then open any VM or datastore for its related checks.',btn('Export selection ↓','csv','','primary'))+
 panel('Filters',`<div class="tools pad">${pick('kind',['All checks','CPU','Datastore','Guest'],kind)}${pick('status',['All states','Findings',...Object.keys(colors)],status)}${pick('period',['Both windows','24h','7d'],period)}${pick('pool',pools,pool)}<input type="search" id="search" placeholder="VM, path or reason" value="${esc(q)}">${btn('Clear','kind','All checks')}</div><div id="results">${grid()}</div>`)}
document.addEventListener('change',e=>{if(view===4){kind=$('kind').value;status=$('status').value;period=$('period').value;pool=$('pool').value;pg=0;$('results').innerHTML=grid()}});
function act(a,k){
 if(a==='checks')return csv(checks,'Checklist');
 if(a==='inventory')return csv(inventory,'Inventory');
 if(a==='csv')return csv(selected(),'Evidence');
 if(a==='list')return detail(k,table(['VM','vCPU','Synthetic pool'],inventory.filter(v=>v.State===k).map(v=>[v.Name,v.vCPU,v.Pool])));
 if(a==='detail'){
  const store=stores.find(r=>r.Name===k);
  if(store)return detail(k,issues([store])+ '<h3>Related guest volumes · simulated placement</h3>'+issues(disks.filter(r=>r.Pool===k)));
  const windows=cpu.filter(r=>r.Name===k);
  return detail(k,windows.map(r=>`<h3>${r.Detail} · ${pill(r.Status)} · avg ${pct(r.Avg)} · P95 ${pct(r.P95)} · Ready P95 ${pct(r.Ready)}</h3>${chart(r)}`).join('')+'<h3>Guest volumes</h3>'+table(['Mount','Tools','Capacity GiB','Free GiB','Free %','Status'],disks.filter(r=>r.Name===k).map(r=>[r.Detail,r.Tools,esc(r.Capacity),esc(r.Free),pct(r.Pct),pill(r.Status)])))}
 if(a==='compare'){
  const [f,r,w,t]=['LoadFail','ReadyFail','LoadWarn','ReadyWarn'].map(id=>$(id).valueAsNumber);
  if(![f,r,w,t].every(n=>Number.isFinite(n)&&n>=0)||f<=w||r<=t){$('compare').textContent='Use nonnegative values and higher failure thresholds.';return}
  const next=cpu.filter(x=>x.Samples).map(x=>({...x,status:x.P95>=f&&x.Ready!=null&&x.Ready>=r?'Fail':x.P95>=w||x.Ready!=null&&x.Ready>=t?'Warning':'Pass'}));
  $('compare').innerHTML=`<b>${count(next,x=>x.status==='Fail')} failures · ${count(next,x=>x.status==='Warning')} warnings · ${count(next,x=>x.status!==x.Status)} changed windows</b>`+table(['VM','Window','Original','Scenario'],next.filter(x=>x.status!==x.Status).map(x=>[rowButton(x),x.Detail,pill(x.Status),pill(x.status)]));return
 }
 kind=a==='kind'?k:'All checks';status=a==='status'?k:'All states';period='Both windows';pool='All pools';q='';pg=0;view=4;render();window.scrollTo(0,0)
}
const views=[checklist,compute,storage,coverage,explore];
$('stamp').textContent=db.site+'  /  synthetic environment  /  offline';
$('foot').textContent='Synthetic telemetry · Independent review windows · Seed '+db.seed+' · No connection to vCenter or guest systems.';
render();
