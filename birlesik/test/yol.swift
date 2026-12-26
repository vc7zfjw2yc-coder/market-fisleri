import Foundation

func yolSina() {
    let ph = #"{"features":[{"properties":{"name":"AŞTİ","street":"Mevlana Bulvarı","district":"Emek","city":"Çankaya","state":"Ankara","osm_value":"bus_stop"},"geometry":{"coordinates":[32.8142,39.9185]}},{"properties":{"name":"AŞTİ","street":"AŞTİ Alt Geçidi","city":"Ankara","state":"Ankara","osm_value":"station"},"geometry":{"coordinates":[32.8143741,39.9182467]}},{"properties":{"name":"Yeni Yol","osm_value":"proposed"},"geometry":{"coordinates":[32,39]}},{"properties":{"street":"Örnek Sokak","housenumber":"5","city":"Mamak"},"geometry":{"coordinates":[32.9,39.9]}}]}"#
    let l = YolBul.photonOku(Data(ph.utf8))!
    sart("arama: durak sona, kopya atılır", l.count == 2 && l[0]["ad"] as? String == "AŞTİ" && l[0]["alt"] as? String == "AŞTİ Alt Geçidi, Ankara" && l[1]["ad"] as? String == "Örnek Sokak No 5")
    let nm = #"[{"lat":"39.93","lon":"32.91","name":"Mamak Belediyesi","display_name":"Mamak Belediyesi, Mamak Caddesi, Mamak, Ankara, İç Anadolu Bölgesi, 06260, Türkiye"}]"#
    let n = YolBul.nominatimOku(Data(nm.utf8))!
    sart("yedek arama", n.count == 1 && n[0]["alt"] as? String == "Mamak Caddesi, Mamak, Ankara")
    sart("yol yok", YolBul.yolOku(Data(#"{"code":"NoRoute"}"#.utf8))?["hata"] != nil && YolBul.yolOku(Data("x".utf8)) == nil)
    sart("adres", YolBul.yolAdresleri(39.9, 32.8, 370, 39.8, 32.7).count == 2 && YolBul.yolAdresleri(39.9, 32.8, 90, 39.8, 32.7).count == 3)
    sart("cizgi kodlama", YolBul.kodla([(38.5, -120.2), (40.7, -120.95), (43.252, -126.453)]) == "_p~iF~ps|U_ulLnnqC_mqNvxq`@")
    let tt = #"{"routes":[{"summary":{"lengthInMeters":3042,"travelTimeInSeconds":420,"trafficDelayInSeconds":90},"legs":[{"points":[{"latitude":39.9,"longitude":32.8},{"latitude":39.91,"longitude":32.81},{"latitude":39.92,"longitude":32.82}]}],"sections":[{"startPointIndex":0,"endPointIndex":2,"sectionType":"TRAVEL_MODE"},{"startPointIndex":1,"endPointIndex":2,"sectionType":"TRAFFIC","simpleCategory":"JAM","magnitudeOfDelay":3},{"startPointIndex":1,"endPointIndex":9,"sectionType":"TRAFFIC","magnitudeOfDelay":2}]}]}"#
    let to = YolBul.tomtomOku(Data(tt.utf8))
    sart("trafikli yol", to?["sn"] as? Double == 420 && to?["g"] as? Int == 90 && (to?["t"] as? [[Int]]) == [[1, 2, 3]] && YolBul.tomtomOku(Data("{}".utf8)) == nil)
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
