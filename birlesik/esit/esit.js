/* PC ile eşitleme: kayıtlardaki değişikliği kayıt kayıt bulur ve uygular. Telefon ve PC aynı dosyayı kullanır.
   Telefon esastır: PC değişikliklerini sırayla yollar, telefon uygular ve son sırayı bildirir. Yönetici: Ali Kıyak */
(function(g){
"use strict";
var YAZ=/^(vardiya-takvimi-v1|marketFisleri\.v1|mf_eski|ilac_v1|dg_prof|dg_yerler|dg_yol_gizli|dg_tripbase|dg_tripcal|dogalgaz_v9_records_2026.*|dogalgaz_meter.*|dg_car_.*|dg_carph_.*|dg_carlg_.*)$/;
var GITMEZ=/^(pano.*|pc_.*|__.*)$/;
var YEREL=/^(cam_.*|mf_cam|mf_theme|dg_cam|dogalgaz_theme|dg_icons|dg_appicon|dg_last|dg_ty|dg_tutar_ac|dg_fuel|dg_kdr_opts|dg_map)$/;
function nes(x){return x!==null&&typeof x==="object"&&!Array.isArray(x)}
function ayni(a,b){if(a===b)return true;if(Array.isArray(a)){if(!Array.isArray(b)||a.length!==b.length)return false;for(var i=0;i<a.length;i++)if(!ayni(a[i],b[i]))return false;return true}
 if(!nes(a)||!nes(b))return false;var k=Object.keys(a),m=Object.keys(b);if(k.length!==m.length)return false;for(var j=0;j<k.length;j++)if(!Object.prototype.hasOwnProperty.call(b,k[j])||!ayni(a[k[j]],b[k[j]]))return false;return true}
function kimlik(x){return nes(x)&&(typeof x.id==="string"||typeof x.id==="number")?typeof x.id+":"+x.id:null}
// Her elemanın ayrı kimliği olan liste
function kimlikli(a){if(!Array.isArray(a))return false;var s={};for(var i=0;i<a.length;i++){var k=kimlik(a[i]);if(k===null||s[k])return false;s[k]=1}return true}
function kop(x){return x===undefined?undefined:JSON.parse(JSON.stringify(x))}
function sira(a){return a.map(kimlik).join("|")}
/* İşlemler: {p:yol, v:değer} yaz · {p, s:1} sil · {p, e:kayıt} ekle · {p, d:kimlik} çıkar · {p, x:[..], y:[..]} değerden çıkar/ekle
   yol parçası: metin (alan) ya da {i:kimlik} (kayıt) */
function fark(a,b,p,o){
 if(ayni(a,b))return;
 if(Array.isArray(a)&&Array.isArray(b)&&kimlikli(a)&&kimlikli(b)&&(a.length||b.length)){
  var A={},B={};a.forEach(function(x){A[kimlik(x)]=x});b.forEach(function(x){B[kimlik(x)]=x});
  a.forEach(function(x){var k=kimlik(x);if(!B[k])o.push({p:p,d:k})});
  b.forEach(function(x){var k=kimlik(x);if(!A[k])o.push({p:p,e:kop(x)});else fark(A[k],x,p.concat([{i:k}]),o)});
  // yalnız yer değişmişse yeni sıra da gider
  var ka=a.filter(function(x){return B[kimlik(x)]}),kb=b.filter(function(x){return A[kimlik(x)]});
  if(sira(ka)!==sira(kb))o.push({p:p,o:b.map(kimlik)});
  return}
 if(Array.isArray(a)&&Array.isArray(b)&&a.concat(b).length&&a.concat(b).every(function(x){return x!==null&&typeof x==="object"})){
  var kal=a.slice(),y=[],tut=[];b.forEach(function(x){var i=kal.findIndex(function(q){return ayni(q,x)});if(i<0)y.push(kop(x));else tut.push(kal.splice(i,1)[0])});
  // sırası bozulmadıysa: çıkanlar ve sona eklenenler
  var son=a.filter(function(q){return kal.indexOf(q)<0}).concat(y);
  if(ayni(son,b)){o.push({p:p,x:kop(kal),y:y});return}
  o.push({p:p,v:kop(b)});return}
 if(nes(a)&&nes(b)){Object.keys(a).forEach(function(k){if(!Object.prototype.hasOwnProperty.call(b,k))o.push({p:p.concat([k]),s:1})});
  Object.keys(b).forEach(function(k){if(!Object.prototype.hasOwnProperty.call(a,k))o.push({p:p.concat([k]),v:kop(b[k])});else fark(a[k],b[k],p.concat([k]),o)});return}
 o.push({p:p,v:kop(b)})}
function yeniKimlik(l,x){if(typeof x.id==="number"){var m=0;l.forEach(function(q){if(typeof q.id==="number"&&q.id>m)m=q.id});return m+1}return x.id+"-"+Math.random().toString(36).slice(2,6)}
function bul(l,k){for(var i=0;i<l.length;i++)if(kimlik(l[i])===k)return i;return-1}
// tek işlem; kaydı telefonda silinmişse sessizce geçer
function isle(kok,i){
 if(!i.p.length)return i.v!==undefined?kop(i.v):uc(kok,i);
 var c=kok,n=i.p.length,son=i.s||i.v!==undefined?n-1:n;
 for(var j=0;j<son;j++){var q=i.p[j];
  if(typeof q==="object"){if(!Array.isArray(c))return kok;var w=bul(c,q.i);if(w<0)return kok;c=c[w]}
  else{if(!c||typeof c!=="object")return kok;if(c[q]===undefined||c[q]===null){if(i.s||i.d)return kok;c[q]=typeof i.p[j+1]==="string"?{}:(j+1===n?[]:{})}c=c[q]}}
 if(son<n){var z=i.p[n-1];if(typeof z==="object"){if(!Array.isArray(c))return kok;var f=bul(c,z.i);if(f>=0){if(i.s)c.splice(f,1);else c[f]=kop(i.v)}}
  else if(c&&typeof c==="object"){if(i.s)delete c[z];else c[z]=kop(i.v)}return kok}
 uc(c,i);return kok}
function uc(c,i){
 if(!Array.isArray(c))return c;
 if(i.e){var f=bul(c,kimlik(i.e)),x=kop(i.e);if(f>=0){if(ayni(c[f],x))return c;x.id=yeniKimlik(c,x)}c.push(x)}
 else if(i.d!==undefined){var g2=bul(c,i.d);if(g2>=0)c.splice(g2,1)}
 else if(i.o){var s={};i.o.forEach(function(k,n){s[k]=n});var t=c.map(function(x,n){return{x:x,n:n,s:s[kimlik(x)]}});t.sort(function(a,b){return a.s===undefined||b.s===undefined?a.n-b.n:a.s-b.s});for(var n=0;n<t.length;n++)c[n]=t[n].x}
 else if(i.x||i.y){(i.x||[]).forEach(function(q){var n=c.findIndex(function(w){return ayni(w,q)});if(n>=0)c.splice(n,1)});(i.y||[]).forEach(function(q){if(!c.some(function(w){return ayni(w,q)}))c.push(kop(q))})}
 return c}
function coz(s){if(s===undefined||s===null)return undefined;try{var v=JSON.parse(s);return v!==null&&typeof v==="object"?v:undefined}catch(e){return undefined}}
/** İki depo arasındaki fark: [{k:anahtar, h:ham metin|null} ya da {k, i:[işlemler]}] */
function degisen(A,B){var o=[];var K={};Object.keys(A).concat(Object.keys(B)).forEach(function(k){K[k]=1});
 Object.keys(K).forEach(function(k){if(!YAZ.test(k)||A[k]===B[k])return;if(B[k]===undefined){o.push({k:k,h:null});return}
  var a=coz(A[k]),b=coz(B[k]);if(a===undefined||b===undefined||Array.isArray(a)!==Array.isArray(b)){o.push({k:k,h:B[k]});return}
  var l=[];fark(a,b,[],l);if(l.length)o.push({k:k,i:l})});return o}
/** Değişikliği depoya uygular; değişen anahtarları döner */
function uygula(D,l){var c={};l.forEach(function(q){if(!q||!YAZ.test(q.k))return;var e=D[q.k];
  if(q.i){var v=coz(e);if(v===undefined){var b=q.i[0];v=b&&b.p.length===0&&(b.e||b.y)||b&&b.p.length&&typeof b.p[0]==="object"?[]:{}}q.i.forEach(function(i){v=isle(v,i)});D[q.k]=JSON.stringify(v)}
  else if(q.h===null)delete D[q.k];else if(typeof q.h==="string")D[q.k]=q.h;
  if(D[q.k]!==e)c[q.k]=1});return Object.keys(c)}
function oku(ls){var o={};for(var i=0;i<ls.length;i++){var k=ls.key(i);o[k]=ls.getItem(k)}return o}
function gidecek(o){var r={};Object.keys(o).forEach(function(k){if(!GITMEZ.test(k))r[k]=o[k]});return r}
g.Esit={fark:function(a,b){var o=[];fark(a,b,[],o);return o},degisen:degisen,uygula:uygula,oku:oku,gidecek:gidecek,ayni:ayni,YAZ:YAZ,YEREL:YEREL,GITMEZ:GITMEZ}
})(typeof window!=="undefined"?window:globalThis);
