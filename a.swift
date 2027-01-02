import Foundation
import MapKit
let la=39.925,lo=32.925
func ap(_ q:String,_ d:Double,_ poi:Bool){let r=MKLocalSearch.Request();r.naturalLanguageQuery=q;r.region=MKCoordinateRegion(center:CLLocationCoordinate2D(latitude:la,longitude:lo),span:MKCoordinateSpan(latitudeDelta:d,longitudeDelta:d*1.25));if poi{r.resultTypes = .pointOfInterest}
 var b=false;MKLocalSearch(request:r).start{c,e in print("== APPLE",q,d,poi,e.map{"\($0.localizedDescription)"} ?? "");for i in c?.mapItems ?? []{let p=i.placemark;print("  ",i.name ?? "-","|",p.title ?? "-","|",p.coordinate.latitude,p.coordinate.longitude)};b=true}
 let t=Date();while !b&&Date().timeIntervalSince(t)<12{RunLoop.main.run(until:Date()+0.1)}}
for q in ["Miniciyt natoyolu","Minicity natoyolu","Minicity","Minicity AVM","Miniciyt","Minicity Mamak","Natoyolu Caddesi 238"]{ap(q,0.4,false)}
ap("Minicity",0.15,true);ap("Miniciyt",0.15,true)
