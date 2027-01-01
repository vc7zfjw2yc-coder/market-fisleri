/* iPhone: kayıt değişince PC'ye gidecek hâli uygulamaya verir, PC'den geleni kayıtlara işler (PcTam.swift). Yönetici: Ali Kıyak */
(function(){
"use strict";
var h=window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.fis;if(!h||!window.Esit||window.top!==window)return;
var E=window.Esit,P=Storage.prototype,yaz=P.setItem,sil=P.removeItem,z=0,acik=false,son=0,kirli=0,kilit=false,bekleyen=null;
var menu=!/\/(vardiya|fis|fatura|ilac|pano)\//.test(location.pathname);
function onay(){try{return JSON.parse(localStorage.getItem("pc_onay"))||{}}catch(e){return{}}}
function ver(c){clearTimeout(z);h.postMessage({cmd:"pcDepo",data:JSON.stringify({sayfa:E.gidecek(E.oku(localStorage)),onay:onay()}),c:c||[]})}
function degisti(){kirli=0;if(!acik||kilit)return;clearTimeout(z);z=setTimeout(ver,1500)}
P.setItem=function(k,v){if(kilit&&this===localStorage)return;yaz.call(this,k,v);if(this===localStorage)degisti()};
P.removeItem=function(k){if(kilit&&this===localStorage)return;sil.call(this,k);if(this===localStorage)degisti()};
["touchstart","pointerdown","keydown"].forEach(function(e){addEventListener(e,function(){son=Date.now()},true)});
addEventListener("input",function(){son=kirli=Date.now()},true);
// Form doldurulurken sayfa değişmez
function mesgul(){if(menu)return false;var a=document.activeElement,n=Date.now();return !!(a&&/^(INPUT|TEXTAREA|SELECT)$/.test(a.tagName)&&!/^(checkbox|radio|button)$/.test(a.type||""))||n-son<4000||(kirli&&n-kirli<300000)||!!document.querySelector("dialog[open]")}
function dene(){if(!bekleyen)return;if(mesgul()){setTimeout(dene,1500);return}
 var m=bekleyen,o=onay(),s0=+o[m.pc]||0,q=(m.q||[]).filter(function(x){return x&&x.s>s0&&Array.isArray(x.d)}).sort(function(a,b){return a.s-b.s});bekleyen=null;if(!q.length)return;
 var D=E.oku(localStorage),I=Object.assign({},D),c={};q.forEach(function(x){try{E.uygula(D,x.d).forEach(function(k){c[k]=1})}catch(e){}s0=Math.max(s0,x.s)});
 var L=Object.keys(c).filter(function(k){return D[k]!==I[k]});
 try{L.forEach(function(k){if(D[k]===undefined)sil.call(localStorage,k);else yaz.call(localStorage,k,D[k])})}
 catch(e){L.forEach(function(k){try{if(I[k]===undefined)sil.call(localStorage,k);else yaz.call(localStorage,k,I[k])}catch(x){}});return}
 o[m.pc]=s0;yaz.call(localStorage,"pc_onay",JSON.stringify(o));ver(L);
 if(L.length&&!menu){kilit=true;location.reload()}}
window.pcUygula=function(t){try{var m=typeof t==="string"?JSON.parse(t):t;if(m&&m.pc&&Array.isArray(m.q)){bekleyen=m;dene()}}catch(e){}};
window.pcBasla=function(){acik=true;ver()};
h.postMessage({cmd:"pcVar"})
})();
