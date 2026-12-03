// v2 交互演示：页面稿用，非产品代码。时长按 03「稳定性与反馈规范」，演示时把超时缩短到 3 秒 / 6 秒。
(function(){
const $=(s,r=document)=>r.querySelector(s),$$=(s,r=document)=>[...r.querySelectorAll(s)];
const app=$('.app');
const toasts=document.createElement('div');toasts.className='toasts';document.body.appendChild(toasts);
function toast(kind,title,lines,acts){
  const t=document.createElement('div');t.className='toast '+kind;t.setAttribute('role',kind==='bad'?'alert':'status');
  t.innerHTML='<span class="ti">'+(kind==='ok'?'✓':'!')+'</span><div style="flex:1"><b>'+title+'</b>'+(lines||[]).map(l=>'<p>'+l+'</p>').join('')+(acts?'<div class="acts">'+acts+'</div>':'')+'</div><span class="x" title="关闭">✕</span>';
  t.querySelector('.x').onclick=()=>t.remove();toasts.appendChild(t);
  if(kind==='ok')setTimeout(()=>t.remove(),4000);
}
const fail=(what)=>toast('bad',what+'失败',['原因：软路由 192.0.2.10 在 30 秒内没有回应。','怎么办：确认软路由已开机、网线已接，再点重试；仍不行去「诊断」。'],'<button class="btn sm">重试</button><button class="btn sm ghost">去诊断</button>');
// 执行中：禁用 + 转圈 + 取消；超时两段
let cur=null;
function run(btn,opt){
  if(btn.classList.contains('is-busy'))return;
  const html=btn.innerHTML,label=btn.textContent.trim();
  document.dispatchEvent(new CustomEvent('op:start',{detail:{label:label,slow:!!opt.slow,ms:opt.ms||1400,cancel:()=>end('cancel')}}));
  btn.classList.add('is-busy');btn.disabled=true;btn.setAttribute('aria-busy','true');
  btn.innerHTML='<span class="spin"></span>'+label+'中…';
  const tip=document.createElement('span');tip.className='busy-tip';tip.innerHTML='<a>取消</a><span>（Esc）</span>';btn.after(tip);
  const end=(res)=>{clearTimeout(t1);clearTimeout(t2);clearTimeout(t3);btn.classList.remove('is-busy');btn.disabled=false;btn.removeAttribute('aria-busy');btn.innerHTML=html;tip.remove();cur=null;document.dispatchEvent(new CustomEvent('op:end',{detail:{label:label,res:res}}));
    if(res==='ok')toast('ok',label+'完成',[opt.ok||'已更新到 10:24:35']);
    if(res==='fail')fail(label);
    if(res==='cancel')toast('ok','已取消'+label,['未做任何改动。']);
    $$('.is-updating').forEach(e=>e.classList.remove('is-updating'));$$('.updbadge').forEach(e=>e.remove());};
  tip.querySelector('a').onclick=()=>end('cancel');
  cur=()=>end('cancel');
  const slow=opt.slow;
  const t1=setTimeout(()=>{if(slow)tip.firstElementChild.nextElementSibling.textContent='仍在等待…可取消';},3000);
  const t2=setTimeout(()=>{ if(slow) end('fail'); },6000);
  const t3=setTimeout(()=>{ if(!slow) end(opt.fail?'fail':'ok'); },opt.ms||1400);
  if(opt.keep){ $$('.kpi,.kline,.health').forEach(c=>{c.classList.add('is-updating')}); const h=$('.pagehead h1'); if(h&&!$('.updbadge'))h.insertAdjacentHTML('beforeend','<span class="updbadge">更新中</span>'); }
}
document.addEventListener('keydown',e=>{if(e.key==='Escape'){if($('.dlg-mask.on'))closeDlg();else if(cur)cur();}});
// 危险操作二次确认，默认焦点在「取消」
const mask=document.createElement('div');mask.className='dlg-mask';mask.innerHTML='<div class="dlg" role="alertdialog" aria-modal="true"><h3></h3><p></p><div class="row"><button class="btn" data-x="no">取消</button><button class="btn danger" data-x="yes"></button></div></div>';document.body.appendChild(mask);
let onYes=null;function closeDlg(){mask.classList.remove('on');}
mask.querySelector('[data-x=no]').onclick=closeDlg;
mask.querySelector('[data-x=yes]').onclick=()=>{closeDlg();onYes&&onYes();};
mask.onclick=e=>{if(e.target===mask)closeDlg();};
function confirmDanger(btn,title,body){
  $('h3',mask).innerHTML='';$('h3',mask).append(title);$('h3',mask).insertAdjacentHTML('beforeend','<span class="lvl">影响部分设备</span>');$('p',mask).textContent=body;$('[data-x=yes]',mask).textContent=btn.textContent.trim();
  onYes=()=>run(btn,{ms:1200,ok:'操作已执行，可在「日志」里查看。'});mask.classList.add('on');$('[data-x=no]',mask).focus();
}
const DANGER={'清空':['清空全部日志？','本机日志文件会被清空，不能恢复。导出过的文件不受影响。'],'注销':['注销校园网？','本机和共享热点的设备会断开外网，直到重新登录。'],'拉黑':['拉黑 iPhone-13？','它会立刻断网，直到你在「设备」里解除。'],'解除全部':['解除全部拉黑？','1 台设备会恢复上网。'],'清空历史':['清空全部流量历史？','近 30 天的记录会被删除，不能恢复。导出过的文件不受影响。']};
const SLOW={'恢复上网':1,'一键诊断':0};
$$('.btn').forEach(b=>{
  const k=b.textContent.trim();
  b.addEventListener('click',e=>{e.preventDefault();
    if(DANGER[k])return confirmDanger(b,...DANGER[k]);
    if(b.closest('.dlg,.toast,.demo'))return;
    if(k==='恢复上网')return run(b,{slow:true});
    run(b,{ms:k==='刷新'||k==='扫描'?1600:1200,keep:k==='刷新'||k==='扫描'});
  });
});
// 选中态：分段、导航、表格行、开关
$$('.seg').forEach(s=>$$('button',s).forEach(b=>b.onclick=()=>{$$('button',s).forEach(x=>{x.classList.remove('on');x.setAttribute('aria-pressed','false')});b.classList.add('on');b.setAttribute('aria-pressed','true');}));
$$('.nav-item').forEach(a=>a.addEventListener('click',e=>e.preventDefault()));
$$('.tbl tbody tr').forEach(r=>{r.tabIndex=0;r.onclick=e=>{if(e.target.closest('.btn,.iconbtn'))return;$$('.tbl tbody tr').forEach(x=>x.classList.remove('sel'));r.classList.add('sel');};});
$$('.switch').forEach(s=>{s.tabIndex=0;s.onclick=()=>{s.classList.toggle('on');s.setAttribute('aria-checked',s.classList.contains('on'));};s.onkeydown=e=>{if(e.key===' '){e.preventDefault();s.click();}};});
$$('.kpi,.kline,.mrow').forEach(c=>{if(c.classList.contains('card'))c.classList.add('click');c.tabIndex=0;});
// 断开整页降级条
const off=document.createElement('div');off.className='offline-bar';off.setAttribute('role','alert');
off.innerHTML='<b>软路由 192.0.2.10 未连接</b><span>· 下面是 10:24 的最后数据，已变灰，不能操作</span><span style="margin-left:auto"></span><button class="btn sm keep">重新连接</button><button class="btn sm keep">去诊断</button>';
$('.body').before(off);
// 演示面板
const d=document.createElement('div');d.className='demo';
d.innerHTML='<b>演示状态（页面稿用）</b><button data-d="upd">刷新中：保留旧数据</button><button data-d="skel">首次加载：骨架</button><button data-d="stale">数据过期：3 分钟前</button><button data-d="off">软路由断开</button><button data-d="fail">失败提示</button><button data-d="reset">恢复正常</button>';
document.body.appendChild(d);if(!/[#?&]demo/.test(location.href))d.hidden=true;
const vals=$$('.kpi .val,.kline .v,.hcell .hv');const saved=vals.map(v=>v.innerHTML);
d.onclick=e=>{const k=e.target.dataset&&e.target.dataset.d;if(!k)return;
  if(k==='upd'){const b=$$('.btn').find(x=>['刷新','扫描'].includes(x.textContent.trim()));b&&b.click();}
  if(k==='skel')vals.forEach(v=>v.innerHTML='<span class="skel" style="width:96px;height:22px"></span>');
  if(k==='stale'){vals.forEach(v=>v.classList.add('stale'));const h=$('.pagehead h1');if(h&&!$('.stalebadge'))h.insertAdjacentHTML('beforeend','<span class="stalebadge">3 分钟前</span>');}
  if(k==='off')document.body.classList.add('offline');
  if(k==='fail')fail('刷新');
  if(k==='reset'){document.body.classList.remove('offline');vals.forEach((v,i)=>{v.innerHTML=saved[i];v.classList.remove('stale')});$$('.stalebadge').forEach(x=>x.remove());}
};
})();
