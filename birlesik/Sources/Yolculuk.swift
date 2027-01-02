import UIKit
import CoreLocation
import UserNotifications

/// CarPlay/Bluetooth bağlanınca (Kısayollar otomasyonu araclarim://basla açar) GPS ile gidilen mesafeyi toplar.
final class Yolculuk: NSObject, CLLocationManagerDelegate {
    static let ortak = Yolculuk()
    private let yon = CLLocationManager()
    private let ud = UserDefaults.standard
    private var son: CLLocation?
    private var rota: [Double] = []         // lat, lon, lat, lon ... (30 m aralıklı)
    private var rotaT: [Double] = []        // her rota noktasının zamanı (epoch sn)
    private var sonRota: CLLocation?
    private var sonBildirim: Double = 0   // canlı km bildiriminin son güncellendiği mesafe (m)
    var bildir: (() -> Void)?
    var parkHazir: (() -> Void)?
    private var tek: (([String: Any]) -> Void)?
    private let bekle: Double = 1            // eski sürümden kalan, bitmeyi bekleyen yolculuk için (sn)
    private var yarimBitis: (() -> Void)?     // park yeri aranırken yeni yolculuk başlarsa öncekini hemen kaydeder
    private var zamanlayici: Timer?
    private var parkAday: [String: Any]?      // bağlantı koptuğu andaki konum (park yeri adayı)

    var bitisBekliyor: Bool { ud.double(forKey: "trip_bitis_iste") > 0 }

    var parkBekleyen: [String: Any]? { ud.dictionary(forKey: "park_bekleyen") }
    func parkTemizle() { ud.removeObject(forKey: "park_bekleyen") }

    var aktif: Bool { ud.bool(forKey: "trip_aktif") }
    var toplam: Double { ud.double(forKey: "trip_toplam") }   // metre, hiç sıfırlanmaz
    var yolc: Double { ud.double(forKey: "trip_yolc") }       // bu yolculuk, metre
    var carpan: Double { let v = ud.double(forKey: "trip_carpan"); return v > 0.5 && v < 2 ? v : 1 }   // gösterge düzeltme oranı
    var basla: Double { ud.double(forKey: "trip_basla") }

    /// Biten yolculuklar: [{b: başlangıç sn, s: bitiş sn, m: metre}]
    var gecmis: [[String: Double]] { (ud.array(forKey: "trip_gecmis") as? [[String: Double]]) ?? [] }

    static let enCok = 2000                    // saklanan yolculuk sayısı
    private let depo = RotaDepo()
    /// Taşınamamış eski kayıt varsa oradan okur
    private func eski(_ ad: String, _ b: Double) -> [Double]? { (ud.dictionary(forKey: ad) as? [String: [Double]])?[String(Int(b))] }
    func rotaBul(_ b: Double) -> [Double]? { depo.oku(Int(b))?.p ?? eski("trip_rotalar", b) }
    func zamanBul(_ b: Double) -> [Double]? { depo.oku(Int(b))?.t ?? eski("trip_rotazaman", b) }

    private func kaydet(bitis: Double) {
        guard yolc >= 100 else { return }   // 100 m'den kısa yolculukları kaydetme
        var g = gecmis
        g.append(["b": basla, "s": bitis, "m": yolc])
        if g.count > Self.enCok {
            for x in g.prefix(g.count - Self.enCok) { depo.sil(Int(x["b"] ?? 0)) }
            g.removeFirst(g.count - Self.enCok)
        }
        ud.set(g, forKey: "trip_gecmis")
        depo.yaz(Int(basla), rota, rotaT)
        DispatchQueue.main.async { YerAdi.ortak.doldur() }
        kadranaVer()
        ud.removeObject(forKey: "trip_rota_aktif")
        ud.removeObject(forKey: "trip_rota_t_aktif")
    }

    /// Son yolculuğun yolu, km'si ve süresi Kadran Atölyesi'nin "Son yolculuk" kadranına geçer. Yarım km'den kısa yol geçmez
    func kadranaVer() {
        guard let g = gecmis.last(where: { ($0["m"] ?? 0) * carpan >= 500 }), let b = g["b"], let s = g["s"], let m = g["m"],
              let p = rotaBul(b), p.count >= 4 else { return }
        let n: [(Double, Double)] = stride(from: 0, to: p.count - 1, by: 2).map { (p[$0], p[$0 + 1]) }
        var y = RotaKopru.Yol()
        y.basla = RotaKopru.dakikaNo(b); y.dakika = max(1, Int(((s - b) / 60).rounded())); y.km10 = Int((m * carpan / 100).rounded())
        y.ilk = n[0]; y.son = n[n.count - 1]; y.nokta = RotaKopru.cizgi(n)
        if y.nokta.count > 1 { RotaKopru.yaz(y) }
    }

