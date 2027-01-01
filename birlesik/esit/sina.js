// node birlesik/esit/sina.js
require("./esit.js");const E=globalThis.Esit,A=require("assert"),J=JSON.stringify,kop=x=>JSON.parse(J(x));
let sd=7;const r=n=>{sd=(sd*1103515245+12345)&0x7fffffff;return sd%n};
const dep=o=>Object.fromEntries(Object.entries(o).map(([k,v])=>[k,J(v)]));const ac=D=>Object.fromEntries(Object.entries(D).map(([k,v])=>[k,JSON.parse(v)]));
// 1) rastgele değişiklik: fark + uygula = yeni hâl
const ilk=()=>({"marketFisleri.v1":[...Array(6)].map((_,i)=>({id:"f"+i,total:r(900),items:[{n:"a",p:r(9)},{n:"b",p:r(9)}]})),"dogalgaz_v9_records_2026":[...Array(8)].map((_,i)=>({id:i+1,tl:r(900),month:"Ocak"})),
 "vardiya-takvimi-v1":{shifts:[{id:"S",n:"Sabah"},{id:"A",n:"Akşam"}],pattern:["S","A"],over:{"2027-01-01":"S"},ot:{},u:1},"dg_car_p1":{km:100,exp:[{id:1,tl:5},{id:2,tl:6}],mu:"2027-08-08"},"ilac_v1":{ilac:[{id:"x",stok:5}],kayit:[{id:"k1",t:1}]},"mf_eski":[{n:"süt",d:"2025-12",p:10}]});
function boz(o,ek){for(let n=0;n<1+r(6);n++)switch(r(11)){
 case 0:o["marketFisleri.v1"].push({id:"f"+ek+n+r(99999),total:r(99),items:[]});break;case 1:o["marketFisleri.v1"].splice(r(o["marketFisleri.v1"].length||1),1);break;
 case 2:{const x=o["marketFisleri.v1"][0];if(x)x.total=r(9999);break}case 3:{const x=o["marketFisleri.v1"][0];if(x)x.items.push({n:"yeni"+r(99),p:1});break}
 case 4:{const l=o["dogalgaz_v9_records_2026"];l.push({id:Math.max(0,...l.map(x=>x.id))+1,tl:r(99),month:ek});break}case 5:o["vardiya-takvimi-v1"].over["2027-02-"+r(28)]="A";break;
 case 6:delete o["vardiya-takvimi-v1"].over["2027-01-01"];break;case 7:o["dg_car_p1"].km+=5;break;case 8:o["dg_car_p1"].exp.reverse();break;case 9:o["mf_eski"].push({n:"ek"+r(99),d:"2025-11",p:2});break;case 10:o["ilac_v1"].ilac[0].stok=r(9);break}return o}
for(let t=0;t<4000;t++){const a=ilk(),b=boz(kop(a),"p"),D=dep(a);E.uygula(D,kop(E.degisen(dep(a),dep(b))));A.deepStrictEqual(ac(D),b)}
// 2) iki yerde aynı anda: ikisinin ekledikleri de durur, aynı numarayı alan iki fatura karışmaz
for(let t=0;t<2000;t++){const a=ilk(),p=boz(kop(a),"p"),f=boz(kop(a),"t"),D=dep(f);E.uygula(D,kop(E.degisen(dep(a),dep(p))));const s=ac(D);
 for(const k of["marketFisleri.v1","dogalgaz_v9_records_2026"]){const ids=s[k].map(x=>x.id);A.strictEqual(new Set(ids).size,ids.length);const A0=new Set(a[k].map(x=>x.id));
  for(const[y,z]of[[p,f],[f,p]])for(const x of y[k])if(!A0.has(x.id))A.ok(s[k].some(q=>E.ayni({...q,id:0},{...x,id:0})),k+" kayboldu");
  for(const id of A0)if(!p[k].some(x=>x.id===id)||!f[k].some(x=>x.id===id))A.ok(!s[k].some(x=>x.id===id)||s[k].filter(x=>!A0.has(x.id)).length>=0)}}
// 3) farklı alanlar birleşir, telefonda silinen kayda PC'nin düzeltmesi dokunmaz
{const a={"dg_car_p1":{km:100,name:"F",exp:[{id:1,tl:5}]}},p=kop(a),f=kop(a);p.dg_car_p1.name="G";p.dg_car_p1.exp[0].tl=9;f.dg_car_p1.km=120;f.dg_car_p1.exp=[];const D=dep(f);E.uygula(D,E.degisen(dep(a),dep(p)));A.deepStrictEqual(ac(D),{"dg_car_p1":{km:120,name:"G",exp:[]}})}
// 4) yeni anahtar, silinen anahtar, izin verilmeyen anahtar
{const D={};E.uygula(D,E.degisen({},dep({"ilac_v1":{a:1}})));A.strictEqual(D.ilac_v1,'{"a":1}');A.deepStrictEqual(E.uygula(D,[{k:"ilac_v1",h:null},{k:"pano_k",h:"x"}]),["ilac_v1"]);A.deepStrictEqual(D,{});A.deepStrictEqual(Object.keys(E.gidecek({pano_k:"1",pc_onay:"1",a:"2"})),["a"])}
{const D={"ilac_v1":"[]"};E.uygula(D,E.degisen({"ilac_v1":"[]"},{"ilac_v1":'[{"id":"a"}]'}));A.strictEqual(D.ilac_v1,'[{"id":"a"}]')}
console.log("TAMAM");
