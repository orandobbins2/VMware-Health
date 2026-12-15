const tabs=['Checklist','CPU analysis','Storage','Coverage','Evidence'];
const {policy,environments}=fleet;
let db,rows,checks,inventory,cpu,disks,stores,pools,sites;
function setScope(site){
 const source=environments.find(s=>s.Environment===site);
 const include=r=>!source||r.Environment===site;
 sites=environments.filter(include);
 rows=fleet.rows.filter(include);
 inventory=fleet.inventory.filter(include);
 checks=source?source.Checks:fleet.checks;
 db={site,overall:source?source.Overall:fleet.overall,corrections:sites.flatMap(s=>s.Corrections),telemetry:fleet.telemetry};
 cpu=rows.filter(r=>r.Kind==='CPU');
 disks=rows.filter(r=>r.Kind==='Guest');
 stores=rows.filter(r=>r.Kind==='Datastore');
 pools=['All pools',...stores.map(r=>r.Name)];
 kind='All checks';status='All states';period='Both windows';pool='All pools';q='';pg=0;
 const options=environments.map(s=>s.Environment);
 if(options.length>1)options.unshift('All environments');
 $('scope').innerHTML='<label for="environment"><b>Monitoring scope</b></label> '+pick('environment',options,site);
 $('environment').onchange=e=>{e.stopPropagation();setScope(e.target.value)};
 $('stamp').textContent=site+'  /  synthetic  /  offline';
 $('foot').textContent='Synthetic snapshots · '+sites.map(s=>s.Environment+' seed '+s.Seed).join(' · ')+' · No live connections';
 render();
}
function overview(){
 return panel('Environment summary',table(['Site','Domain','vCenter','VMs','Datastores','CPU findings','Guest findings','Status'],
 sites.map(s=>[btn(esc(s.Environment),'scope',s.Environment),esc(s.Domain),esc(s.VCenter),s.VMs,s.Stores,
 s.Checks.find(c=>c.Kind==='CPU').Findings,s.Checks.find(c=>c.Kind==='Guest').Findings,pill(s.Overall)])));
}
const origin=r=>'<small class="origin">'+esc(r.VCenter)+'</small>';

const colors={Fail:'#c95546',Warning:'#db9633',Pass:'#338b83','No Data':'#a3b5cb',Error:'#805397',Excluded:'#dfe6eb'};
const ranked=a=>[...a].sort((x,y)=>['Fail','Error','Warning','No Data','Pass','Excluded'].indexOf(x.Status)-['Fail','Error','Warning','No Data','Pass','Excluded'].indexOf(y.Status)||(x.Pct??-x.P95)-(y.Pct??-y.P95));
const pct=n=>n==null?'—':Number(n.toFixed(2))+'%';
const names=a=>new Set(a.map(r=>r.Name)).size;
const issue=r=>['Fail','Warning'].includes(r.Status);
const rowButton=r=>btn(esc(r.Name),'detail',r.Name)+origin(r);
let kind='All checks',status='All states',period='Both windows',pool='All pools';
const storageHeaders=['Capacity GiB','Used GiB','Free GiB','Free %'];
const storageCells=r=>[esc(r.Capacity),esc(r.Used),esc(r.Free),pct(r.Pct)];
const storageTable=a=>table(['Target','Detail',...storageHeaders,'Result'],
 a.map(r=>[rowButton(r),esc(r.Detail),...storageCells(r),pill(r.Status)]));