    func sil(_ b: Double) {
        ud.set(gecmis.filter { abs(($0["b"] ?? 0) - b) > 0.5 }, forKey: "trip_gecmis")
        depo.sil(Int(b))
        for ad in ["trip_rotalar", "trip_rotazaman"] {
            guard var e = ud.dictionary(forKey: ad) else { continue }
            e.removeValue(forKey: String(Int(b)))
            ud.set(e, forKey: ad)
        }
        bildir?()
    }

    override init() {
        super.init()
        depo.tasi(ud)
        yon.delegate = self
        yon.desiredAccuracy = kCLLocationAccuracyBest
        yon.distanceFilter = 15
        yon.activityType = .automotiveNavigation
        yon.pausesLocationUpdatesAutomatically = false
        // telefon yeniden başlayınca da Kadran Atölyesi bulsun
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.kadranaVer() }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.kadranaVer() }
        if aktif { rota = (ud.array(forKey: "trip_rota_aktif") as? [Double]) ?? []; rotaT = (ud.array(forKey: "trip_rota_t_aktif") as? [Double]) ?? []
            // surdur() Pano üzerinden yeniden Yolculuk.ortak'a bakıyor: burada hemen çağrılırsa uygulama açılışta kilitlenip kapanıyordu
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.aktif else { return }
                self.surdur()
                if self.bitisBekliyor { self.planla() }
            }
        }
    }

    private var aracSaat: Timer?

    /// Araç dururken konum değişmez; harita ve km yine de gelsin diye araçla düzenli konuş (aralığı AracEs belirler)
    private func aracSaatKur() {
        aracSaat?.invalidate()
        let kuruldu = Date()          // açılışta araca cevap verecek kadar süre tanı
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] t in
            guard let self = self, self.aktif else { t.invalidate(); return }
            if Date().timeIntervalSince(kuruldu) > 60, self.unutuldu { self.bitir(); return }
            AracEs.ortak.gonder()
        }
        RunLoop.main.add(t, forMode: .common)
        aracSaat = t
    }

    /// Bitişi kaçırılmış yolculuk: araba yarım saattir gitmiyor ve Araç Ekranı da cevap vermiyor. Konum boşuna açık kalmasın;
    /// bitir() yolculuğu arabanın durduğu an ve yerde bitmiş sayar.
    private var unutuldu: Bool {
        let t = (ud.dictionary(forKey: "trip_durak") as? [String: Double])?["t"] ?? basla
        return t > 0 && Date().timeIntervalSince1970 - t > 1800 && !AracEs.ortak.aracYakin
    }

    private func surdur() {
        Pano.ortak.baglantiAyarla()
        aracSaatKur()
        yon.requestAlwaysAuthorization()
        yon.allowsBackgroundLocationUpdates = true
        yon.showsBackgroundLocationIndicator = true
        yon.startUpdatingLocation()
    }

    func baslat() {
        if aktif {
            if bitisBekliyor { bitisIptal(); canli() }   // bağlantı geri geldi: aynı yolculuk devam
            bildir?()
            return
        }
        yarimBitis?()
        ud.removeObject(forKey: "trip_durak")
        ud.set(false, forKey: "trip_suruste")
        ud.set(0.0, forKey: "trip_hizli")
        ud.set(0.0, forKey: "trip_hizli_t")
        parkAday = nil
        ud.set(true, forKey: "trip_aktif")
        ud.set(0.0, forKey: "trip_yolc")
        ud.set(Date().timeIntervalSince1970, forKey: "trip_basla")
        son = nil
        sonKonum = nil
        sonBildirim = 0
        rota = []
        rotaT = []
        sonRota = nil
        ud.removeObject(forKey: "trip_rota_aktif")
        ud.removeObject(forKey: "trip_rota_t_aktif")
        surdur()
        canli()
        bildir?()
    }

    /// CarPlay bağlantısı koptu: yolculuk beklemeden biter
    func bitirIste() { bitir() }

    private func planla() {
        zamanlayici?.invalidate()
        let t = ud.double(forKey: "trip_bitis_iste")
        let kalan = max(1, t + bekle - Date().timeIntervalSince1970)
        zamanlayici = Timer.scheduledTimer(withTimeInterval: kalan, repeats: false) { [weak self] _ in self?.bitisKontrol() }
    }

    private func bitisIptal() {
        ud.removeObject(forKey: "trip_bitis_iste")
        ud.removeObject(forKey: "trip_bitis_yolc")
        zamanlayici?.invalidate()
        zamanlayici = nil
    }

    /// Bekleme süresi dolduysa yolculuğu bitirir (yürüyüş mesafesi sayılmaz)
    func bitisKontrol() {
        let t = ud.double(forKey: "trip_bitis_iste")
        guard aktif, t > 0, Date().timeIntervalSince1970 - t >= bekle - 1 else { return }
        let eski = yolc
        let y = min(eski, max(ud.double(forKey: "trip_bitis_yolc"), ud.double(forKey: "trip_hizli")))
        ud.set(y, forKey: "trip_yolc")
        ud.set(max(0, toplam - (eski - y)), forKey: "trip_toplam")
        bitir()
    }

    func bitir() {
        guard aktif else { bildir?(); return }
        // Araç ekranı bağlantıyı geç kesebilir: yolculuk, arabanın durduğu yerde ve anda bitmiş sayılır
        let durak = ud.dictionary(forKey: "trip_durak") as? [String: Double]
        var bitisT = bitisBekliyor ? max(ud.double(forKey: "trip_bitis_iste"), ud.double(forKey: "trip_hizli_t")) : Date().timeIntervalSince1970
        if let k = durak, let t = k["t"], let y = k["y"] {
            bitisT = t
            let fazla = yolc - y                 // durduktan sonra yürünen yol
            if fazla > 0 {
                ud.set(y, forKey: "trip_yolc")
                ud.set(max(0, toplam - fazla), forKey: "trip_toplam")
            }
            while let r = rotaT.last, r > t + 1, rotaT.count > 1, rota.count >= 4 { rotaT.removeLast(); rota.removeLast(2) }
        }
        bitisIptal()
        ud.set(false, forKey: "trip_aktif")
        let sonNokta = durak == nil ? son : nil
        son = nil
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        var bitti = false
        let tamamla: ([String: Any]?) -> Void = { [weak self] d in
            guard let self = self, !bitti else { return }
            bitti = true
            self.yarimBitis = nil
            self.yon.stopUpdatingLocation()
            self.yon.allowsBackgroundLocationUpdates = false
            if let d = d, let la = d["lat"] as? Double, let lo = d["lon"] as? Double {
                // son GPS noktası ile duruş yeri arasındaki boşluğu mesafeye ekle
                if let s = sonNokta {
                    let g = CLLocation(latitude: la, longitude: lo).distance(from: s)
                    if g > 20 && g < 1500 {
                        self.ud.set(self.yolc + g, forKey: "trip_yolc")
                        self.ud.set(self.toplam + g, forKey: "trip_toplam")
                        self.rota += [la, lo]
                        self.rotaT.append(bitisT)
                    }
                }
                var x = d
                x["t"] = bitisT
                self.ud.set(x, forKey: "park_bekleyen")
                ParkKopru.yaz(la, lo)   // Kadran Atölyesi'nin "Yön bul"u kendiliğinden alır
            }
            self.parkAday = nil
            self.kaydet(bitis: bitisT)
            AracEs.ortak.gonder(hemen: true)
            let km = self.yolc * self.carpan / 1000
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["trip-canli"])
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["trip-canli"])
            self.haber("🏁 Yolculuk bitti", String(format: "Bu yolculuk %.1f km", km).replacingOccurrences(of: ".", with: ","))
            self.bildir?()
            self.parkHazir?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { Pano.ortak.baglantiAyarla() }
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
        }
        yarimBitis = { tamamla(nil) }
        if let k = durak, let la = k["lat"], let lo = k["lon"] {
            adres(CLLocation(latitude: la, longitude: lo)) { d in tamamla(d) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { tamamla(["lat": la, "lon": lo, "adr": ""]) }
        } else if let d = parkAday {
            tamamla(d)
        } else {
            konumAl { d in tamamla(d["hata"] == nil ? d : nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 12) { tamamla(nil) }
        }
    }

    func url(_ u: URL) {
        guard u.scheme == "araclarim" else { return }
        let k = ((u.host ?? "") + u.path).lowercased()
        if k.contains("basla") { baslat() }
        else if k.contains("bitir") { bitir() }
    }

    /// Tek seferlik konum + adres (park yeri)
    func konumAl(_ cb: @escaping ([String: Any]) -> Void) {
        tek = cb
        yon.requestWhenInUseAuthorization()
        yon.requestLocation()
    }

    private func adres(_ l: CLLocation, _ cb: @escaping ([String: Any]) -> Void) {
        CLGeocoder().reverseGeocodeLocation(l) { pm, _ in
            let p = pm?.first
            let parca = [p?.thoroughfare, p?.subThoroughfare, p?.subLocality, p?.locality].compactMap { $0 }
            cb(["lat": l.coordinate.latitude, "lon": l.coordinate.longitude, "adr": parca.joined(separator: ", ")])
        }
    }

    /// Araç ekranının GPS'i yokken ona yollanan konum
    private(set) var sonKonum: CLLocation?
    private var sonHiz: (Double, Date) = (0, .distantPast)
    /// Araç ekranına bildirilen hız (km/sa); son konum eskiyse 0
    var anlikHiz: Double { Date().timeIntervalSince(sonHiz.1) < 10 ? sonHiz.0 : 0 }

    /// Arabanın durduğu yer: 9 km/sa üstündeki son nokta, sonra onu izleyen ilk yavaş nokta. Yürüyerek uzaklaşmak bunu değiştirmez.
    private func durakIsle(_ l: CLLocation) {
        sonHiz = (max(0, l.speed) * 3.6, l.timestamp)
        sonKonum = l
        let hizli = l.speed >= 2.5 && (l.speedAccuracy < 0 || l.speed > l.speedAccuracy)
        guard hizli || ud.bool(forKey: "trip_suruste") else { return }
        ud.set(hizli, forKey: "trip_suruste")
        ud.set(["lat": l.coordinate.latitude, "lon": l.coordinate.longitude,
                "t": l.timestamp.timeIntervalSince1970, "y": yolc], forKey: "trip_durak")
    }

    /// Araç gerçekten hareket ediyor mu? d: son sayılan noktaya uzaklık (m)
    private func gidiyor(_ l: CLLocation, _ d: Double) -> Bool {
        if l.speed < 0 { return d >= max(50, 3 * l.horizontalAccuracy) }          // GPS hız vermedi
        if l.speed >= 1.5 { return l.speedAccuracy < 0 || l.speed > l.speedAccuracy }   // 5 km/sa üstü
        return l.speed >= 0.6 && d >= 40 && l.horizontalAccuracy <= 20              // sıkışık trafikte sürünme
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        if let cb = tek, let l = locs.last { tek = nil; adres(l, cb) }
        guard aktif else { return }
        for l in locs where l.horizontalAccuracy >= 0 && l.horizontalAccuracy <= 50 {
            defer { durakIsle(l) }
            if let s = son {
                let d = l.distance(from: s)
                let dt = l.timestamp.timeIntervalSince(s.timestamp)
                if !gidiyor(l, d) {
                    // Duruyor: GPS'in gezinmesi sayılmaz, başlangıç noktası yerinde kalır (yalnızca daha isabetli bir okumayla düzelir)
                    if dt > 0 && d < 100 && l.horizontalAccuracy < s.horizontalAccuracy * 0.7 { son = l }
                    continue
                }
                if dt > 0 && d > 0 && d / dt < 70 {   // saniyede 70 m (252 km/s) üstü sıçramaları at
                    ud.set(ud.double(forKey: "trip_toplam") + d, forKey: "trip_toplam")
                    ud.set(ud.double(forKey: "trip_yolc") + d, forKey: "trip_yolc")
                    if l.speed >= 3 { ud.set(yolc, forKey: "trip_hizli"); ud.set(l.timestamp.timeIntervalSince1970, forKey: "trip_hizli_t") }
                }
            }
            son = l
            if sonRota == nil || l.distance(from: sonRota!) >= 30 {
                rota += [l.coordinate.latitude, l.coordinate.longitude]
                rotaT.append(l.timestamp.timeIntervalSince1970)
                sonRota = l
                if rota.count > 6000 {
                    var y: [Double] = []
                    for i in stride(from: 0, to: rota.count - 1, by: 4) { y += [rota[i], rota[i + 1]] }
                    rota = y
                    var yt: [Double] = []
                    for i in stride(from: 0, to: rotaT.count, by: 2) { yt.append(rotaT[i]) }
                    rotaT = yt
                }
                ud.set(rota, forKey: "trip_rota_aktif")
                ud.set(rotaT, forKey: "trip_rota_t_aktif")
            }
        }
        if yolc - sonBildirim >= 200 { canli() }
        AracEs.ortak.gonder()
        if bitisBekliyor { bitisKontrol() }
        bildir?()
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if let cb = tek { tek = nil; cb(["hata": true]) }
    }

    /// Tek bir bildirimi (sabit kimlik) yenileyerek anlık km gösterir; sessiz, ekranı yakmaz.
    private func canli() {
        sonBildirim = yolc
        let km = String(format: "%.1f", yolc * carpan / 1000).replacingOccurrences(of: ".", with: ",")
        let c = UNMutableNotificationContent()
        c.title = "🚗 Yolculuk: \(km) km"
        c.body = "GPS ile mesafe sayılıyor."
        c.interruptionLevel = .passive
        let r = UNNotificationRequest(identifier: "trip-canli", content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(r, withCompletionHandler: nil)
    }

    private func haber(_ baslik: String, _ metin: String) {
        let c = UNMutableNotificationContent()
        c.title = baslik; c.body = metin
        let r = UNNotificationRequest(identifier: "trip-" + UUID().uuidString, content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(r, withCompletionHandler: nil)
    }
}
