// Вхід акаунтом додатка, збереження прогресу й монети. Монети та покупки рахує сервер, телефон їх лише показує
(()=>{
  const URL_='https://ntmtqkioqcfjxvaxyjge.supabase.co',KEY='sb_publishable_wv9UNSUZvcVT7_orJkec3A_475LADpx';
  const $=i=>document.getElementById(i),db=window.supabase&&window.supabase.createClient(URL_,KEY);
  let token='',uid='',rev=0,me=null,cur=null,dirty=false,busy=false,tm=0,q=[],qb=false,started=false;
  const K=()=>'kfc-cloud-'+uid,keep=()=>{try{localStorage.setItem(K(),JSON.stringify({s:cur,dirty,q}))}catch(e){}};
  const rpc=async(f,a)=>{const r=await db.rpc(f,a);if(r.error)throw r.error;return r.data};
  const strip=m=>{const{coins,xp,own,...s}=m;return s};
  // два телефони одного гравця: беремо кращий рекорд із кожного
  function merge(a,b){const o={...a,...b};o.st={...(a.st||{})};for(const k in b.st||{})o.st[k]=Math.max(+o.st[k]||0,+b.st[k]||0);o.mw={...(a.mw||{})};for(const k in b.mw||{})o.mw[k]=Math.max(+o.mw[k]||0,+b.mw[k]||0);for(const k of['sv','svo','tm','bn','se'])if(a[k]!=null||b[k]!=null)o[k]=Math.max(+a[k]||0,+b[k]||0);const A=a.ps||[],B=b.ps||[];o.ps=(A.length>B.length?A:B).map((v,i)=>Math.max(A[i]||0,B[i]||0,v));o.seen=[...new Set([...(a.seen||[]),...(b.seen||[])])];return o}
  async function push(){
    if(busy||!dirty||!cur)return;busy=true;dirty=false;const s=JSON.parse(JSON.stringify(cur));
    try{const r=await rpc('game_save',{p_state:s,p_rev:rev});rev=r.rev;if(!r.ok){cur=merge(r.state||{},cur);if(C.merged)C.merged(cur);dirty=true}}catch(e){dirty=true}
    busy=false;keep();if(dirty){clearTimeout(tm);tm=setTimeout(push,8000)}}
  async function drain(){
    if(qb)return;qb=true;let r=null;while(q.length){try{r=await rpc('game_gain',{p_kind:q[0]});q.shift();keep()}catch(e){if(/forbidden|no player|bad kind/.test(e.message||'')){q.shift();continue}setTimeout(drain,15000);break}}
    qb=false;if(r&&!q.length&&C.money)C.money(r)}
  let back='../';try{const f=new URLSearchParams(location.search).get('from');if(f)sessionStorage.setItem('kfc-from',f);if(sessionStorage.getItem('kfc-from')==='test')back='../test/'}catch(e){}
  const C=window.KCLOUD={back,get me(){return me},token:()=>token,first:()=>me.coach?'Сенсей':(String(me.name||'').trim().split(/\s+/)[1]||String(me.name||'').trim()).slice(0,16),
    save(m){cur=strip(m);dirty=true;keep();clearTimeout(tm);tm=setTimeout(push,1500)},bout(){nb++},
    gain(k){q.push(k);keep();drain()},
    async buy(id){while(qb||q.length){if(!qb)await drain();if(q.length)throw 0;await new Promise(r=>setTimeout(r,60))}return rpc('game_buy',{p_item:id})}};
  window.KFC_NET={url:URL_,key:KEY,token:()=>token};
  document.addEventListener('visibilitychange',()=>{if(document.hidden)push()});addEventListener('pagehide',push);addEventListener('online',()=>{push();drain()});
  /* ---- екран входу ---- */
  const show=(id,t)=>{for(const x of['glog','gno','gnet'])$(x).hidden=x!==id;$('gate').hidden=!id;if(t!=null)$('gmsg').textContent=t};
  const load=s=>new Promise((ok,no)=>{const e=document.createElement('script');e.src=s;e.onload=ok;e.onerror=no;document.body.append(e)});
  const WHY={limit:r=>['На сьогодні все','Час гри на сьогодні вийшов'+(r.limit?': '+r.limit+' хв':'')+'. Прогрес збережено, завтра продовжиш.'],blocked:()=>['Гру зупинено','Сенсей тимчасово закрив тобі гру. Прогрес збережено.'],closed:()=>['Гру зупинено','Сенсей тимчасово закрив гру для всіх. Прогрес збережено.']};
  function deny(r){const w=WHY[r.why]?WHY[r.why](r):['','Гра поки відкрита лише для Старшої й Середньої груп, з акаунта спортсмена.'];$('gnoh').textContent=w[0];$('gnot').textContent=w[1];$('gout').hidden=!!w[0];$('gbk').hidden=!w[0];show('gno')}
  $('gbk').onclick=()=>{location.href=back};
  /* ---- час гри: раз на 20 секунд, поки справді грають ---- */
  let act=0,nb=0,lock=null,lockT=0,said=0;for(const e of['pointerdown','keydown'])addEventListener(e,()=>{act=Date.now()},{capture:true,passive:true});
  const note=t=>{const e=$('kmsg');e.textContent=t;e.className='on';setTimeout(()=>{e.className=''},4500)};
  async function beat(){
    if(!started||document.hidden||lock||!(C.busy&&C.busy()||Date.now()-act<60000))return;const n=nb;nb=0;
    try{const r=await rpc('game_beat',{p_bouts:n});if(!r.ok){lock=r;lockT=Date.now();if(C.busy&&C.busy())note(r.why==='limit'?'Час вийшов. Дограй цей бій':'Сенсей закрив гру');return}
      if(r.left!=null){if(r.left<=60&&said<2){said=2;note('Лишилася хвилина')}else if(r.left<=300&&r.left>60&&said<1){said=1;note('Лишилося '+Math.ceil(r.left/60)+' хв гри')}}}catch(e){nb+=n}}
  setInterval(()=>{if(lock&&$('gate').hidden&&(!(C.busy&&C.busy())||Date.now()-lockT>180000)){push();if(C.halt)C.halt();deny(lock)}},700);
  async function enter(){
    show('');
    try{
      const{data:{session}}=await db.auth.getSession();if(!session){show('glog','');return}token=session.access_token;uid=session.user.id;
      const r=await rpc('game_me');if(!r.ok){if(r.why==='login'){show('glog','');return}deny(r);return}
      me=r;rev=r.rev;let L=null;try{L=JSON.parse(localStorage.getItem(K())||'null')}catch(e){}
      q=L&&Array.isArray(L.q)?L.q.slice(0,40):[];if(L&&L.dirty&&L.s){me.state=merge(r.state||{},L.s);cur=me.state;dirty=true}
      if(started)return;started=true;for(const[s,n]of window.KFC_FILES){await load(s);if(n)LP(n)}load('music.js').catch(()=>{});const g=document.createElement('script');g.textContent=$('game').textContent;document.body.append(g);if(dirty)push();drain();act=Date.now();beat();setInterval(beat,20000);
    }catch(e){if(!started||!window.duel)show('gnet')}
  }
  db&&db.auth.onAuthStateChange((e,s)=>{if(s)token=s.access_token});
  $('glog').onsubmit=async e=>{e.preventDefault();const b=$('gin');b.disabled=true;$('gmsg').textContent='';try{const{error}=await db.auth.signInWithPassword({email:$('gem').value.trim().toLowerCase(),password:$('gpw').value});if(error)$('gmsg').textContent=/fetch|network/i.test(error.message)?'Немає інтернету. Спробуй ще раз.':'Невірна пошта або пароль.';else await enter()}finally{b.disabled=false}};
  $('gout').onclick=async()=>{await db.auth.signOut({scope:'local'});show('glog','')};$('gre').onclick=()=>location.reload();
  if(db)enter();else show('gnet');
})();
