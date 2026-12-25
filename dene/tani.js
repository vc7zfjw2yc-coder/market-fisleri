const m=s=>{const b=Buffer.from(s);return Buffer.concat([Buffer.from([b.length>>8,b.length&255]),b])};
const pk=(b,g)=>{const l=[b];let n=g.length;do{let q=n%128;n=n/128|0;if(n)q|=128;l.push(q)}while(n);return Buffer.concat([Buffer.from(l),g])};
for(const u of ['wss://broker.emqx.io:8084/mqtt','wss://mqtt.eclipseprojects.io:443/mqtt','wss://mqtt.eclipseprojects.io/mqtt','wss://broker.hivemq.com:8884/mqtt','wss://test.mosquitto.org:8081/mqtt','wss://test.mosquitto.org:8091/mqtt'])for(const boy of [200,3000,30000]){
 const w=new WebSocket(u,'mqtt');w.binaryType='arraybuffer';const t=Date.now(),L=(...a)=>console.log('TANI',u,boy,Date.now()-t+'ms',...a),k='arck/dene'+Math.random().toString(36).slice(2);
 w.onopen=()=>{L('acildi');w.send(pk(0x10,Buffer.concat([m('MQTT'),Buffer.from([4,2,0,60]),m('arc'+Math.random().toString(36).slice(2,14))])))};
 w.onmessage=e=>{const b=Buffer.from(e.data);if(b[0]===0x20){L('connack',b[3]);w.send(pk(0x82,Buffer.concat([Buffer.from([0,1]),m(k),Buffer.from([0])])))}else if(b[0]===0x90){w.send(pk(0x31,Buffer.concat([m(k),Buffer.alloc(boy,65)])))}else L('geldi',b[0]>>4,b.length)};
 w.onclose=e=>L('kapandi',e.code,e.reason);w.onerror=e=>L('hata',e.message||e.error?.message||'')}
setTimeout(()=>process.exit(0),25000);
