import Foundation

/// Araç Ekranı'ndaki "Nereye?" için yer arar ve yolu hesaplatır. Veri OpenStreetMap'ten:
/// arama Photon (olmazsa Nominatim), yol OSRM (olmazsa yedeği). Araçtan istek gelmedikçe internete çıkmaz.
final class YolBul {
    static let ortak = YolBul()
    private var mesgul = false
    /// TomTom anahtarı; varsa yol trafiğe göre hesaplanır
    var anahtar: () -> String? = { nil }
    private let oturum: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpAdditionalHeaders = ["User-Agent": "Araclarim/1.0 (+https://github.com/vc7zfjw2yc-coder/market-fisleri)", "Accept-Language": "tr"]
        return URLSession(configuration: c)
    }()

    /// istek: {no, lat?, lon?, ara} ya da {no, lat, lon, yon?, hlat, hlon}; cevap ana iş parçacığında, bir kez
    func yap(_ o: [String: Any], _ cb: @escaping ([String: Any]) -> Void) {
        guard !mesgul, let no = (o["no"] as? NSNumber)?.intValue else { return }
        mesgul = true
        let bitti: ([String: Any]) -> Void = { s in
            DispatchQueue.main.async {
                self.mesgul = false
                var s = s
                s["no"] = no
                cb(s)
            }
        }
        let sayi: (String) -> Double? = { (o[$0] as? NSNumber)?.doubleValue }
        if let m = o["ara"] as? String {
            ara(m, sayi("lat"), sayi("lon")) { l in
                bitti(l == nil ? ["arama": true, "hata": "iPhone internete çıkamadı."] : ["arama": true, "l": l!])
            }
        } else if let la = sayi("lat"), let lo = sayi("lon"), let hla = sayi("hlat"), let hlo = sayi("hlon") {
            let ucretsiz = { self.yol(Self.yolAdresleri(la, lo, sayi("yon"), hla, hlo), nil, bitti) }
            guard let k = anahtar() else { ucretsiz(); return }
            al(Self.tomtomAdresi(la, lo, sayi("yon"), hla, hlo, k)) { d in
                if let s = d.flatMap(Self.tomtomOku) { bitti(s) } else { ucretsiz() }
            }
        } else {
            mesgul = false
        }
    }

    private func al(_ u: URL, _ cb: @escaping (Data?) -> Void) {
        oturum.dataTask(with: u) { d, r, _ in
            // OSRM "yol yok" cevabını 400 ile verir, gövdesi yine okunur
            let k = (r as? HTTPURLResponse)?.statusCode ?? 0
            cb(k == 200 || k == 400 ? d : nil)
        }.resume()
    }

    // MARK: Arama

    func ara(_ m: String, _ la: Double?, _ lo: Double?, _ cb: @escaping ([[String: Any]]?) -> Void) {
        al(Self.photonAdresi(m, la, lo)) { d in
            let l = d.flatMap(Self.photonOku)
            if let l = l, !l.isEmpty, Self.sayiTutar(m, l) { cb(l); return }
            self.al(Self.nominatimAdresi(m, la, lo)) { d2 in
                let n = d2.flatMap(Self.nominatimOku)
                cb(n == nil && l == nil ? nil : Self.birlestir(n ?? [], l ?? []))
            }
        }
    }

    /// "645 Sokak" yazıldıysa sonuçlardan en az birinde 645 geçmeli
    static func sayiTutar(_ m: String, _ l: [[String: Any]]) -> Bool {
        let s = sayilar(m)
        return s.isEmpty || l.contains { x in !s.isDisjoint(with: sayilar((x["ad"] as? String ?? "") + " " + (x["alt"] as? String ?? ""))) }
    }
    private static func sayilar(_ s: String) -> Set<String> {
        Set(s.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { $0.count >= 2 })
    }
    static func birlestir(_ a: [[String: Any]], _ b: [[String: Any]]) -> [[String: Any]] { seyrelt(a + b) }

    static func adres(_ s: String, _ q: [(String, String)]) -> URL {
        var c = URLComponents(string: s)!
        c.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return c.url!
    }

    static func photonAdresi(_ m: String, _ la: Double?, _ lo: Double?) -> URL {
        var q = [("q", m), ("limit", "15"), ("bbox", "25.5,35.7,45,42.3")]
        if let la = la, let lo = lo { q += [("lat", String(la)), ("lon", String(lo))] }
        return adres("https://photon.komoot.io/api/", q)
    }

    static func nominatimAdresi(_ m: String, _ la: Double?, _ lo: Double?) -> URL {
        var q = [("q", m), ("format", "jsonv2"), ("limit", "8"), ("countrycodes", "tr"), ("accept-language", "tr")]
        if let la = la, let lo = lo { q.append(("viewbox", "\(lo - 0.5),\(la + 0.4),\(lo + 0.5),\(la - 0.4)")) }
        return adres("https://nominatim.openstreetmap.org/search", q)
    }

    static func photonOku(_ d: Data) -> [[String: Any]]? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let f = o["features"] as? [[String: Any]] else { return nil }
        let durak: Set<String> = ["bus_stop", "stop", "stop_position", "platform", "tram_stop", "subway_entrance"]
        var asil: [[String: Any]] = [], duraklar: [[String: Any]] = []
        for x in f {
            guard let p = x["properties"] as? [String: Any], let g = x["geometry"] as? [String: Any],
                  let k = g["coordinates"] as? [Double], k.count >= 2 else { continue }
            let tur = p["osm_value"] as? String ?? ""
            if tur == "proposed" || tur == "construction" { continue }
            let y: (String) -> String? = { (p[$0] as? String).flatMap { $0.isEmpty ? nil : $0 } }
            let sokak = [y("street"), y("housenumber").map { "No " + $0 }].compactMap { $0 }.joined(separator: " ")
            guard let ad = y("name") ?? (sokak.isEmpty ? nil : sokak) else { continue }
            let alt = tekil([sokak, y("district"), y("city"), y("state")], haric: ad)
            let s: [String: Any] = ["ad": ad, "alt": durak.contains(tur) ? "Durak · " + alt : alt, "lat": k[1], "lon": k[0]]
            if durak.contains(tur) { duraklar.append(s) } else { asil.append(s) }
        }
        return seyrelt(asil + duraklar)
    }

    static func nominatimOku(_ d: Data) -> [[String: Any]]? {
        guard let l = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] else { return nil }
        return seyrelt(l.compactMap { x in
            guard let la = (x["lat"] as? String).flatMap(Double.init), let lo = (x["lon"] as? String).flatMap(Double.init),
                  let tam = x["display_name"] as? String else { return nil }
            let p = tam.components(separatedBy: ", ").filter { !$0.hasSuffix(" Bölgesi") && $0 != "Türkiye" && Int($0) == nil }
            let adi = (x["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? p.first ?? tam
            return ["ad": adi, "alt": tekil(p.map { $0 }, haric: adi), "lat": la, "lon": lo]
        })
    }

    private static func tekil(_ l: [String?], haric: String) -> String {
        var r: [String] = []
        for s in l { if let s = s, !s.isEmpty, s != haric, !r.contains(s) { r.append(s) } }
        return r.prefix(4).joined(separator: ", ")
    }

    /// Aynı adın 200 metre içindeki kopyaları atılır, en çok 8 sonuç
    private static func seyrelt(_ l: [[String: Any]]) -> [[String: Any]] {
        var r: [[String: Any]] = []
        for x in l where r.count < 8 {
            let ayni = r.contains { y in
                guard (y["ad"] as? String) == (x["ad"] as? String), let a = y["lat"] as? Double, let b = y["lon"] as? Double,
                      let c = x["lat"] as? Double, let d = x["lon"] as? Double else { return false }
                return abs(a - c) < 0.002 && abs(b - d) < 0.0025
            }
            if !ayni { r.append(x) }
        }
        return r
    }

    // MARK: Yol

    /// Gidilen yön biliniyorsa önce ona uyan yol istenir ki hemen geri dönüş göstermesin
    static func yolAdresleri(_ la: Double, _ lo: Double, _ yon: Double?, _ hla: Double, _ hlo: Double) -> [URL] {
        let n = String(format: "%.6f,%.6f;%.6f,%.6f", lo, la, hlo, hla)
        let a = ["https://routing.openstreetmap.de/routed-car/route/v1/driving/", "https://router.project-osrm.org/route/v1/driving/"]
        let q = "?overview=full&geometries=polyline&steps=true"
        var l: [String] = []
        if let y = yon, y >= 0, y <= 360 { l.append(a[0] + n + q + "&bearings=\(Int(y) % 360),60%3B") }
        l += a.map { $0 + n + q }
        return l.compactMap { URL(string: $0) }
    }

    static func tomtomAdresi(_ la: Double, _ lo: Double, _ yon: Double?, _ hla: Double, _ hlo: Double, _ k: String) -> URL {
        var s = String(format: "https://api.tomtom.com/routing/1/calculateRoute/%.6f,%.6f:%.6f,%.6f/json", la, lo, hla, hlo) + "?key=\(k)&traffic=true&travelMode=car&routeType=fastest&sectionType=traffic&instructionsType=coded"
        if let y = yon, y >= 0, y <= 360 { s += "&vehicleHeading=\(Int(y) % 360)" }
        return URL(string: s)!
    }

    /// t: [başlangıç noktası, bitiş noktası, yoğunluk 1-4]; g: trafik gecikmesi (sn)
    static func tomtomOku(_ d: Data) -> [String: Any]? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let r = (o["routes"] as? [[String: Any]])?.first,
              let z = r["summary"] as? [String: Any], let m = (z["lengthInMeters"] as? NSNumber)?.doubleValue, let sn = (z["travelTimeInSeconds"] as? NSNumber)?.doubleValue,
              let bacak = r["legs"] as? [[String: Any]] else { return nil }
        var n: [(Double, Double)] = []
        for b in bacak {
            for p in b["points"] as? [[String: Any]] ?? [] {
                if let la = (p["latitude"] as? NSNumber)?.doubleValue, let lo = (p["longitude"] as? NSNumber)?.doubleValue { n.append((la, lo)) }
            }
        }
        guard n.count >= 2 else { return nil }
        var t: [[Int]] = []
        for s in r["sections"] as? [[String: Any]] ?? [] where (s["sectionType"] as? String)?.uppercased() == "TRAFFIC" {
            guard let a = (s["startPointIndex"] as? NSNumber)?.intValue, let b = (s["endPointIndex"] as? NSNumber)?.intValue, a >= 0, b > a, b < n.count else { continue }
            let kat = s["simpleCategory"] as? String ?? ""
            let y = kat == "ROAD_CLOSURE" ? 4 : (s["magnitudeOfDelay"] as? NSNumber)?.intValue ?? 0
            if y >= 1, y <= 4, t.count < 200 { t.append([a, b, y]) }
        }
        return ["p": kodla(n), "m": m, "sn": sn, "trafik": true, "g": (z["trafficDelayInSeconds"] as? NSNumber)?.intValue ?? 0, "t": t, "d": tomtomDonus(r["guidance"] as? [String: Any], n)]
    }

    /// Google çizgi biçimi, 5 basamak
    static func kodla(_ l: [(Double, Double)]) -> String {
        var s = "", a = 0, b = 0
        func ekle(_ f: Int) {
            var v = f < 0 ? ~(f << 1) : f << 1
            while v >= 32 { s.unicodeScalars.append(UnicodeScalar(UInt8((32 | (v & 31)) + 63))); v >>= 5 }
            s.unicodeScalars.append(UnicodeScalar(UInt8(v + 63)))
        }
        for (x, y) in l {
            let i = Int((x * 1e5).rounded()), j = Int((y * 1e5).rounded())
            ekle(i - a); ekle(j - b)
            a = i; b = j
        }
        return s
    }

    private func yol(_ l: [URL], _ son: String?, _ cb: @escaping ([String: Any]) -> Void) {
        guard let u = l.first else { cb(["hata": son ?? "Yol alınamadı"]); return }
        al(u) { d in
            guard let s = d.flatMap(Self.yolOku) else { self.yol(Array(l.dropFirst()), son, cb); return }
            if let h = s["hata"] as? String { self.yol(Array(l.dropFirst()), h, cb) } else { cb(s) }
        }
    }

    static func yolOku(_ d: Data) -> [String: Any]? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let k = o["code"] as? String else { return nil }
        guard k == "Ok", let r = (o["routes"] as? [[String: Any]])?.first, let p = r["geometry"] as? String,
              let m = (r["distance"] as? NSNumber)?.doubleValue, let sn = (r["duration"] as? NSNumber)?.doubleValue else { return ["hata": "Yol bulunamadı"] }
        return ["p": p, "m": m, "sn": sn, "d": osrmDonus(r["legs"] as? [[String: Any]] ?? [])]
    }

    // MARK: Dönüşler
    // [enlem, boylam, tür, kavşak çıkışı, girilecek yol]; tür: ±1 hafif, ±2 tam, ±3 keskin (artı sağ), 4 geri, 5 dönel kavşak, 6 varış

    static func tomtomDonus(_ g: [String: Any]?, _ n: [(Double, Double)]) -> [[Any]] {
        var r: [[Any]] = []
        for s in g?["instructions"] as? [[String: Any]] ?? [] where r.count < 400 {
            guard let i = (s["pointIndex"] as? NSNumber)?.intValue, i >= 0, i < n.count, let k = s["maneuver"] as? String else { continue }
            let tur: Int
            switch k {
            case "KEEP_RIGHT", "BEAR_RIGHT", "MOTORWAY_EXIT_RIGHT", "TAKE_EXIT": tur = 1
            case "KEEP_LEFT", "BEAR_LEFT", "MOTORWAY_EXIT_LEFT": tur = -1
            case "TURN_RIGHT": tur = 2
            case "TURN_LEFT": tur = -2
            case "SHARP_RIGHT": tur = 3
            case "SHARP_LEFT": tur = -3
            case "MAKE_UTURN", "TRY_MAKE_UTURN": tur = 4
            case "ARRIVE", "ARRIVE_LEFT", "ARRIVE_RIGHT": tur = 6
            case let x where x.hasPrefix("ROUNDABOUT_"): tur = 5
            default: continue
            }
            r.append([n[i].0, n[i].1, tur, tur == 5 ? (s["roundaboutExitNumber"] as? NSNumber)?.intValue ?? 0 : 0, yolAdi(s["street"], (s["roadNumbers"] as? [String])?.first)])
        }
        return r
    }

    static func osrmDonus(_ bacak: [[String: Any]]) -> [[Any]] {
        let yon = ["slight right": 1, "right": 2, "sharp right": 3, "slight left": -1, "left": -2, "sharp left": -3, "uturn": 4]
        var r: [[Any]] = []
        for s in bacak.flatMap({ $0["steps"] as? [[String: Any]] ?? [] }) where r.count < 400 {
            guard let m = s["maneuver"] as? [String: Any], let k = m["location"] as? [Double], k.count == 2, let t = m["type"] as? String else { continue }
            var tur = yon[m["modifier"] as? String ?? ""] ?? 0
            switch t {
            case "arrive": tur = 6
            case "roundabout", "rotary": tur = 5
            case "depart", "merge", "notification", "exit roundabout", "exit rotary": continue
            case "new name" where abs(tur) == 1: continue          // yol kıvrılıp ad değiştirmiş, dönüş yok
            default: if tur == 0 { continue }
            }
            r.append([k[1], k[0], tur, tur == 5 ? (m["exit"] as? NSNumber)?.intValue ?? 0 : 0, tur == 6 ? "" : yolAdi(s["name"], s["ref"] as? String)])
        }
        return r
    }

    private static func yolAdi(_ a: Any?, _ no: String?) -> String {
        let s = (a as? String) ?? ""
        return String((s.isEmpty ? no ?? "" : s).prefix(60))
    }
}
