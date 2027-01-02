import Foundation
import Network
import CoreLocation
import UIKit

/// Arabadaki "Araç Ekranı" (Android) ile yerel ağdan eşleşme. İnternete çıkmaz.
/// Km, düzeltme oranı ve son yakıtları yollar; aracın saydığı güncel km'yi alır.
final class AracEs {
    static let ortak = AracEs()
    private let kapi = NWEndpoint.Port(rawValue: 47811)!
    private let ud = UserDefaults.standard
    private var mesgul = false
    private var sonDeneme = Date.distantPast
    private var kuyruk: [String] = []
    private var acik = 0
    private var bitti = false
    private var satir = Data()
    private var baglar: [NWConnection] = []
    private var gonderilenTot = 0.0
    private var tekDeneme = false          // önce yalnızca bilinen adres
    private var karoMesgul = false
    private var aracGpsYok = false         // araç ekranının GPS'i yoksa konumu sık yolla
    private var acele = false              // araçta "Nereye?" sonucu bekleniyor
    private var kacan = 0                  // bilinen adres üst üste kaç kez cevap vermedi
    private var sonBulunan = Date.distantPast
    /// Araç Ekranı son 10 dakikada cevap verdi: telefon hâlâ arabada
    var aracYakin: Bool { sonBulunan.timeIntervalSinceNow > -600 }
    private var sonTarama = Date.distantPast
    private var haritaIster = false        // araç harita istiyorsa daha sık konuş
    private lazy var karoOturum: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 12
        c.httpMaximumConnectionsPerHost = 2
        c.httpAdditionalHeaders = ["User-Agent": "Araclarim/1.0 (+https://github.com/vc7zfjw2yc-coder/market-fisleri)"]
        return URLSession(configuration: c)
    }()
    var geldi: (() -> Void)?
    /// Araçta kaydedilen yerler (JSON dizi); sayfa listesine ekler, sonra "yerler" ile geri gider
    var yerGeldi: ((String) -> Void)?
    func yerler(_ s: String) {
        guard s.count < 20000, let d = s.data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) is [Any], s != ud.string(forKey: "es_yerler") else { return }
        ud.set(s, forKey: "es_yerler")
        gonder(hemen: true)
    }

    /// Son bilinen depo durumu (JSON): {y: benzin %, dl, bl, lt, t}
    var depo: String? { ud.string(forKey: "es_depo") }
    /// Araçta biten yolculuklar (JSON): [başlangıç, bitiş, metre, süre, trafikte (-1: ölçülmedi)], saniye
    var gecmis: String? { ud.string(forKey: "es_gec") }
    /// Araçtan gelip sayfanın henüz işlemediği km (JSON)
    var gelen: String? { ud.string(forKey: "es_gelen") }
    func islendi(_ s: String) { if gelen == s { ud.removeObject(forKey: "es_gelen") } }

    private init() {
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.gonder(hemen: true)
        }
    }

    private var kimlik: String {
        if let k = ud.string(forKey: "es_kim") { return k }
        let k = UUID().uuidString
        ud.set(k, forKey: "es_kim")
        return k
    }

    /// Sayfadan gelen son durum: {km, tot, oran, el, yakit:[{tur,t,km}]}
    func kaydet(_ s: String) {
        guard let d = s.data(using: .utf8), (try? JSONSerialization.jsonObject(with: d)) is [String: Any] else { return }
        ud.set(s, forKey: "es_durum")
        gonder(hemen: true)
    }

    /// "no:base64png"; no 0 ise logo yok
    func logoKaydet(_ s: String) {
        guard let i = s.firstIndex(of: ":"), let no = Int(s[..<i]), s.count < 300_000 else { return }
        ud.set(no, forKey: "es_logo_no")
        ud.set(no == 0 ? "" : String(s[s.index(after: i)...]), forKey: "es_logo")
    }

    private var logoMesgul = false
    private func logoYolla(_ adres: String) {
        guard !logoMesgul, let l = ud.string(forKey: "es_logo"), !l.isEmpty,
              let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": kimlik, "logo": l, "logoNo": ud.integer(forKey: "es_logo_no")] as [String: Any]) else { return }
        logoMesgul = true
        konus(adres, v + Data([10])) { [weak self] _ in self?.logoMesgul = false }
    }

    private func durum() -> [String: Any]? {
        guard let d = ud.string(forKey: "es_durum")?.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    /// Ana iş parçacığından çağrılır. Yolculukta 15 saniyede bir, araç harita istiyorsa 5 saniyede bir.
    func gonder(hemen: Bool = false) {
        guard !mesgul, Date().timeIntervalSince(sonDeneme) > (Pano.ortak.izleniyor || Pano.ortak.acele ? 1.8 : aracGpsYok || acele ? 1.5 : hemen ? 2 : haritaIster ? 5 : 15), var o = durum() else { return }
        let tot = Yolculuk.ortak.toplam
        let km = (o["km"] as? NSNumber)?.doubleValue ?? 0
        let oran = (o["oran"] as? NSNumber)?.doubleValue ?? 1
        let ilk = (o["tot"] as? NSNumber)?.doubleValue ?? tot
        guard km > 0 else { return }
        o["km"] = km + max(0, tot - ilk) / 1000 * oran
        o["ham"] = tot / 1000
        o["tot"] = nil
        o["app"] = "araclarim"
        o["kim"] = kimlik
        o["vekil"] = Int(Vekil.kapi)
        o["saat"] = Int(Date().timeIntervalSince1970 * 1000)
        o["hiz"] = Yolculuk.ortak.anlikHiz
        if Yolculuk.ortak.aktif, let k = Yolculuk.ortak.sonKonum {   // dururken eski konum hâlâ geçerli, hız 0 gider
            o["lat"] = k.coordinate.latitude
            o["lon"] = k.coordinate.longitude
            o["hata"] = k.horizontalAccuracy
            if k.course >= 0 { o["yon"] = k.course }
        }
        if Trafik.ortak.acik { o["trafik"] = 1 }
        if let d = ud.string(forKey: "es_yerler")?.data(using: .utf8), let l = try? JSONSerialization.jsonObject(with: d) { o["yerler"] = l }
        o["yolIz"] = yolIzi()
        o["gecIz"] = ud.string(forKey: "es_gec_iz") ?? ""
        if Pano.ortak.iste { o["pano"] = 1 }
        if let k = Pano.ortak.siradaki { o["kmd"] = k }
        guard let v = try? JSONSerialization.data(withJSONObject: o) else { return }
        satir = v + Data([10])
        kuyruk = adresler()
        guard !kuyruk.isEmpty else { return }
        gonderilenTot = tot
        sonDeneme = Date()
        mesgul = true
        bitti = false
        acik = 0
        tekDeneme = kuyruk[0] == ud.string(forKey: "es_adres")
        if tekDeneme { sonraki() } else { sonTarama = sonDeneme; for _ in 0..<12 { sonraki() } }
    }

    private func sonraki() {
        guard !bitti else { return }
        guard !kuyruk.isEmpty else {
            if acik == 0 { mesgul = false; baglar = [] }
            return
        }
        let adres = kuyruk.removeFirst()
        acik += 1
        let p = NWParameters.tcp
        p.prohibitedInterfaceTypes = [.cellular]
        let b = NWConnection(host: NWEndpoint.Host(adres), port: kapi, using: p)
        baglar.append(b)
        var kapandi = false
        let kapat: () -> Void = { [weak self] in
            guard !kapandi else { return }
            kapandi = true
            b.stateUpdateHandler = nil
            b.cancel()
            guard let self = self else { return }
            self.baglar.removeAll { $0 === b }
            self.acik -= 1
            if self.bitti {
                if self.acik == 0 { self.mesgul = false }
            } else if self.tekDeneme {
                self.tekDeneme = false
                self.haritaIster = false
                self.aracGpsYok = false
                self.acele = false
                self.kacan += 1
                Pano.ortak.kapandi()
                // Bütün ağı aramak kablosuz CarPlay'in sesini kesebilir: araç bir iki kez cevap vermediyse yalnız bekle
                let ara = Date().timeIntervalSince(self.sonTarama)
                if (self.sonBulunan.timeIntervalSinceNow > -1800 && self.kacan < 4) || ara < 120 {
                    self.kuyruk = []
                    if self.acik == 0 { self.mesgul = false }
                } else {
                    self.sonTarama = Date()
                    for _ in 0..<12 { self.sonraki() }
                }
            } else {
                self.sonraki()
            }
        }
        b.stateUpdateHandler = { [weak self] st in
            guard let self = self else { return }
            switch st {
            case .ready:
                b.send(content: self.satir, completion: .contentProcessed { h in if h != nil { kapat() } })
                self.oku(b, Data(), adres, kapat)
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { kapat() }
            case .failed, .cancelled:
                kapat()
            default:
                break
            }
        }
        b.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + (tekDeneme ? 2 : 0.8)) { if b.state != .ready { kapat() } }
    }

    private func oku(_ b: NWConnection, _ once: Data, _ adres: String, _ kapat: @escaping () -> Void) {
        b.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, son, hata in
            guard let self = self else { return }
            let hepsi = once + (d ?? Data())
            if let i = hepsi.firstIndex(of: 10) {
                self.cevap(Data(hepsi[hepsi.startIndex..<i]), adres)
                kapat()
            } else if son || hata != nil || hepsi.count > 65536 {
                kapat()
            } else {
                self.oku(b, hepsi, adres, kapat)
            }
        }
    }

    private func cevap(_ d: Data, _ adres: String) {
        guard !bitti, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              o["app"] as? String == "aracekrani", let km = (o["km"] as? NSNumber)?.doubleValue, km > 0 else { return }
        bitti = true
        kuyruk = []
        ud.set(adres, forKey: "es_adres")
        kacan = 0
        sonBulunan = Date()
        aracGpsYok = (o["gps"] as? Bool) == false
        acele = o["acele"] as? Bool == true
        if var p = o["depo"] as? [String: Any] {      // kalan yakıt; benzin yüzdesi yalnızca OBD bağlıyken gelir
            if p["y"] != nil { p["t"] = Int(Date().timeIntervalSince1970 * 1000) } else if let e = depo?.data(using: .utf8), let s = (try? JSONSerialization.jsonObject(with: e)) as? [String: Any] { p["y"] = s["y"]; p["t"] = s["t"] }
            if let v = try? JSONSerialization.data(withJSONObject: p), let t = String(data: v, encoding: .utf8) { ud.set(t, forKey: "es_depo") }
        }
        if let l = o["gec"] as? [[Any]], let iz = o["gecIz"] as? String, let v = try? JSONSerialization.data(withJSONObject: l), let t = String(data: v, encoding: .utf8) {
            ud.set(t, forKey: "es_gec")
            ud.set(iz, forKey: "es_gec_iz")
        }
        if let y = o["yol"] as? [String: Any] {
            YolBul.ortak.yap(y) { [weak self] s in
                guard let self = self, let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": self.kimlik, "yolSonuc": s] as [String: Any]) else { return }
                self.konus(adres, v + Data([10])) { _ in }
            }
        }
        Vekil.ortak.hazirla()
        // Sayfa kapalıyken de doğru km'den devam et
        if var s = durum(), let eski = (s["km"] as? NSNumber)?.doubleValue, abs(km - eski) <= 1000 {
            s["km"] = km
            s["tot"] = gonderilenTot
            if let v = try? JSONSerialization.data(withJSONObject: s), let t = String(data: v, encoding: .utf8) { ud.set(t, forKey: "es_durum") }
        }
        let g: [String: Any] = ["km": km, "tot": gonderilenTot, "t": Int(Date().timeIntervalSince1970 * 1000)]
        if let v = try? JSONSerialization.data(withJSONObject: g), let t = String(data: v, encoding: .utf8) { ud.set(t, forKey: "es_gelen") }
        geldi?()
        if let l = o["yerYeni"] as? [[String: Any]], let v = try? JSONSerialization.data(withJSONObject: l), let t = String(data: v, encoding: .utf8) { yerGeldi?(t) }
        Pano.ortak.aractan(o)
        if o["logoIste"] as? Bool == true { logoYolla(adres) }
        if o["yolIste"] as? Bool == true { yolYolla(adres) }
        if Pano.ortak.simgeIste { simgeGetir(adres) }
        if let k = o["trafik"] as? [String], !k.isEmpty {
            Trafik.ortak.karolar(k) { [weak self] s in
                guard let self = self, let s = s, let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": self.kimlik, "trafikKaro": s] as [String: Any]) else { return }
                self.konus(adres, v + Data([10])) { _ in }
            }
        }
        if let k = o["karo"] as? [String] {
            haritaIster = true
            karoGetir(k, adres, 0)
        }
    }

    // MARK: Yolculukların başlangıç ve bitiş yeri: araçtaki Yolculuklarım ekranı da göstersin

    private static let yolSayi = 120
    /// Liste değişince değişir; araç elindekiyle farklıysa listeyi ister
    private func yolIzi() -> String {
        let g = Yolculuk.ortak.gecmis.suffix(Self.yolSayi), y = YerAdi.ortak.yerler
        let adli = g.filter { y[String(Int($0["b"] ?? 0))] != nil }.count
        return "\(g.count)_\(Int(g.last?["b"] ?? 0))_\(adli)_\(ud.string(forKey: "es_yerler")?.count ?? 0)"
    }

    private var yolMesgul = false
    private func yolYolla(_ adres: String) {
        guard !yolMesgul else { return }
        var kayitli: [(String, CLLocation)] = []
        if let d = ud.string(forKey: "es_yerler")?.data(using: .utf8), let l = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] {
            for x in l {
                if let ad = x["ad"] as? String, !ad.isEmpty, let la = (x["lat"] as? NSNumber)?.doubleValue, let lo = (x["lon"] as? NSNumber)?.doubleValue {
                    kayitli.append((ad, CLLocation(latitude: la, longitude: lo)))
                }
            }
        }
        // Kayıtlı bir yerin (Ev, İş) yakınındaysa onun adı, değilse semt ve sokak
        func ad(_ la: Double, _ lo: Double, _ semt: String, _ sokak: String) -> [String] {
            let k = CLLocation(latitude: la, longitude: lo)
            let y = kayitli.map { ($0.0, $0.1.distance(from: k)) }.min { $0.1 < $1.1 }
            if let y = y, y.1 < 150 { return [y.0, ""] }
            return [semt, sokak]
        }
        var l: [[Any]] = []
        for g in Yolculuk.ortak.gecmis.suffix(Self.yolSayi) {
            guard let b = g["b"], let s = g["s"], var a = YerAdi.ortak.yerler[String(Int(b))], a.count == 4 else { continue }
            if !kayitli.isEmpty, let p = Yolculuk.ortak.rotaBul(b), p.count >= 4 {
                a = ad(p[0], p[1], a[0], a[1]) + ad(p[p.count - 2], p[p.count - 1], a[2], a[3])
            }
            l.append([Int(b), Int(s), a[0], a[1], a[2], a[3]])
        }
        guard let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": kimlik, "yolYer": l, "yolIz": yolIzi()] as [String: Any]) else { return }
        yolMesgul = true
        konus(adres, v + Data([10])) { [weak self] _ in self?.yolMesgul = false }
    }

    private var simgeMesgul = false
    private func simgeGetir(_ adres: String) {
        guard !simgeMesgul, let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": kimlik, "simge": 1] as [String: Any]) else { return }
        simgeMesgul = true
        konus(adres, v + Data([10])) { [weak self] c in
            self?.simgeMesgul = false
            guard let c = c, let o = (try? JSONSerialization.jsonObject(with: c)) as? [String: Any], let l = o["simge"] as? [String] else { return }
            Pano.ortak.simgeler(l)
        }
    }

    /// Panelden değiştirilen oran: o ana kadarki km olduğu gibi kalır, yeni oran sonrasına uygulanır
    func oranDegistir(_ v: Double) {
        ud.set(v, forKey: "oran_bekleyen")
        guard var o = durum(), let km = (o["km"] as? NSNumber)?.doubleValue else { return }
        let tot = Yolculuk.ortak.toplam, ilk = (o["tot"] as? NSNumber)?.doubleValue ?? tot, eski = (o["oran"] as? NSNumber)?.doubleValue ?? 1
        o["km"] = km + max(0, tot - ilk) / 1000 * eski
        o["tot"] = tot
        o["oran"] = v
        if let d = try? JSONSerialization.data(withJSONObject: o), let t = String(data: d, encoding: .utf8) { ud.set(t, forKey: "es_durum") }
        gonder(hemen: true)
    }

    /// iPhone'daki panelin haritası için karolar
    func panelKaro(_ l: [String], _ cb: @escaping (String, String) -> Void) {
        for ad in l.prefix(24) where ad.range(of: "^[0-9]{1,6}_[0-9]{1,6}$", options: .regularExpression) != nil {
            let p = ad.split(separator: "_")
            guard let u = URL(string: "https://tile.openstreetmap.org/17/\(p[0])/\(p[1]).png") else { continue }
            karoOturum.dataTask(with: u) { d, r, _ in
                guard let d = d, (r as? HTTPURLResponse)?.statusCode == 200, d.count < 200_000 else { return }
                DispatchQueue.main.async { cb(ad, d.base64EncodedString()) }
            }.resume()
        }
    }

    // MARK: Canlı harita: aracın eksik karolarını telefonun internetiyle indirip yollar

    private func karoGetir(_ istenen: [String], _ adres: String, _ tur: Int) {
        let l = istenen.filter { $0.range(of: "^[0-9]{1,6}_[0-9]{1,6}$", options: .regularExpression) != nil }.prefix(12)
        guard !karoMesgul, !l.isEmpty, tur < 6 else { return }
        karoMesgul = true
        var gelenler: [String: String] = [:]
        let grup = DispatchGroup()
        for ad in l {
            let p = ad.split(separator: "_")
            guard let u = URL(string: "https://tile.openstreetmap.org/17/\(p[0])/\(p[1]).png") else { continue }
            grup.enter()
            karoOturum.dataTask(with: u) { d, r, _ in
                DispatchQueue.main.async {
                    if let d = d, (r as? HTTPURLResponse)?.statusCode == 200, d.count < 200_000 { gelenler[ad] = d.base64EncodedString() }
                    grup.leave()
                }
            }.resume()
        }
        grup.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            guard !gelenler.isEmpty,
                  let v = try? JSONSerialization.data(withJSONObject: ["app": "araclarim", "kim": self.kimlik, "karolar": gelenler] as [String: Any]) else {
                self.karoMesgul = false
                return
            }
            self.konus(adres, v + Data([10])) { cevap in
                self.karoMesgul = false
                guard let c = cevap, let o = (try? JSONSerialization.jsonObject(with: c)) as? [String: Any],
                      let k = o["karo"] as? [String] else { return }
                self.karoGetir(k, adres, tur + 1)
            }
        }
    }

    /// Bir satır yollar, bir satır cevap alır
    private func konus(_ adres: String, _ v: Data, _ bitince: @escaping (Data?) -> Void) {
        let p = NWParameters.tcp
        p.prohibitedInterfaceTypes = [.cellular]
        let b = NWConnection(host: NWEndpoint.Host(adres), port: kapi, using: p)
        var bittiMi = false
        let son: (Data?) -> Void = { d in
            guard !bittiMi else { return }
            bittiMi = true
            b.stateUpdateHandler = nil
            b.cancel()
            bitince(d)
        }
        func topla(_ once: Data) {
            b.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, kapandi, hata in
                let hepsi = once + (d ?? Data())
                if let i = hepsi.firstIndex(of: 10) {
                    son(Data(hepsi[hepsi.startIndex..<i]))
                } else if kapandi || hata != nil || hepsi.count > 300_000 {
                    son(nil)
                } else {
                    topla(hepsi)
                }
            }
        }
        b.stateUpdateHandler = { st in
            switch st {
            case .ready:
                b.send(content: v, completion: .contentProcessed { h in if h != nil { son(nil) } })
                topla(Data())
            case .failed, .cancelled:
                son(nil)
            default:
                break
            }
        }
        b.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { son(nil) }
    }

    /// Önce son bulunan adres, sonra Wi-Fi / kişisel erişim noktası ağındaki cihazlar
    private func adresler() -> [String] {
        var l: [String] = []
        if let s = ud.string(forKey: "es_adres") { l.append(s) }
        var ilk: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ilk) == 0 else { return [] }
        defer { freeifaddrs(ilk) }
        var yerel = false
        var p = ilk
        while let a = p {
            p = a.pointee.ifa_next
            guard let sa = a.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET), let ma = a.pointee.ifa_netmask else { continue }
            let ad = String(cString: a.pointee.ifa_name)
            guard ad.hasPrefix("en") || ad.hasPrefix("bridge") else { continue }
            let ip = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            var mask = ma.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            guard ip >> 16 != 0xA9FE else { continue }
            yerel = true
            mask |= 0xFFFFFF00
            let ag = ip & mask
            let son = ag | ~mask
            var h = ag + 1
            while h < son {
                if h != ip {
                    let s = "\(h >> 24).\((h >> 16) & 255).\((h >> 8) & 255).\(h & 255)"
                    if !l.contains(s) { l.append(s) }
                }
                h += 1
            }
        }
        return yerel ? l : []
    }
}
