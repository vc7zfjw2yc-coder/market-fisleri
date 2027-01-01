/* PC sayfalarının rengi: zemin ve düğme rengini kullanıcı seçer, ara tonlar buradan hesaplanır. Yönetici: Ali Kıyak */
(function(){"use strict";
var P=function(h){return[1,3,5].map(function(i){return parseInt(h.slice(i,i+2),16)})},H=function(a){return"#"+a.map(function(x){return Math.round(Math.min(255,Math.max(0,x))).toString(16).padStart(2,"0")}).join("")},M=function(a,b,k){return a.map(function(x,i){return x+(b[i]-x)*k})};
var L=function(a){var v=a.map(function(x){x/=255;return x<=.04?x/12.92:Math.pow((x+.055)/1.055,2.4)});return .2126*v[0]+.7152*v[1]+.0722*v[2]},K=function(a,b){var x=L(a),y=L(b);return(Math.max(x,y)+.05)/(Math.min(x,y)+.05)};
var W=[255,255,255],S=[14,16,20],ILK={z:"#111214",v:"#3b82f6"};
function oku(){try{var o=JSON.parse(localStorage.getItem("__renk"));if(o&&/^#[0-9a-f]{6}$/i.test(o.z)&&/^#[0-9a-f]{6}$/i.test(o.v))return o}catch(e){}return ILK}
function kur(){var o=oku(),z=P(o.z),v=P(o.v),koyu=K(z,W)>=K(z,S),y=koyu?W:S,t=koyu?W:z,r=document.documentElement.style,q=function(k,x){r.setProperty("--"+k,H(x))};
 // orta tonda zemin okunmaz: yazı rahat okunana kadar koyulaşır ya da açılır
 for(var i=0;i<60&&K(M(z,koyu?W:S,koyu?.1:0),y)<9;i++)z=M(z,koyu?[0,0,0]:W,.06);
 if(koyu){q("z0",z);q("z1",M(z,W,.045));q("z2",M(z,W,.09));q("z3",M(z,W,.15));q("z4",M(z,W,.2));q("c",M(z,W,.17));q("s",M(z,W,.27))}
 else{q("z0",M(z,S,.07));q("z1",z);q("z2",M(z,W,.75));q("z3",M(z,S,.09));q("z4",M(z,S,.15));q("c",M(z,S,.13));q("s",M(z,S,.3))}
 var kart=koyu?M(z,W,.15):M(z,S,.07);q("y",y);var g=M(y,kart,.38);for(i=0;i<30&&K(g,kart)<4.6;i++)g=M(g,y,.08);q("g",g);q("y2",M(y,kart,.14));
 q("v",v);q("vy",K(v,W)>=3?W:S);q("vh",M(v,K(v,W)>=3?W:S,.14));var a=v;for(i=0;i<40&&K(a,z)<3.2;i++)a=M(a,y,.08);q("va",a);r.colorScheme=koyu?"dark":"light"}
kur();addEventListener("storage",function(e){if(e.key==="__renk")kur()});
window.Renk={oku:oku,koy:function(o){localStorage.setItem("__renk",JSON.stringify(o));kur()},ILK:ILK}
})();
