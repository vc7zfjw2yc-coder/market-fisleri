import Foundation

func yolSina() {
    let ph = #"{"features":[{"properties":{"name":"AŞTİ","street":"Mevlana Bulvarı","district":"Emek","city":"Çankaya","state":"Ankara","osm_value":"bus_stop"},"geometry":{"coordinates":[32.8142,39.9185]}},{"properties":{"name":"AŞTİ","street":"AŞTİ Alt Geçidi","city":"Ankara","state":"Ankara","osm_value":"station"},"geometry":{"coordinates":[32.8143741,39.9182467]}},{"properties":{"name":"Yeni Yol","osm_value":"proposed"},"geometry":{"coordinates":[32,39]}},{"properties":{"street":"Örnek Sokak","housenumber":"5","city":"Mamak"},"geometry":{"coordinates":[32.9,39.9]}}]}"#
    let l = YolBul.photonOku(Data(ph.utf8))!
    sart("arama: durak sona, kopya atılır", l.count == 2 && l[0]["ad"] as? String == "AŞTİ" && l[0]["alt"] as? String == "AŞTİ Alt Geçidi, Ankara" && l[1]["ad"] as? String == "Örnek Sokak No 5")
    let nm = #"[{"lat":"39.93","lon":"32.91","name":"Mamak Belediyesi","display_name":"Mamak Belediyesi, Mamak Caddesi, Mamak, Ankara, İç Anadolu Bölgesi, 06260, Türkiye"}]"#
    let n = YolBul.nominatimOku(Data(nm.utf8))!
    sart("yedek arama", n.count == 1 && n[0]["alt"] as? String == "Mamak Caddesi, Mamak, Ankara")
    sart("sokak numarası", YolBul.sokakNo("645 sokak") == "645" && YolBul.sokakNo("1012. Cd. no 5") == "1012" && YolBul.sokakNo("aşti") == nil && YolBul.sokakNo("29 Ekim Mahallesi") == nil)
    sart("sokak yazılışı", YolBul.duzelt("645 sokak") == "645. Sokak" && YolBul.duzelt("645.sk mamak") == "645. Sokak mamak" && YolBul.duzelt("638 cadde") == "638. Cadde")
    let sk: [[String: Any]] = [["ad": "642. Sokak", "alt": "Mamak", "lat": 39.92, "lon": 32.92], ["ad": "645. Sokak", "alt": "Çankaya", "lat": 39.8, "lon": 32.7], ["ad": "645. Sokak", "alt": "Mamak", "lat": 39.93, "lon": 32.93], ["ad": "Bakkal", "alt": "645. Sk., Mamak", "lat": 39.94, "lon": 32.93], ["ad": "1645. Sokak", "alt": "", "lat": 39.92, "lon": 32.92]]
    sart("yalnız aynı numara, yakından uzağa", YolBul.ayniNo(sk, "645", 39.92, 32.92).map { $0["alt"] as? String ?? "" } == ["Mamak", "645. Sk., Mamak", "Çankaya"])
    sart("numara yoksa benzerler", YolBul.ayniNo(sk, "777", 39.92, 32.92).count == 5)
    let ta = #"{"results":[{"type":"Street","address":{"streetName":"645. Sokak","municipalitySubdivision":"Misket","municipality":"Mamak","countrySubdivision":"Ankara"},"position":{"lat":39.93,"lon":32.93}}]}"#
    let ts = YolBul.tomtomAraOku(Data(ta.utf8)) ?? []
    sart("TomTom arama", ts.count == 1 && ts[0]["ad"] as? String == "645. Sokak" && ts[0]["alt"] as? String == "Misket, Mamak, Ankara" && YolBul.tomtomAra("645. Sokak", 39.9, 32.9, "K").absoluteString.contains("/search/645.%20Sokak.json?key=K"))
    sart("yol yok", YolBul.yolOku(Data(#"{"code":"NoRoute"}"#.utf8))?["hata"] != nil && YolBul.yolOku(Data("x".utf8)) == nil)
    sart("adres", YolBul.yolAdresleri(39.9, 32.8, 370, 39.8, 32.7).count == 2 && YolBul.yolAdresleri(39.9, 32.8, 90, 39.8, 32.7).count == 3)
    sart("cizgi kodlama", YolBul.kodla([(38.5, -120.2), (40.7, -120.95), (43.252, -126.453)]) == "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    let tt = #"{"routes":[{"summary":{"lengthInMeters":3042,"travelTimeInSeconds":420,"trafficDelayInSeconds":90},"legs":[{"points":[{"latitude":39.9,"longitude":32.8},{"latitude":39.91,"longitude":32.81},{"latitude":39.92,"longitude":32.82}]}],"sections":[{"startPointIndex":0,"endPointIndex":2,"sectionType":"TRAVEL_MODE"},{"startPointIndex":1,"endPointIndex":2,"sectionType":"TRAFFIC","simpleCategory":"JAM","magnitudeOfDelay":3},{"startPointIndex":1,"endPointIndex":9,"sectionType":"TRAFFIC","magnitudeOfDelay":2}]}]}"#
    let to = YolBul.tomtomOku(Data(tt.utf8))
    sart("trafikli yol", to?["sn"] as? Double == 420 && to?["g"] as? Int == 90 && (to?["t"] as? [[Int]]) == [[1, 2, 3]] && YolBul.tomtomOku(Data("{}".utf8)) == nil)
    let td = #"{"routes":[{"summary":{"lengthInMeters":300,"travelTimeInSeconds":40},"legs":[{"points":[{"latitude":39.9,"longitude":32.8},{"latitude":39.91,"longitude":32.81},{"latitude":39.92,"longitude":32.82}]}],"guidance":{"instructions":[{"pointIndex":0,"maneuver":"DEPART","street":"A"},{"pointIndex":1,"maneuver":"TURN_LEFT","street":"Mevlana Bulvarı"},{"pointIndex":1,"maneuver":"ROUNDABOUT_CROSS","roundaboutExitNumber":2,"roadNumbers":["D200"]},{"pointIndex":9,"maneuver":"TURN_LEFT"},{"pointIndex":2,"maneuver":"ARRIVE_RIGHT"}]}}]}"#
    let d1 = YolBul.tomtomOku(Data(td.utf8))?["d"] as? [[Any]] ?? []
    sart("trafikli yolun dönüşleri", d1.count == 3 && d1[0][2] as? Int == -2 && d1[0][4] as? String == "Mevlana Bulvarı" && d1[0][0] as? Double == 39.91 && d1[1][2] as? Int == 5 && d1[1][3] as? Int == 2 && d1[1][4] as? String == "D200" && d1[2][2] as? Int == 6)
    let od = #"{"code":"Ok","routes":[{"geometry":"_p~iF~ps|U_ulLnnqC","distance":10,"duration":5,"legs":[{"steps":[{"name":"A","maneuver":{"type":"depart","modifier":"left","location":[32.8,39.9]}},{"name":"B","maneuver":{"type":"new name","modifier":"slight left","location":[32.81,39.9]}},{"name":"C","maneuver":{"type":"continue","modifier":"straight","location":[32.81,39.9]}},{"name":"D Caddesi","maneuver":{"type":"end of road","modifier":"sharp right","location":[32.82,39.91]}},{"name":"E","maneuver":{"type":"rotary","modifier":"right","exit":3,"location":[32.83,39.91]}},{"name":"E","maneuver":{"type":"exit rotary","modifier":"right","location":[32.83,39.91]}},{"name":"E","maneuver":{"type":"arrive","location":[32.84,39.92]}}]}]}]}"#
    let d2 = YolBul.yolOku(Data(od.utf8))?["d"] as? [[Any]] ?? []
    sart("ücretsiz yolun dönüşleri", d2.count == 3 && d2[0][2] as? Int == 3 && d2[0][4] as? String == "D Caddesi" && d2[0][1] as? Double == 32.82 && d2[1][2] as? Int == 5 && d2[1][3] as? Int == 3 && d2[2][2] as? Int == 6)
    sart("dönüşler gönderilebilir", JSONSerialization.isValidJSONObject(["d": d1 + d2]))
    guard CommandLine.arguments.contains("canli") else { return }
    for (a, o) in [("arama", ["no": 1, "ara": "aşti", "lat": 39.93, "lon": 32.82]), ("olmayan", ["no": 2, "ara": "qqzzxxyy"]), ("yol", ["no": 3, "lat": 39.933, "lon": 32.825, "yon": 60, "hlat": 39.922, "hlon": 32.8511]),
                   ("yolsuz", ["no": 4, "lat": 39.933, "lon": 32.825, "hlat": 35.2, "hlon": 33.4])] as [(String, [String: Any])] {
        var c: [String: Any]?
        YolBul.ortak.yap(o) { c = $0 }
        let son = Date().addingTimeInterval(45)
        while c == nil && Date() < son { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        print("CANLI \(a): \(String(describing: c).prefix(700))")
    }
}
