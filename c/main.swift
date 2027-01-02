import Foundation
YerListesi.dosya=URL(fileURLWithPath:"birlesik/yerler.bin")
let la=39.925,lo=32.925
var t0=Date();_=YerListesi.ortak.ara("minicity",la,lo);print("== ilk",Date().timeIntervalSince(t0));t0=Date();_=YerListesi.ortak.ara("Miniciyt natoyolu",la,lo);print("== sonra",Date().timeIntervalSince(t0))
let Q=["Miniciyt natoyolu","Minicity","Kızılay","Ankamall","eczane","Natoyolu Caddesi","Mamak Belediyesi","esenboğa havalimanı","İzmir","a101 misket","ego hangar","Armada","Bilkent Şehir Hastanesi","koçtaş","645 sokak","İstanbul Havalimanı","Antalya otogar"]
func git(_ i:Int){if i>=Q.count{exit(0)};let t=Date();YolBul.ortak.ara(Q[i],la,lo){l in print("==",Q[i],String(format:"%.1f sn",Date().timeIntervalSince(t)));for y in l ?? [["ad":"NIL"]]{print("   ",y["ad"] ?? "","|",y["alt"] ?? "","|",String(format:"%.1f",YerListesi.uzak(la,lo,y["lat"] as? Double ?? 0,y["lon"] as? Double ?? 0)),"km")};DispatchQueue.main.asyncAfter(deadline:.now()+1.2){git(i+1)}}}
git(0);RunLoop.main.run()
