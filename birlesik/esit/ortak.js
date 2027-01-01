/* Saatim ve Kadran ayarları sayfalarının ortak yanı: telefondan gelen bilgi (S: özet, G: ayrıntı) ve gönderilen işin durumu. Yönetici: Ali Kıyak */
"use strict";
const $=i=>document.getElementById(i),esc=s=>String(s??"").replace(/[&<>"]/g,c=>"&#"+c.charCodeAt(0)+";"),nf=n=>Math.round(n).toLocaleString("tr-TR"),p2=n=>String(n).padStart(2,"0");
let S=parent.saatSon||null,G=parent.ayrinti||null,is_=null;
try{is_=JSON.parse(localStorage.getItem("__is"))}catch(e){}
/** Telefona iş yollar; ad: durum satırında görünür */
function yap(ad,o){is_={ad,s:parent.saatIs(o)};localStorage.setItem("__is",JSON.stringify(is_));hal()}
function hal(){const h=$("h");let c="",m="";
 if(!S)c="er",m="<b>Saat bağlı değil.</b> <span>Masaüstündeki Saat panosunun karekodunu iPhone'un kamerasıyla okut.</span>";
 else if(is_){const e=G&&G.is&&G.is.s>=is_.s?(G.is.s===is_.s?G.is.h:"tamam"):null,a="<b>"+esc(is_.ad)+":</b> ";
  if(!e)m=a+"telefona gidiyor. <span>Telefonda Kadran Atölyesi açıksa hemen olur.</span>";else if(e==="yapılıyor")m=a+"yapılıyor…";else if(e==="tamam")c="ok",m=a+"tamam.";else c="er",m=a+"olmadı. <span>"+esc(e)+"</span>"}
 h.className=c;h.style.display=m?"flex":"none";h.lastElementChild.innerHTML=m}
window.saat=s=>{S=s;hal();ciz()};window.ayrintiGeldi=g=>{G=g;hal();ciz()};
/** Yazı yazılırken sayfa yeniden çizilmez */
const yaziyor=()=>{const a=document.activeElement;return a&&a.tagName==="INPUT"&&a.value!==""};
