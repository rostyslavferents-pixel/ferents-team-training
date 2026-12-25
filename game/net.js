// Звʼязок двох телефонів. Канал Supabase Realtime зводить гравців за кодом, далі удари йдуть напряму (WebRTC).
// Якщо напряму не вийшло, удари йдуть через той самий канал.
window.KNET=(()=>{
  function channel(code,on,state){
    let ws,ok=false,dead=false,ref=1,hb=0,tries=0;const topic='realtime:kfc-'+code,q=[];
    const raw=(t,e,p)=>{if(ws&&ws.readyState===1)ws.send(JSON.stringify({topic:t,event:e,payload:p,ref:String(ref++),join_ref:'1'}))};
    const put=m=>raw(topic,'broadcast',{type:'broadcast',event:'m',payload:m});
    function open(){
      if(dead)return;const C=window.KFC_NET;ok=false;
      try{ws=new WebSocket(C.url.replace(/^http/,'ws')+'/realtime/v1/websocket?apikey='+encodeURIComponent(C.key)+'&vsn=1.0.0')}catch(e){state('off');return}
      const me=ws;
      ws.onopen=()=>{raw(topic,'phx_join',{config:{broadcast:{self:false,ack:false},presence:{key:''},postgres_changes:[],private:!!C.token},...(C.token?{access_token:C.token()}:{})});clearInterval(hb);hb=setInterval(()=>raw('phoenix','heartbeat',{}),20000)};
      ws.onmessage=e=>{let m;try{m=JSON.parse(e.data)}catch(_){return}if(m.topic!==topic)return;
        if(m.event==='phx_reply'&&!ok){if(m.payload&&m.payload.status==='ok'){ok=true;tries=0;while(q.length)put(q.shift());state('on')}else{state('off');ws.close()}}
        else if(m.event==='phx_error'||m.event==='phx_close')ws.close();
        else if(m.event==='broadcast'&&m.payload&&m.payload.payload&&typeof m.payload.payload==='object')on(m.payload.payload)};
      ws.onclose=()=>{clearInterval(hb);if(dead||me!==ws)return;ok=false;if(++tries>6){state('off');return}state('lost');setTimeout(open,Math.min(4000,500*tries))};
    }
    open();
    return{send:m=>ok?put(m):q.length<40&&q.push(m),fast:m=>ok&&put(m),close(){dead=true;clearInterval(hb);setTimeout(()=>{try{ws.close()}catch(e){}},250)}};
  }
  // прямий канал: неважливо, чи дійшов кожен пакет, бо в наступному є все попереднє
  function direct(host,sig,on,state){
    let pc,dc,rem=false;const wait=[];
    const use=c=>{dc=c;c.onopen=()=>state(true);c.onclose=()=>state(false);c.onmessage=e=>{try{on(JSON.parse(e.data))}catch(_){}}};
    try{pc=new RTCPeerConnection({iceServers:[{urls:['stun:stun.l.google.com:19302','stun:stun.cloudflare.com:3478']}]})}catch(e){return{get up(){return false},send(){},sig(){},close(){}}}
    pc.onicecandidate=e=>e.candidate&&sig({c:e.candidate.toJSON()});
    if(host){use(pc.createDataChannel('kfc',{ordered:false,maxRetransmits:0}));pc.createOffer().then(o=>pc.setLocalDescription(o)).then(()=>sig({s:pc.localDescription.toJSON()})).catch(()=>{})}
    else pc.ondatachannel=e=>use(e.channel);
    return{get up(){return!!dc&&dc.readyState==='open'},
      send(m){try{dc.send(JSON.stringify(m))}catch(e){}},
      async sig(d){try{if(d.s){await pc.setRemoteDescription(d.s);rem=true;for(const c of wait.splice(0))pc.addIceCandidate(c).catch(()=>{});if(!host){await pc.setLocalDescription(await pc.createAnswer());sig({s:pc.localDescription.toJSON()})}}else if(d.c){rem?pc.addIceCandidate(d.c).catch(()=>{}):wait.push(d.c)}}catch(e){}},
      close(){try{pc.close()}catch(e){}}};
  }
  return{channel,direct};
})();