const issues=a=>table(['Target','Detail','P95 load','Ready','Free GiB','Free %','Result'],a.map(r=>[rowButton(r),esc(r.Detail),pct(r.P95),pct(r.Ready),esc(r.Free),pct(r.Pct),pill(r.Status)]));
const checklist=()=>head('Environment health',esc(db.site)+' · '+inventory.length+' virtual machines · '+stores.length+' datastores',btn('Export checklist ↓','checks','','primary'))+
 `<div class="cards">${card('Overall',db.overall,db.overall==='Pass'?'Review evidence':'Inspect findings','status',db.overall==='Pass'?'All states':'Findings')}
 ${card('CPU pressure',names(cpu.filter(issue)),'Distinct VMs across both windows','tab',1)}
 ${card('Guest disk issues',disks.filter(issue).length,'Volumes below both limits','kind','Guest')}
 ${card('Evidence gaps',count(rows,r=>['Error','No Data'].includes(r.Status)),'Collection errors and missing rows','tab',3)}</div>`+
 overview()+panel('Operational checklist',table(['Check','Status','Affected targets','Fail','Warning','Pass','No data','Errors','Excluded'],checks.map(c=>[btn(c.Kind,'kind',c.Kind),pill(c.Status),c.Findings,c.Fail,c.Warning,c.Pass,c.Missing,c.Errors,c.Excluded])),btn('All evidence →','kind','All checks'))+
 '<div class="split">'+panel('CPU pressure by VM',table(['Peak window','P95 load','P95 ready','Status'],worst().slice(0,6).map(r=>[btn(esc(r.Name),'detail',r.Name)+' · '+r.Detail+origin(r),pct(r.P95),pct(r.Ready),pill(r.Status)])),btn('Analyze →','tab',1))+
 panel('Datastore free space','<div class="plotbox">'+ranked(stores).slice(0,6).map(r=>btn(`<span>${r.Name}</span><span class="track"><i style="width:${r.Pct}%;background:${colors[r.Status]}"></i></span><b>${pct(r.Pct)}</b>`,'detail',r.Name,'bar')).join('')+legend(Object.entries(colors).slice(0,3))+'</div>',btn('Storage →','tab',2))+'</div>'+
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
 panel('Datastores',storageTable(ranked(stores)))+
 `<div class="note">Available storage fails below ${policy.StoreFail}% and warns below ${policy.StoreWarn}%. Detached stores are reviewed separately. Guest volumes fail below both ${policy.DiskFail}% and ${policy.GiBFail} GiB. The warning pair is ${policy.DiskWarn}% and ${policy.GiBWarn} GiB.</div>`+
 panel('Guest volumes requiring review',storageTable(ranked(disks.filter(issue))))}
function coverage(){
 const gaps=rows.filter(r=>['No Data','Error','Excluded'].includes(r.Status));
 return head('Evidence coverage','Only powered-on workloads outside the system VM exclusions enter the audit.',btn('Export inventory ↓','inventory','','primary'))+
 '<div class="cards">'+['Audited','Powered off','System VM'].map(s=>card(s,count(inventory,v=>v.State===s),'View VM inventory','list',s)).join('')+card('Missing Ready',count(cpu,r=>r.Samples&&!r.ReadySamples),'Usage available without Ready','kind','CPU')+'</div>'+
 panel('Unmatched exclusion rules','<div class="plotbox">'+(db.corrections.map(esc).join(' · ')||'All rules matched')+'</div>')+
 panel('Excluded and unavailable evidence',table(['Target','Stage','Detail','Reason','Result'],gaps.map(r=>[rowButton(r),r.Kind,esc(r.Detail),esc(r.Reason),pill(r.Status)])))}
function selected(){
 return ranked(rows.filter(r=>(kind==='All checks'||r.Kind===kind)&&(status==='All states'||r.Status===status||status==='Findings'&&issue(r))&&(period==='Both windows'||r.Detail===period)&&(pool==='All pools'||r.Pool===pool||r.Name===pool)&&[r.Name,r.Detail,r.Reason,r.Pool,r.Tools,r.Domain,r.VCenter].join(' ').toLowerCase().includes(q.toLowerCase())))
}
function grid(){const data=selected();return (['Guest','Datastore'].includes(kind)?storageTable:issues)(data.slice(pg*25,pg*25+25))+paging(data.length)}
function explore(){
 return head('Evidence explorer','Filter rows, then open any VM or datastore for its related checks.',btn('Export selection ↓','csv','','primary'))+
 panel('Filters',`<div class="tools pad">${pick('kind',['All checks','CPU','Datastore','Guest'],kind)}${pick('status',['All states','Findings',...Object.keys(colors)],status)}${pick('period',['Both windows','24h','7d'],period)}${pick('pool',pools,pool)}<input type="search" id="search" placeholder="VM, domain, vCenter or path" value="${esc(q)}">${btn('Clear','kind','All checks')}</div><div id="results">${grid()}</div>`)}
