'use strict';
const $=id=>document.getElementById(id), fleet=JSON.parse($('payload').textContent);
const esc=v=>String(v??'—').replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const count=(a,f)=>a.reduce((n,x)=>n+Number(!!f(x)),0), sum=(a,f)=>a.reduce((n,x)=>n+f(x),0);
const btn=(l,a,v='',c='link')=>`<button class="${c}" data-act="${a}" data-val="${esc(v)}">${l}</button>`;
const pill=s=>`<span class="pill ${esc(s)}">${esc(s)}</span>`;
const panel=(l,html,tools='')=>`<section class="panel"><div class="row pad"><h2>${l}</h2>${tools}</div>${html}</section>`;
const head=(l,p,t='')=>`<div class="row"><div><h1>${l}</h1><p>${p}</p></div><div class="tools">${t}</div></div>`;
const card=(l,v,n,a,k)=>btn(`<small>${l}</small><b>${v}</b><span>${n}</span>`,a,k,'card');
const table=(h,rs)=>`<div class="scroll"><table><thead><tr>${h.map(t=>'<th>'+t+'</th>').join('')}</tr></thead><tbody>${rs.map(row=>'<tr>'+row.map(c=>'<td>'+c+'</td>').join('')+'</tr>').join('')}</tbody></table></div>`;
const pick=(id,options,value)=>`<select aria-label="${id}" id="${id}">${options.map(v=>`<option ${value===v?'selected':''}>${esc(v)}</option>`).join('')}</select>`;
const legend=a=>'<div class="legend">'+a.map(([l,c])=>`<span><i style="background:${c}"></i>${esc(l)}</span>`).join('')+'</div>';
const detail=(title,body)=>{$('detail').innerHTML=`<div class="row"><h2>${esc(title)}</h2>${btn('Close','close','','')}</div>`+body;$('detail').showModal();$('detail').scrollTop=0};
function plot(lines,max,left,right){
 const y=n=>150-136*n/max;
 const svg=`<svg class="plot" role="img" aria-label="${esc(lines.map(l=>l[0]).join(', '))}" viewBox="0 0 640 180">${[0,.5,1].map(k=>`<path d="M42 ${y(max*k)}H632" stroke="#dbe6ec"/><text x="34" text-anchor="end" y="${y(max*k)+4}">${Math.round(k*max)}</text>`).join('')}${lines.map(([label,color,a])=>`<polyline stroke="${color}" stroke-width="2.3" stroke-linejoin="round" fill="none" points="${a.map((n,j)=>[42+j*590/Math.max(1,a.length-1),y(n)].join(',')).join(' ')}"><title>${esc(label)}</title></polyline>`).join('')}<text x="42" y="171">${esc(left)}</text><text x="632" text-anchor="end" y="171">${esc(right)}</text></svg>`;
 return svg+legend(lines);
}
function csv(rows,name){
 if(!rows.length)return;
 const keys=[...new Set(rows.flatMap(Object.keys))];
 const quote=x=>{let s=String(x??'');if(typeof x==='string'&&/^[+=@-]/.test(s))s="'"+s;return '"'+s.replaceAll('"','""')+'"'};
 const lines=[keys.join(','),...rows.map(r=>keys.map(k=>quote(r[k])).join(','))];
 const a=document.createElement('a');a.href=URL.createObjectURL(new Blob(['\ufeff',lines.join('\r\n')],{type:'text/csv;charset=utf-8'}));a.download=name+'.csv';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),2000)
}
let view=0,pg=0,q='';
const paging=n=>`<div class="row pad"><button data-act="prev" ${pg===0?'disabled':''}>Previous</button>${n} results · Page ${pg+1} of ${Math.max(1,Math.ceil(n/25))}<button data-act="next" ${(pg+1)*25>=n?'disabled':''}>Next</button></div>`;
function render(){
 $('nav').innerHTML=tabs.map((t,i)=>btn(t,'tab',i,view===i?'on':'')).join('');
 $('view').innerHTML=views[view]();
}
document.addEventListener('click',e=>{
 const b=e.target.closest('[data-act]');if(!b)return;
 const a=b.dataset.act,k=b.dataset.val;
 if(a==='close'){$('detail').close();return}
 if(a==='tab'){view=+k;pg=0;q='';render();window.scrollTo(0,0);return}
 if(a==='prev'||a==='next'){pg+=a==='prev'?-1:1;$('results').innerHTML=grid();return}
 act(a,k)
});
document.addEventListener('input',e=>{
 if(e.target.id==='search'){q=e.target.value;pg=0;$('results').innerHTML=grid()}
});
