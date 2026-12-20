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
    private var sonRota: CLLocation?
    private var sonBildirim: Double = 0   // canlı km bildiriminin son güncellendiği mesafe (m)
    var bildir: (() -> Void)?
    var parkHazir: (() -> Void)?
    private var tek: (([String: Any]) -> Void)?

    var parkBekleyen: [String: Any]? { ud.dictionary(forKey: "park_bekleyen") }
    func parkTemizle() { ud.removeObject(forKey: "park_bekleyen") }

    var aktif: Bool { ud.bool(forKey: "trip_aktif") }
    var toplam: Double { ud.double(forKey: "trip_toplam") }   // metre, hiç sıfırlanmaz
    var yolc: Double { ud.double(forKey: "trip_yolc") }       // bu yolculuk, metre
    var carpan: Double { let v = ud.double(forKey: "trip_carpan"); return v > 0.5 && v < 2 ? v : 1 }   // gösterge düzeltme oranı
    var basla: Double { ud.double(forKey: "trip_basla") }

    /// Biten yolculuklar: [{b: başlangıç sn, s: bitiş sn, m: metre}]
    var gecmis: [[String: Double]] { (ud.array(forKey: "trip_gecmis") as? [[String: Double]]) ?? [] }

    var rotalar: [String: [Double]] { (ud.dictionary(forKey: "trip_rotalar") as? [String: [Double]]) ?? [:] }
    func rotaBul(_ b: Double) -> [Double]? { rotalar[String(Int(b))] }

    private func kaydet() {
        guard yolc >= 100 else { return }   // 100 m'den kısa yolculukları kaydetme
        var g = gecmis
        g.append(["b": basla, "s": Date().timeIntervalSince1970, "m": yolc])
        if g.count > 300 { g.removeFirst(g.count - 300) }
        ud.set(g, forKey: "trip_gecmis")
        var rr = rotalar
        rr[String(Int(basla))] = rota
        let anahtar = Set(g.map { String(Int($0["b"] ?? 0)) })
        ud.set(rr.filter { anahtar.contains($0.key) }, forKey: "trip_rotalar")
        ud.removeObject(forKey: "trip_rota_aktif")
    }

    func sil(_ b: Double) {
        ud.set(gecmis.filter { abs(($0["b"] ?? 0) - b) > 0.5 }, forKey: "trip_gecmis")
        var rr = rotalar
        rr.removeValue(forKey: String(Int(b)))
        ud.set(rr, forKey: "trip_rotalar")
        bildir?()
    }

    override init() {
        super.init()
        yon.delegate = self
        yon.desiredAccuracy = kCLLocationAccuracyBest
        yon.distanceFilter = 15
        yon.activityType = .automotiveNavigation
        yon.pausesLocationUpdatesAutomatically = false
        if aktif { rota = (ud.array(forKey: "trip_rota_aktif") as? [Double]) ?? []; surdur() }
    }

    private func surdur() {
        yon.requestAlwaysAuthorization()
        yon.allowsBackgroundLocationUpdates = true
        yon.showsBackgroundLocationIndicator = true
        yon.startUpdatingLocation()
    }

    func baslat() {
        if aktif { bildir?(); return }
        ud.set(true, forKey: "trip_aktif")
        ud.set(0.0, forKey: "trip_yolc")
        ud.set(Date().timeIntervalSince1970, forKey: "trip_basla")
        son = nil
        sonBildirim = 0
        rota = []
        sonRota = nil
        ud.removeObject(forKey: "trip_rota_aktif")
        surdur()
        canli()
        bildir?()
    }

    func bitir() {
        guard aktif else { bildir?(); return }
        ud.set(false, forKey: "trip_aktif")
        son = nil
        kaydet()
        let km = yolc * carpan / 1000
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["trip-canli"])
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["trip-canli"])
        haber("🏁 Yolculuk bitti", String(format: "Bu yolculuk %.1f km", km).replacingOccurrences(of: ".", with: ","))
        bildir?()
        // Park yerini al (konum açık kalır, alınınca kapanır); uygulama kapalıysa sonraki açılışta JS'e iletilir
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg) }
        konumAl { [weak self] d in
            guard let self = self else { return }
            self.yon.stopUpdatingLocation()
            self.yon.allowsBackgroundLocationUpdates = false
            if d["hata"] == nil {
                var x = d
                x["t"] = Date().timeIntervalSince1970
                self.ud.set(x, forKey: "park_bekleyen")
                self.parkHazir?()
            }
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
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

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        if let cb = tek, let l = locs.last { tek = nil; adres(l, cb) }
        guard aktif else { return }
        for l in locs where l.horizontalAccuracy >= 0 && l.horizontalAccuracy <= 50 {
            if let s = son {
                let d = l.distance(from: s)
                let dt = l.timestamp.timeIntervalSince(s.timestamp)
                if dt > 0 && d > 0 && d / dt < 70 {   // saniyede 70 m (252 km/s) üstü sıçramaları at
                    ud.set(ud.double(forKey: "trip_toplam") + d, forKey: "trip_toplam")
                    ud.set(ud.double(forKey: "trip_yolc") + d, forKey: "trip_yolc")
                }
            }
            son = l
            if sonRota == nil || l.distance(from: sonRota!) >= 30 {
                rota += [l.coordinate.latitude, l.coordinate.longitude]
                sonRota = l
                if rota.count > 6000 {
                    var y: [Double] = []
                    for i in stride(from: 0, to: rota.count - 1, by: 4) { y += [rota[i], rota[i + 1]] }
                    rota = y
                }
                ud.set(rota, forKey: "trip_rota_aktif")
            }
        }
        if yolc - sonBildirim >= 200 { canli() }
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