document.addEventListener('change',e=>{if(view===4&&e.target.matches('#kind,#status,#period,#pool')){kind=$('kind').value;status=$('status').value;period=$('period').value;pool=$('pool').value;pg=0;$('results').innerHTML=grid()}});
function act(a,k){
 if(a==='scope')return setScope(k);
 if(a==='checks')return csv(sites.flatMap(s=>
  s.Checks.map(c=>({Environment:s.Environment,Domain:s.Domain,VCenter:s.VCenter,...c}))),'EnvironmentChecks');
 if(a==='inventory')return csv(inventory,'Inventory');
 if(a==='csv')return csv(selected(),'Evidence');
 if(a==='list')return detail(k,table(['VM','Domain','vCenter','vCPU','Synthetic pool'],inventory.filter(v=>v.State===k).map(v=>[esc(v.Name),esc(v.Domain),esc(v.VCenter),v.vCPU,esc(v.Pool)])));
 if(a==='detail'){
  const store=stores.find(r=>r.Name===k);
  const target=store||inventory.find(v=>v.Name===k);
  const info='<p>'+esc(target.Domain)+' · '+esc(target.VCenter)+'</p>';
  if(store)return detail(k,info+storageTable([store])+ '<h3>Related guest volumes · simulated placement</h3>'+storageTable(disks.filter(r=>r.Pool===k)));
  const windows=cpu.filter(r=>r.Name===k);
  return detail(k,info+windows.map(r=>`<h3>${r.Detail} · ${pill(r.Status)} · avg ${pct(r.Avg)} · P95 ${pct(r.P95)} · Ready P95 ${pct(r.Ready)}</h3>${chart(r)}`).join('')+'<h3>Guest volumes</h3>'+table(['Mount','Tools',...storageHeaders,'Status'],disks.filter(r=>r.Name===k).map(r=>[esc(r.Detail),esc(r.Tools),...storageCells(r),pill(r.Status)])))}
 if(a==='compare'){
  const [f,r,w,t]=['LoadFail','ReadyFail','LoadWarn','ReadyWarn'].map(id=>$(id).valueAsNumber);
  if(![f,r,w,t].every(n=>Number.isFinite(n)&&n>=0)||f<=w||r<=t){$('compare').textContent='Use nonnegative values and higher failure thresholds.';return}
  const next=cpu.filter(x=>x.Samples).map(x=>({...x,status:x.P95>=f&&x.Ready!=null&&x.Ready>=r?'Fail':x.P95>=w||x.Ready!=null&&x.Ready>=t?'Warning':'Pass'}));
  $('compare').innerHTML=`<b>${count(next,x=>x.status==='Fail')} failures · ${count(next,x=>x.status==='Warning')} warnings · ${count(next,x=>x.status!==x.Status)} changed windows</b>`+table(['VM','Window','Original','Scenario'],next.filter(x=>x.status!==x.Status).map(x=>[rowButton(x),x.Detail,pill(x.Status),pill(x.status)]));return
 }
 kind=a==='kind'?k:'All checks';status=a==='status'?k:'All states';period='Both windows';pool='All pools';q='';pg=0;view=4;render();window.scrollTo(0,0)
}
const views=[checklist,compute,storage,coverage,explore];
setScope(fleet.site);
