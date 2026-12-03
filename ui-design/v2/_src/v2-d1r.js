// D1-r 交互演示：灵动岛、全局网络锁、导航与分段指示条滑动。页面稿用，非产品代码。
(function(){
const $=(s,r=document)=>r.querySelector(s),$$=(s,r=document)=>[...r.querySelectorAll(s)];
const reduce=matchMedia('(prefers-reduced-motion: reduce)').matches;
// ---- 灵动岛 ----
const isl=$('.island');
function fit(){const v=$('.iv.'+isl.dataset.state,isl);isl.style.width=(v.scrollWidth+2)+'px';}
function setState(st){isl.dataset.state=st;fit();}
isl.classList.add('no-anim');fit();requestAnimationFrame(()=>requestAnimationFrame(()=>isl.classList.remove('no-anim')));
let tick=null,back=null,cancelFn=null;
document.addEventListener('op:start',e=>{
  const d=e.detail;clearTimeout(back);clearInterval(tick);cancelFn=d.cancel;
  $('.ib-what',isl).textContent='正在'+d.label;
  const tr=$('.ib-track',isl),bar=$('i',tr);let s=0;$('.ib-step',isl).textContent='0 秒';
  tick=setInterval(()=>{s++;$('.ib-step',isl).textContent=s+' 秒';},1000);
  tr.classList.toggle('indet',d.slow);bar.style.transition='none';bar.style.width=d.slow?'':'0';
  if(!d.slow){requestAnimationFrame(()=>requestAnimationFrame(()=>{bar.style.transition='width '+d.ms+'ms linear';bar.style.width='100%';}));}
  isl.classList.remove('ok','bad','cancel');setState('busy');
  // 全局锁：其他按钮禁用，title 写明原因
  document.body.classList.add('op-busy');
  $$('.content .btn:not(.is-busy),.drawer .btn').forEach(b=>{if(b.dataset.t0===undefined)b.dataset.t0=b.title||'';b.title='正在执行：'+d.label;});
});
document.addEventListener('op:end',e=>{
  const d=e.detail;clearInterval(tick);cancelFn=null;
  document.body.classList.remove('op-busy');
  $$('.btn[data-t0]').forEach(b=>{b.title=b.dataset.t0;delete b.dataset.t0;});
  const map={ok:['ok',d.label+'完成'],fail:['bad',d.label+'失败'],cancel:['cancel','已取消'+d.label]};
  const m=map[d.res]||map.ok;isl.classList.add(m[0]);$('.ib-res',isl).textContent=m[1];setState('done');
  back=setTimeout(()=>{setState('idle');setTimeout(()=>isl.classList.remove('ok','bad','cancel'),250);},2000);
});
$('.ib-cancel',isl).onclick=e=>{e.preventDefault();cancelFn&&cancelFn();};
// ---- 导航指示条 ----
const nav=$('.sidenav'),ind=document.createElement('span');ind.className='nav-ind';nav.appendChild(ind);
function placeNav(a){ind.style.transform='translateY('+(a.offsetTop+(a.offsetHeight-18)/2)+'px)';}
nav.classList.add('no-anim');placeNav($('.nav-item.active'));requestAnimationFrame(()=>requestAnimationFrame(()=>nav.classList.remove('no-anim')));
const PAGES={};(window.V2PAGES||['总览','设备','流量']).forEach(n=>PAGES[n]=1);
$$('.nav-item').forEach(a=>{
  const name=[...a.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent).join('').trim();
  if(!PAGES[name]){a.title='v2 稿待所有者确认方向后再出';return;}
  a.addEventListener('click',e=>{e.preventDefault();if(a.classList.contains('active'))return;
    $$('.nav-item').forEach(x=>x.classList.remove('active'));a.classList.add('active');placeNav(a);
    setTimeout(()=>{location.href=encodeURI(name+'-浅色-v2.html');},reduce?0:160);});
});
// ---- 分段控件底块 ----
$$('.seg').forEach(seg=>{
  const k=document.createElement('span');k.className='seg-ind';seg.prepend(k);
  const place=b=>{k.style.width=b.offsetWidth+'px';k.style.transform='translateX('+b.offsetLeft+'px)';};
  seg.classList.add('no-anim');place($('button.on',seg)||$('button',seg));
  requestAnimationFrame(()=>requestAnimationFrame(()=>seg.classList.remove('no-anim')));
  $$('button',seg).forEach(b=>b.addEventListener('click',()=>{place(b);
    const card=seg.closest('.card'),body=card&&$('.chartwrap,.chartarea',card);
    if(body){body.classList.remove('swap-in');void body.offsetWidth;body.classList.add('swap-in');}}));
});
})();
// 截图用：地址带 #busy 时自动点「刷新」或「扫描」，看灵动岛展开态
if(location.hash==='#busy'){const b=[...document.querySelectorAll('.btn')].find(x=>['刷新','扫描'].includes(x.textContent.trim()));b&&b.click();}
