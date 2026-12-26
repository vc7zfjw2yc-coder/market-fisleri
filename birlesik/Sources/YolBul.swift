import Foundation

/// Araç Ekranı'ndaki "Nereye?" için yer arar ve yolu hesaplatır. Veri OpenStreetMap'ten:
/// arama Photon (olmazsa Nominatim), yol OSRM (olmazsa yedeği). Araçtan istek gelmedikçe internete çıkmaz.
final class YolBul {
    static let ortak = YolBul()
    private var mesgul = false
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
            yol(Self.yolAdresleri(la, lo, sayi("yon"), hla, hlo), nil, bitti)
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

    private func ara(_ m: String, _ la: Double?, _ lo: Double?, _ cb: @escaping ([[String: Any]]?) -> Void) {
        al(Self.photonAdresi(m, la, lo)) { d in
            let l = d.flatMap(Self.photonOku)
            if let l = l, !l.isEmpty { cb(l); return }
            self.al(Self.nominatimAdresi(m, la, lo)) { d2 in cb(d2.flatMap(Self.nominatimOku) ?? l) }
        }
    }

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
        let q = "?overview=full&geometries=polyline&steps=false"
        var l: [String] = []
        if let y = yon, y >= 0, y <= 360 { l.append(a[0] + n + q + "&bearings=\(Int(y) % 360),60%3B") }
        l += a.map { $0 + n + q }
        return l.compactMap { URL(string: $0) }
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
        return ["p": p, "m": m, "sn": sn]
    }
}
