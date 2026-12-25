// Змагальна арена: трибуни, екрани, татамі з червоною межею. Малюється один раз у картинку 1440×1000
const ARENA=(()=>{let C=null;
return()=>{if(C)return C;C=document.createElement('canvas');C.width=1440;C.height=1000;const g=C.getContext('2d');
  let s=7;const R=()=>(s=(s*16807)%2147483647)/2147483647,poly=(p,f,k,w=4)=>{g.beginPath();p.forEach(([x,y],i)=>i?g.lineTo(x,y):g.moveTo(x,y));g.closePath();if(f){g.fillStyle=f;g.fill()}if(k){g.strokeStyle=k;g.lineWidth=w;g.lineJoin='round';g.stroke()}};
  const lin=(y0,y1,a)=>{const q=g.createLinearGradient(0,y0,0,y1);a.forEach(([o,c])=>q.addColorStop(o,c));return q};
  g.fillStyle=lin(0,680,[[0,'#070b16'],[.45,'#101a30'],[1,'#1a2846']]);g.fillRect(0,0,1440,1000);
  // трибуни: що ближче, то більші й світліші глядачі
  const SK=['#c98d68','#b87a55','#dca680','#a96b4a','#e2b592'],HR=['#1c1514','#2b1c16','#4a3020','#15161c','#6b4a2c'],TS=['#2b4f8f','#8f2a30','#c9a13a','#3b4358','#d9dbe0','#24324f','#4f6d3c','#6b3f77'];
  for(let r=0;r<7;r++){const y=212+r*50,k=.62+r*.085,d=.3+r*.085;
    g.fillStyle='rgb('+(16+r*4)+','+(25+r*5)+','+(46+r*7)+')';g.fillRect(0,y+18*k,1440,60);g.fillStyle='rgba(0,0,0,.35)';g.fillRect(0,y+18*k,1440,5);
    for(let x=-10+(r%2)*17;x<1450;x+=34*k+R()*7){
      const ai=[330,1080].some(a=>Math.abs(x-a-(a<720?-1:1)*r*7)<30*k);if(ai||R()<.07)continue;
      const up=R()<.1,Y=y+R()*6;g.save();g.translate(x,Y);g.scale(k,k);g.globalAlpha=1;
      const t=TS[R()*8|0],h=SK[R()*5|0],hr=HR[R()*5|0];g.strokeStyle='#0a0f1c';g.lineWidth=2.5;
      if(up){g.strokeStyle=h;g.lineWidth=6;g.lineCap='round';g.beginPath();g.moveTo(-11,20);g.lineTo(-16,-18);g.moveTo(11,20);g.lineTo(17,-16);g.stroke();g.strokeStyle='#0a0f1c';g.lineWidth=2.5}
      g.fillStyle=t;g.beginPath();g.moveTo(-17,50);g.quadraticCurveTo(-18,15,0,13);g.quadraticCurveTo(18,15,17,50);g.closePath();g.fill();g.stroke();
      g.fillStyle=h;g.beginPath();g.ellipse(0,1,9.5,11.5,0,0,7);g.fill();g.stroke();
      g.fillStyle=hr;g.beginPath();g.ellipse(0,-4,10.5,9,0,Math.PI*.98,Math.PI*2.02);g.fill();if(R()<.35){g.beginPath();g.ellipse(-8,3,4,11,0,0,7);g.fill()}
      g.restore()}
    g.fillStyle='rgba(8,13,28,'+(.72-d*.8)+')';g.fillRect(0,y-16,1440,52);
  }
  for(const a of[330,1080]){const o=a<720?-1:1;poly([[a-20,205],[a+20,205],[a+20+o*50+14,575],[a-20+o*50-14,575]],'#22304f','#0a0f1c',4);for(let i=0;i<14;i++){const y=214+i*26,x=a+o*50*(y-205)/370;g.fillStyle='rgba(190,205,235,.2)';g.fillRect(x-24-i*.6,y,48+i*1.2,4)}}
  // темний верх, ферми та прожектори
  g.fillStyle=lin(0,330,[[0,'#060a14'],[.55,'rgba(6,10,20,.94)'],[1,'rgba(6,10,20,0)']]);g.fillRect(0,0,1440,330);
  g.strokeStyle='#2a3552';g.lineWidth=5;g.beginPath();g.moveTo(0,40);g.lineTo(1440,40);g.moveTo(0,78);g.lineTo(1440,78);for(let x=0;x<1440;x+=48){g.moveTo(x,78);g.lineTo(x+24,40);g.lineTo(x+48,78)}g.stroke();
  g.globalCompositeOperation='lighter';
  for(const[x,tx]of[[130,330],[330,480],[1110,960],[1310,1110]]){const q=g.createLinearGradient(x,90,tx,760);q.addColorStop(0,'rgba(190,212,255,.34)');q.addColorStop(1,'rgba(190,212,255,0)');g.fillStyle=q;g.beginPath();g.moveTo(x-12,96);g.lineTo(x+12,96);g.lineTo(tx+135,790);g.lineTo(tx-135,790);g.fill()}
  g.globalCompositeOperation='source-over';
  for(const x of[130,330,1110,1310]){poly([[x-20,72],[x+20,72],[x+15,100],[x-15,100]],'#1d2438','#0a0f1c',4);g.fillStyle='#f4f8ff';g.beginPath();g.ellipse(x,100,14,5,0,0,7);g.fill()}
  // екран над центром
  g.strokeStyle='#2a3552';g.lineWidth=5;g.beginPath();g.moveTo(560,0);g.lineTo(560,120);g.moveTo(880,0);g.lineTo(880,120);g.stroke();
  poly([[490,112],[950,112],[934,300],[506,300]],'#0d1528','#05080f',8);poly([[508,128],[932,128],[919,284],[521,284]],lin(128,284,[[0,'#1f5fc4'],[1,'#143d80']]));
  poly([[508,128],[700,128],[640,284],[521,284]],'#c9252c');
  const F='Montserrat,system-ui,sans-serif';g.textAlign='center';g.fillStyle='#fff';g.font='italic 900 62px '+F;g.fillText('KARATE',720,196);g.font='italic 900 26px '+F;g.fillText('FIGHTING CHAMPIONSHIP',720,232);g.font='italic 800 20px '+F;g.fillStyle='#ffd98a';g.fillText('FERENTS TEAM',720,264);
  // борти навколо татамі
  poly([[-10,562],[1450,562],[1450,676],[-10,676]],'#0f1830','#05080f',6);
  const P=[['#c9252c','FERENTS TEAM'],['#13233f','KARATE'],['#1f5fc4','НАВАРІЯ'],['#13233f','FERENTS TEAM'],['#c9252c','СИХІВ'],['#13233f','KARATE']];
  P.forEach(([c,t],i)=>{const x=i*240;poly([[x+5,572],[x+235,572],[x+235,662],[x+5,662]],c,'#05080f',4);g.fillStyle='rgba(255,255,255,.1)';g.fillRect(x+8,575,224,9);g.fillStyle='#f4f2ec';g.font='italic 900 '+(t.length>9?26:32)+'px '+F;g.fillText(t,x+120,628)});
  // підлога: темний паркет, червона межа, синє татамі
  g.fillStyle=lin(676,1000,[[0,'#1a2036'],[1,'#0d1222']]);g.fillRect(-10,676,1460,330);
  const X=(u,v)=>720+u*(620+v*640),Y=v=>692+Math.pow(v,1.35)*330,cell=(u0,u1,v0,v1,c)=>poly([[X(u0,v0),Y(v0)],[X(u1,v0),Y(v0)],[X(u1,v1),Y(v1)],[X(u0,v1),Y(v1)]],c,'rgba(6,14,34,.75)',3);
  const N=10,M=5;for(let j=0;j<M;j++)for(let i=0;i<N;i++){const red=j===0||i===0||i===N-1,z=R()*10-5;cell(-1+i*2/N,-1+(i+1)*2/N,j/M,(j+1)/M,red?`rgb(${176+z+j*5},${36+z},${44+z})`:`rgb(${32+z},${88+z+j*7},${186+z+j*8})`)}
  // світло на татамі й тінь по краях
  g.globalCompositeOperation='lighter';g.save();g.translate(720,850);g.scale(1,.24);let q=g.createRadialGradient(0,0,40,0,0,620);q.addColorStop(0,'rgba(190,212,255,.3)');q.addColorStop(1,'rgba(190,212,255,0)');g.fillStyle=q;g.fillRect(-720,-720,1440,1440);g.restore();g.globalCompositeOperation='source-over';
  q=g.createRadialGradient(720,620,420,720,620,980);q.addColorStop(0,'rgba(4,7,16,0)');q.addColorStop(1,'rgba(4,7,16,.62)');g.fillStyle=q;g.fillRect(0,0,1440,1000);
  return C}})();
