// Ефекти: аура, вихід, світло. Усе в координатах залу, k — масштаб бійця
const FX=(()=>{
const dot=(r,stops,sx=1,sy=1)=>{const c=document.createElement('canvas');c.width=r*2*sx;c.height=r*2*sy;const x=c.getContext('2d');x.scale(sx,sy);const g=x.createRadialGradient(r,r*1.25,0,r,r,r);stops.forEach(([o,v])=>g.addColorStop(o,v));x.fillStyle=g;x.fillRect(0,0,r*2,r*2);return c};
// язик полумʼя: крапля, загострена вгорі
const flame=(a,b,c0)=>{const c=document.createElement('canvas');c.width=96;c.height=176;const x=c.getContext('2d');for(const[s,col]of[[1,a],[.68,b],[.36,c0]]){x.save();x.translate(48,150);x.scale(s,s);x.filter='blur(5px)';x.fillStyle=col;x.beginPath();x.moveTo(0,-128);x.bezierCurveTo(12,-86,40,-52,34,-16);x.bezierCurveTo(30,14,-30,14,-34,-16);x.bezierCurveTo(-38,-48,-10,-70,0,-128);x.fill();x.restore()}return c};
let I=null;const init=()=>I||(I={fire:flame('rgba(214,40,10,.75)','rgba(255,120,20,.85)','rgba(255,232,150,.95)'),gold:flame('rgba(180,110,10,.55)','rgba(255,190,50,.7)','rgba(255,248,205,.95)'),std:flame('rgba(90,130,200,.4)','rgba(170,205,255,.45)','rgba(255,255,255,.6)'),
 mist:dot(64,[[0,'rgba(190,238,255,.55)'],[.5,'rgba(110,190,240,.2)'],[1,'rgba(110,190,240,0)']]),smoke:dot(64,[[0,'rgba(205,210,220,.75)'],[.55,'rgba(130,138,152,.4)'],[1,'rgba(110,118,132,0)']]),glow:{}});
const COL={std:'190,215,255',fire:'255,110,30',bolt:'90,160,255',ice:'130,220,255',gold:'255,196,60'};
const rnd=n=>{const v=Math.sin(n*127.1)*43758.5453;return v-Math.floor(v)};
function zig(c,x0,y0,x1,y1,seed,j){c.beginPath();c.moveTo(x0,y0);const n=7;for(let i=1;i<=n;i++){const t=i/n,o=i<n?(rnd(seed+i)-.5)*j:0;c.lineTo(x0+(x1-x0)*t+o,y0+(y1-y0)*t+(i<n?(rnd(seed+i*3.7)-.5)*j*.5:0))}}
function bolt(c,col,w,a){c.lineJoin='round';c.strokeStyle='rgba('+col+','+.35*a+')';c.lineWidth=w*4;c.stroke();c.strokeStyle='rgba('+col+','+.9*a+')';c.lineWidth=w*1.7;c.stroke();c.strokeStyle='rgba(255,255,255,'+a+')';c.lineWidth=w*.7;c.stroke()}
// сяйво готуємо один раз на колір
const GL={};function glow(col){if(GL[col])return GL[col];const mk=(r0,st)=>{const n=128,c=document.createElement('canvas');c.width=c.height=n;const x=c.getContext('2d'),g=x.createRadialGradient(n/2,n/2,r0*n/2,n/2,n/2,n/2);for(const[o,v]of st)g.addColorStop(o,'rgba('+col+','+v+')');x.fillStyle=g;x.fillRect(0,0,n,n);return c};return GL[col]=[mk(.12,[[0,.42],[.55,.16],[1,0]]),mk(.08,[[0,.7],[1,0]])]}
function aura(c,kind,x,y,k,t,a,front,calm){
  init();c.save();c.translate(x,y);c.scale(k,k);c.globalCompositeOperation='lighter';const col=COL[kind]||COL.std;
  if(!front){ // сяйво за спиною та на підлозі
    const G=glow(col);c.globalAlpha=a;c.drawImage(G[0],-165,-285,330,330);
    c.save();c.scale(1,.14);c.drawImage(G[1],-130,-130,260,260);c.globalAlpha=1;
    c.strokeStyle='rgba('+col+','+.8*a*(1-(t*1.1)%1)+')';c.lineWidth=7;c.beginPath();c.arc(0,0,50+85*((t*1.1)%1),0,7);c.stroke();c.restore();
  }
  if(calm||front&&FX.lite){c.restore();return}
  if(kind==='fire'||kind==='gold'||kind==='std'){
    const im=I[kind],n=(front?7:kind==='std'?12:22)*(FX.lite?.55:1)|0;for(let i=0;i<n;i++){const sd=i*7.3+(front?90:0),sp=.8+rnd(sd)*.7,p=(t*sp+rnd(sd+1))%1,side=(rnd(sd+2+Math.floor(t*sp+rnd(sd+1)))-.5)*2,
      px=side*(front?62:78)*(1-p*.45)+Math.sin(t*5+i)*5,py=-(p*(front?95:kind==='std'?150:190))+6,sz=(front?.36:.58)*(.55+rnd(sd+4)*.7)*Math.sin(Math.PI*Math.min(1,p*1.15+.12));
      if(sz<=0)continue;c.globalAlpha=a*(front?.5:.72)*(1-p*.6);c.drawImage(im,px-48*sz,py-150*sz,96*sz,176*sz*1.15)}
    if(kind!=='std')for(let i=0;i<(front?6:10);i++){const p=(t*(.5+rnd(i+40)*.5)+rnd(i+60))%1;c.globalAlpha=a*(1-p);c.fillStyle='rgb('+(kind==='gold'?'255,226,140':'255,190,90')+')';c.beginPath();c.arc((rnd(i+80)-.5)*170+Math.sin(t*3+i)*9,-p*265,1.3+rnd(i)*1.6,0,7);c.fill()}
    if(kind==='gold'&&!front){c.globalAlpha=a*.3;c.translate(0,-130);c.rotate(t*.25);for(let i=0;i<10;i++){c.rotate(Math.PI/5);c.fillStyle='rgba(255,214,110,.5)';c.beginPath();c.moveTo(-5,-60);c.lineTo(0,-190);c.lineTo(5,-60);c.fill()}}
  }else if(kind==='bolt'){
    const s=Math.floor(t*14);for(let i=0;i<(front?2:4);i++){const q=s*3.1+i*17+(front?50:0);if(rnd(q)<.22)continue;const sd=rnd(q+1)<.5?-1:1,x0=sd*(35+rnd(q+2)*48),y0=-rnd(q+3)*215-15;zig(c,x0,y0,x0+(rnd(q+4)-.5)*70,y0+45+rnd(q+5)*65>4?4:y0+45+rnd(q+5)*65,q,24);bolt(c,col,1.5,a*(front?.75:.95))}
  }else{ // лід: туман і уламки
    for(let i=0;i<(front?4:9);i++){const p=(t*.35+rnd(i+(front?30:0)))%1,z=(26+p*46);c.globalAlpha=a*.75*Math.sin(Math.PI*p);c.drawImage(I.mist,(rnd(i+5)-.5)*165-z,-8-p*(front?50:120)-z,z*2,z*2)}
    for(let i=0;i<(front?4:9);i++){const w=t*.9+i*(front?1.7:.698),d=Math.sin(w);if((d>0)!==!!front)continue;const px=Math.cos(w)*92,py=-60-rnd(i+9)*150+Math.sin(t*2+i)*7,z=6+rnd(i+3)*7;c.save();c.translate(px,py);c.rotate(i+t*.6);c.globalAlpha=a*.9;c.fillStyle='rgba(120,205,255,.75)';c.beginPath();c.moveTo(0,-z*1.7);c.lineTo(z*.6,0);c.lineTo(0,z*1.3);c.lineTo(-z*.6,0);c.fill();c.fillStyle='rgba(240,252,255,.85)';c.beginPath();c.moveTo(0,-z*1.7);c.lineTo(z*.6,0);c.lineTo(0,0);c.fill();c.restore()}
  }
  c.restore();
}
function spot(c,x,y,a,col){c.save();c.globalCompositeOperation='lighter';const g=c.createLinearGradient(0,y-1000,0,y);g.addColorStop(0,'rgba(200,220,255,'+.3*a+')');g.addColorStop(1,'rgba(200,220,255,'+.05*a+')');c.fillStyle=g;c.beginPath();c.moveTo(x-40,y-2200);c.lineTo(x+40,y-2200);c.lineTo(x+215,y);c.lineTo(x-215,y);c.fill();
  c.translate(x,y);c.scale(1,.16);const f=c.createRadialGradient(0,0,20,0,0,235);f.addColorStop(0,'rgba(215,228,255,'+.6*a+')');f.addColorStop(1,'rgba(150,180,240,0)');c.fillStyle=f;c.beginPath();c.arc(0,0,235,0,7);c.fill();c.strokeStyle=col;c.globalAlpha=.6*a;c.lineWidth=12;c.beginPath();c.arc(0,0,215,0,7);c.stroke();c.restore()}
// клуби диму, з яких виходить боєць
function smoke(c,x,y,t,calm,k=1){if(t<0||t>1.7||calm)return;init();c.save();c.translate(x,y);c.scale(k,k);for(let i=0;i<52;i++){const d=rnd(i)*.45,p=(t-d)/1.25;if(p<=0||p>=1)continue;const an=rnd(i+11)*6.28,e=1-Math.pow(1-p,3),z=34+105*e*(.35+rnd(i+7)*.85);c.globalAlpha=Math.min(1,p*7)*(1-p)*.62;c.drawImage(I.smoke,Math.cos(an)*(60+130*rnd(i+23))*e-z,-215+Math.sin(an)*(70+165*rnd(i+29))*e-p*50-z,z*2,z*2)}c.restore()}
// удар блискавки згори
function strike(c,x,y,t,calm,k=1){if(t<0||t>.75)return;c.save();c.translate(x,y);c.scale(k,k);c.globalCompositeOperation='lighter';const a=Math.max(0,1-t/.5),s=Math.floor(t*22)*9;if(!calm&&t<.42)for(let i=0;i<3;i++){zig(c,(rnd(s+i)-.5)*160,-1150,(i-1)*24,0,s+i*31,120);bolt(c,COL.bolt,i?2.5:6,a*(i?.7:1))}
  c.save();c.scale(1,.18);const f=c.createRadialGradient(0,0,5,0,0,420);f.addColorStop(0,'rgba(235,245,255,'+a+')');f.addColorStop(.4,'rgba(90,160,255,'+.6*a+')');f.addColorStop(1,'rgba(90,160,255,0)');c.fillStyle=f;c.beginPath();c.arc(0,0,420,0,7);c.fill();c.restore();
  if(!calm&&t<.16){c.fillStyle='rgba(215,232,255,'+(.16-t)*4.5+')';c.fillRect(-2500,-2500,5000,5000)}c.restore()}
return{lite:0,aura,spot,smoke,strike}})();
