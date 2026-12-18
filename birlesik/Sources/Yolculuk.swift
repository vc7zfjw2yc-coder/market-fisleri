import UIKit
import CoreLocation
import UserNotifications

/// CarPlay/Bluetooth bağlanınca (Kısayollar otomasyonu araclarim://basla açar) GPS ile gidilen mesafeyi toplar.
final class Yolculuk: NSObject, CLLocationManagerDelegate {
    static let ortak = Yolculuk()
    private let yon = CLLocationManager()
    private let ud = UserDefaults.standard
    private var son: CLLocation?
    var bildir: (() -> Void)?
    var bitti: (() -> Void)?
    private var tek: (([String: Any]) -> Void)?

    var aktif: Bool { ud.bool(forKey: "trip_aktif") }
    var toplam: Double { ud.double(forKey: "trip_toplam") }   // metre, hiç sıfırlanmaz
    var yolc: Double { ud.double(forKey: "trip_yolc") }       // bu yolculuk, metre
    var basla: Double { ud.double(forKey: "trip_basla") }

    override init() {
        super.init()
        yon.delegate = self
        yon.desiredAccuracy = kCLLocationAccuracyBest
        yon.distanceFilter = 15
        yon.activityType = .automotiveNavigation
        yon.pausesLocationUpdatesAutomatically = false
        if aktif { surdur() }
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
        surdur()
        haber("🚗 Yolculuk başladı", "GPS ile mesafe sayılıyor.")
        bildir?()
    }

    func bitir() {
        guard aktif else { bildir?(); return }
        ud.set(false, forKey: "trip_aktif")
        yon.stopUpdatingLocation()
        yon.allowsBackgroundLocationUpdates = false
        son = nil
        let km = yolc / 1000
        haber("🏁 Yolculuk bitti", String(format: "Bu yolculuk %.1f km", km).replacingOccurrences(of: ".", with: ","))
        bildir?()
        bitti?()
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
        }
        bildir?()
    }

    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if let cb = tek { tek = nil; cb(["hata": true]) }
    }

    private func haber(_ baslik: String, _ metin: String) {
        let c = UNMutableNotificationContent()
        c.title = baslik; c.body = metin
        let r = UNNotificationRequest(identifier: "trip-" + UUID().uuidString, content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false))
        UNUserNotificationCenter.current().add(r, withCompletionHandler: nil)
    }
}
