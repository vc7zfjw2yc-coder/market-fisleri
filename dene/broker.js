// Deneme MQTT sunucusu (WebSocket), saklanan mesaj destekli
const http=require('http'),cr=require('crypto');const sak=new Map(),us=new Set();
const enc=(b,g)=>{const l=[b];let n=g.length;do{let q=n%128;n=n/128|0;if(n)q|=128;l.push(q)}while(n);return Buffer.concat([Buffer.from(l),g])};
const pub=(k,d,r)=>{const t=Buffer.from(k);return enc(0x30|r,Buffer.concat([Buffer.from([t.length>>8,t.length&255]),t,d]))};
const s=http.createServer();s.on('upgrade',(q,so)=>{const a=cr.createHash('sha1').update(q.headers['sec-websocket-key']+'258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
so.write('HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: '+a+'\r\nSec-WebSocket-Protocol: mqtt\r\n\r\n');
const c={so,ab:new Set()};us.add(c);let b=Buffer.alloc(0),m=Buffer.alloc(0);const yol=d=>{const h=d.length<126?Buffer.from([0x82,d.length]):d.length<65536?Buffer.from([0x82,126,d.length>>8,d.length&255]):(()=>{const x=Buffer.alloc(10);x[0]=0x82;x[1]=127;x.writeBigUInt64BE(BigInt(d.length),2);return x})();so.write(Buffer.concat([h,d]))};c.yol=yol;
so.on('data',d=>{b=Buffer.concat([b,d]);for(;;){if(b.length<2)return;let n=b[1]&127,i=2;if(n===126){if(b.length<4)return;n=b.readUInt16BE(2);i=4}else if(n===127){if(b.length<10)return;n=Number(b.readBigUInt64BE(2));i=10}if(b.length<i+4+n)return;const k=b.slice(i,i+4),p=Buffer.from(b.slice(i+4,i+4+n));for(let j=0;j<n;j++)p[j]^=k[j&3];const op=b[0]&15;b=b.slice(i+4+n);if(op===8){so.end();return}m=Buffer.concat([m,p]);coz()}});
function coz(){for(;;){let n=0,f=1,i=1,t=false;while(i<m.length&&i<5){n+=(m[i]&127)*f;f*=128;if(!(m[i++]&128)){t=true;break}}if(!t||m.length<i+n)return;const h=m[0],g=m.slice(i,i+n);m=m.slice(i+n);
if(h>>4===1)yol(Buffer.from([0x20,2,0,0]));else if(h===0x82){let j=2;const r=[];while(j<g.length){const l=g.readUInt16BE(j),k=g.slice(j+2,j+2+l).toString();c.ab.add(k);r.push(0);j+=3+l}yol(enc(0x90,Buffer.concat([g.slice(0,2),Buffer.from(r)])));for(const k of c.ab)if(sak.has(k))yol(pub(k,sak.get(k),1))}
else if(h>>4===3){const l=g.readUInt16BE(0),k=g.slice(2,2+l).toString(),d=g.slice(2+l);if(h&1)d.length?sak.set(k,d):sak.delete(k);for(const o of us)if(o.ab.has(k))o.yol(pub(k,d,0))}else if(h===0xC0)yol(Buffer.from([0xD0,0]))}}
so.on('close',()=>us.delete(c));so.on('error',()=>us.delete(c))});s.listen(18830,'127.0.0.1');
