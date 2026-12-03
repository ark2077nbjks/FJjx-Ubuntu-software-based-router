// D3 交互演示：确认分级（A 三段 / B 单步 / C 不确认）、首次加载骨架。页面稿用，非产品代码。
(function(){
const $=(s,r=document)=>r.querySelector(s),$$=(s,r=document)=>[...r.querySelectorAll(s)];
// A 类：会断网或断连（PLAN 第 3 节）。按钮文字 → [做什么（列表）, 预计断网]
const A={
 '恢复上网':[['关闭自动切换，删除临时路由','重连当前出口','校园网重新认证'],'约 10–30 秒'],
 '切到软路由':[['主力机先注销校园网','软路由接管上网，本机改走有线','120 秒内不确认自动回滚到热点'],'约 30 秒'],
 '回滚到热点':[['关闭软路由 AP','有线口恢复自动连接，改回主力机热点'],'约 30–60 秒'],
 '禁用':[['禁用这块本机网卡'],'本机立刻断网，直到重新启用'],
 '一键分流':[['外网改走热点、内网走网线','写入路由与 DNS 规则'],'约 5 秒'],
 '恢复路由':[['删除分流路由与 DNS 规则','恢复系统默认路由'],'约 5 秒'],
 '重启 AP':[['重启软路由无线'],'无线设备断开约 20 秒'],
 '切换':[['切换无线频段或信道'],'无线设备断开约 10 秒'],
 '重启网络':[['重启软路由 NetworkManager'],'约 15 秒'],
 '重启':[['重启软路由'],'约 60–90 秒'],
 '关机':[['关闭软路由'],'直到手动开机'],
 '还原':[['用备份覆盖当前配置','完成后重新生成加固与 UA3F'],'约 30 秒'],
 '回滚':[['回到所选快照'],'约 30 秒'],
};
const lvlOf=b=>b.dataset.lvl||(A[b.textContent.trim()]?'A':'');
// 三段确认对话框
const m=document.createElement('div');m.className='dlg3-mask';
m.innerHTML='<div class="dlg3" role="alertdialog" aria-modal="true" aria-labelledby="d3t">'+
 '<div class="steps"><i></i><i></i><i></i></div>'+
 '<div class="pane" data-p="1"><h3 id="d3t"><span class="t"></span><span class="lvl">会断网</span></h3><ul></ul><div class="eta">预计断网：<b></b></div>'+
   '<div class="row"><button class="btn" data-x="no">取消</button><button class="btn" data-x="next">继续</button></div></div>'+
 '<div class="pane" data-p="2"><h3><span class="t"></span></h3><label class="ack"><input type="checkbox">我知道这会断开网络</label>'+
   '<div class="guard">变更守卫：执行后 120 秒内不点「保留」，自动回滚到执行前的状态。</div>'+
   '<div class="row"><button class="btn ghost grow" data-x="back">上一步</button><button class="btn" data-x="no">取消</button><button class="btn danger" data-x="go" disabled></button></div></div>'+
 '<div class="pane" data-p="3"><h3><span class="t"></span></h3><div class="log"></div>'+
   '<div class="row"><button class="btn" data-x="close" disabled>请稍候…</button></div></div></div>';
document.body.appendChild(m);
let cur=null,step=1,timers=[];
const clear=()=>{timers.forEach(clearTimeout);timers=[];};
function show(n){step=n;$$('.pane',m).forEach(p=>p.classList.toggle('on',+p.dataset.p===n));
  $$('.steps i',m).forEach((i,k)=>i.classList.toggle('on',k<n));
  const f=n===1?$('[data-p="1"] [data-x=no]',m):n===2?$('.ack input',m):null;f&&f.focus();}
function open(b){cur=b;const k=b.dataset.title||b.textContent.trim(),d=A[b.textContent.trim()]||[[b.dataset.impact||k],b.dataset.eta||'不确定'];
  $$('.t',m).forEach(t=>t.textContent=k+'？');$('ul',m).innerHTML=d[0].map(x=>'<li>'+x+'</li>').join('');$('.eta b',m).textContent=d[1];
  const ack=$('.ack input',m);ack.checked=false;const go=$('[data-x=go]',m);go.disabled=true;go.textContent='执行'+(b.dataset.title?b.textContent.trim():k);
  m.classList.add('on');show(1);}
function close(){clear();m.classList.remove('on');cur&&cur.focus();cur=null;}
$('.ack input',m).onchange=e=>{$('[data-x=go]',m).disabled=!e.target.checked;};
m.addEventListener('click',e=>{const x=e.target.dataset&&e.target.dataset.x;if(!x)return;
  if(x==='no'||x==='close')close();
  if(x==='next')show(2);
  if(x==='back')show(1);
  if(x==='go'){const b=cur,k=b.dataset.title||b.textContent.trim();show(3);const log=$('.log',m),c=$('[data-x=close]',m);log.innerHTML='';c.disabled=true;c.textContent='请稍候…';
    (A[b.textContent.trim()]?A[b.textContent.trim()][0]:[b.dataset.impact||k]).concat(['完成，等待你确认保留']).forEach((t,i)=>timers.push(setTimeout(()=>{log.insertAdjacentHTML('beforeend','<div>'+(i+1)+'. '+t+'</div>');},400+i*500)));
    timers.push(setTimeout(()=>{m.classList.remove('on');b._ok=1;b.click();b._ok=0;cur=null;},400+4*500));}
});
// Esc：第 1、2 步等于取消；执行中无效（防误触）
document.addEventListener('keydown',e=>{if(e.key==='Escape'&&m.classList.contains('on')){e.stopImmediatePropagation();if(step<3)close();}},true);
// 捕获阶段拦截 A 类按钮
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('.btn');if(!b||b._ok||b.closest('.dlg3,.dlg,.toast,.demo'))return;
  if(lvlOf(b)==='A'){e.preventDefault();e.stopImmediatePropagation();open(b);}},true);
// 首次加载：卡片骨架 0.5 秒后淡出（WPF：IsLoading 绑定，见 06 第 15 节）
if(!location.hash){$$('.content .card').slice(0,8).forEach(c=>{const s=document.createElement('div');s.className='skel-cover';
  s.innerHTML='<span class="skel" style="width:40%;height:12px"></span><span class="skel" style="width:70%;height:20px"></span><span class="skel" style="width:55%;height:12px"></span>';c.appendChild(s);
  setTimeout(()=>{s.classList.add('out');setTimeout(()=>s.remove(),250);},500);});}
})();
// 截图用：#confirm 打开「回滚到热点」三段确认第 1 步，#confirm2 到第 2 步
if(/^#confirm/.test(location.hash)){document.body.classList.add("shot");const b=[...document.querySelectorAll('.btn')].find(x=>x.textContent.trim()==='回滚到热点');if(b){b.click();if(location.hash==='#confirm2'){document.querySelector('.dlg3 [data-x=next]').click();const c=document.querySelector('.dlg3 .ack input');c.checked=true;c.dispatchEvent(new Event('change'));}}}
