import UIKit
import UserNotifications

/// Ücretsiz Apple ID imzasının (7 gün) bitiş zamanı: uygulamaya gömülü provizyon profilinden okunur.
enum Imza {
    static func bitis() -> Date? {
        guard let yol = Bundle.main.path(forResource: "embedded", ofType: "mobileprovision"),
              let veri = try? Data(contentsOf: URL(fileURLWithPath: yol)),
              let s = String(data: veri, encoding: .isoLatin1),
              let a = s.range(of: "<?xml"), let b = s.range(of: "</plist>") else { return nil }
        let xml = String(s[a.lowerBound..<b.upperBound])
        guard let xd = xml.data(using: .isoLatin1),
              let o = try? PropertyListSerialization.propertyList(from: xd, options: [], format: nil) as? [String: Any],
              let e = o["ExpirationDate"] as? Date else { return nil }
        return e
    }

    /// Bitişten 2 gün, 1 gün ve 3 saat önce bildirim kurar; JS'e bitiş zamanını (ms) döndürür.
    static func kur() -> Double {
        guard let e = bitis() else { return 0 }
        let m = UNUserNotificationCenter.current()
        m.getPendingNotificationRequests { bekleyen in
            m.removePendingNotificationRequests(withIdentifiers: bekleyen.map { $0.identifier }.filter { $0.hasPrefix("imza-") })
            m.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok else { return }
                let liste: [(TimeInterval, String)] = [
                    (-48 * 3600, "Uygulamanın süresi 2 gün sonra doluyor. Bilgisayarda Sideloadly ile yenile."),
                    (-24 * 3600, "Uygulamanın süresi yarın doluyor. Sideloadly ile yenile, yoksa açılmaz."),
                    (-3 * 3600, "Uygulamanın süresi 3 saat sonra doluyor!")]
                for (fark, metin) in liste {
                    let t = e.addingTimeInterval(fark)
                    if t <= Date() { continue }
                    let c = UNMutableNotificationContent()
                    c.title = "🔑 Araçlarım süresi"
                    c.body = metin
                    c.sound = .default
                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: t)
                    m.add(UNNotificationRequest(identifier: "imza-\(Int(fark))", content: c,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
        return e.timeIntervalSince1970 * 1000
    }
}
