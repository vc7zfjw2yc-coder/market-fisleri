import UIKit
import UserNotifications

/// İlaç Takip hatırlatmaları (il- önekli bildirimler). Yönetici: Ali Kıyak
/// Sayfa ilaç listesini gönderir; bildirimdeki "İçtim" uygulama açılmadan kaydedilir ve sıradaki gün yeniden kurulur.
enum Ilac {
    static let kategori = "ILAC"
    static let ictimEylem = "ILAC_ICTIM"
    static var sayfaAc = false
    private static let d = UserDefaults.standard

    static func kategoriKur() {
        let e = UNNotificationAction(identifier: ictimEylem, title: "İçtim", options: [])
        let k = UNNotificationCategory(identifier: kategori, actions: [e], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([k])
    }

    private static func liste() -> [[String: Any]] {
        guard let s = d.string(forKey: "ilac_liste"), let v = s.data(using: .utf8),
              let l = (try? JSONSerialization.jsonObject(with: v)) as? [[String: Any]] else { return [] }
        return l
    }

    private static func yaz(_ l: [[String: Any]]) {
        if let v = try? JSONSerialization.data(withJSONObject: l), let s = String(data: v, encoding: .utf8) { d.set(s, forKey: "ilac_liste") }
    }

    private static func zaman(_ m: [String: Any]) -> Date? {
        guard let t = (m["sonraki"] as? NSNumber)?.doubleValue else { return nil }
        return Date(timeIntervalSince1970: t / 1000)
    }

    /// Sayfadan gelen liste; izin sonucu geri bildirilir
    static func esitle(_ json: String, _ izin: @escaping (Bool) -> Void) {
        d.set(json, forKey: "ilac_liste")
        if liste().isEmpty { planla(); return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            DispatchQueue.main.async {
                if ok { planla() }
                izin(ok)
            }
        }
    }

    private struct Uyari { let id: String; let ilac: String; let zaman: Date; let baslik: String; let metin: String; let ilk: Bool; let dugme: Bool }

    /// Günü gelince, 3 saat sonra ve işaretlenene kadar her gün (en çok 7 gün) hatırlatır
    static func planla() {
        let mrk = UNUserNotificationCenter.current()
        mrk.removePendingNotificationRequests(withIdentifiers: d.stringArray(forKey: "ilac_idler") ?? [])
        let cal = Calendar.current, simdi = Date()
        var hepsi: [Uyari] = []
        for m in liste() {
            guard let id = m["id"] as? String, let ad = m["ad"] as? String, let t = zaman(m) else { continue }
            var ek = (m["metin"] as? String) ?? ""
            if let kalan = (m["stok"] as? NSNumber)?.doubleValue, azMi(m, kalan) {
                ek = (ek.isEmpty ? "" : ek + " · ") + stokYazi(m, kalan, t)
            }
            var adet = 0
            func koy(_ z: Date, _ tur: String, _ b: String, _ s: String, _ dugme: Bool = true) {
                guard z > simdi.addingTimeInterval(5) else { return }
                hepsi.append(Uyari(id: "il-\(id)-\(tur)", ilac: id, zaman: z, baslik: b, metin: s, ilk: adet == 0 && dugme, dugme: dugme))
                if dugme { adet += 1 }
            }
            if m["once"] as? Bool == true, let z = cal.date(byAdding: .day, value: -1, to: t) {
                koy(z, "once", "💊 Yarın ilaç günü: \(ad)", ek.isEmpty ? "Yarın içmeyi unutma." : ek, false)
            }
            koy(t, "0", "💊 İlaç zamanı: \(ad)", ek.isEmpty ? "İçince \"İçtim\"e bas." : ek)
            if let z = cal.date(byAdding: .hour, value: 3, to: t), cal.isDate(z, inSameDayAs: t) {
                koy(z, "3s", "💊 \(ad) içildi mi?", "Henüz işaretlenmedi. İçtiysen \"İçtim\"e bas.")
            }
            let gecen = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: t), to: cal.startOfDay(for: simdi)).day ?? 0)
            for g in max(1, gecen)...(max(1, gecen) + 6) {
                if let z = cal.date(byAdding: .day, value: g, to: t) {
                    koy(z, "g\(g)", "💊 \(ad): \(g) gün gecikti", "Henüz işaretlenmedi. İçtiysen \"İçtim\"e bas.")
                }
            }
        }
        // iPhone toplam 64 bekleyen bildirime izin verir: önce her ilacın ilk uyarısı, sonra en yakınlar
        hepsi.sort { $0.ilk != $1.ilk ? $0.ilk : $0.zaman < $1.zaman }
        let secilen = hepsi.prefix(24)
        d.set(secilen.map { $0.id }, forKey: "ilac_idler")
        for u in secilen {
            let c = UNMutableNotificationContent()
            c.title = u.baslik; c.body = u.metin; c.sound = .default
            c.userInfo = ["ilac": u.ilac]
            if u.dugme { c.categoryIdentifier = kategori }
            let k = cal.dateComponents([.year, .month, .day, .hour, .minute], from: u.zaman)
            mrk.add(UNNotificationRequest(identifier: u.id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: k, repeats: false)),
                    withCompletionHandler: nil)
        }
        eskileriSil()
    }

    /// İşaretlenmiş (günü ileride) ya da silinmiş ilaçların ekranda kalan bildirimlerini kaldırır
    private static func eskileriSil() {
        var bekleyen = Set<String>()
        for m in liste() { if let id = m["id"] as? String, let t = zaman(m), t <= Date() { bekleyen.insert(id) } }
        let mrk = UNUserNotificationCenter.current()
        mrk.getDeliveredNotifications { l in
            let sil = l.filter { n in
                guard let i = n.request.content.userInfo["ilac"] as? String else { return false }
                return !bekleyen.contains(i)
            }.map { $0.request.identifier }
            mrk.removeDeliveredNotifications(withIdentifiers: sil)
        }
    }

    /// Bildirimdeki "İçtim"
    static func ictim(_ id: String) {
        var l = liste()
        let cal = Calendar.current, simdi = Date()
        guard let i = l.firstIndex(where: { $0["id"] as? String == id }), let t = zaman(l[i]) else { return }
        // Zaten işaretlenmişse ikinci kez kaydetme
        if cal.startOfDay(for: t) > simdi { return }
        var b = d.array(forKey: "ilac_bekleyen") as? [[String: Any]] ?? []
        b.append(["id": id, "t": (simdi.timeIntervalSince1970 * 1000).rounded()])
        d.set(b, forKey: "ilac_bekleyen")
        let gun = (l[i]["aralik"] as? NSNumber)?.intValue ?? 1
        let s = ((l[i]["saat"] as? String) ?? "09:00").split(separator: ":").compactMap { Int($0) }
        if s.count == 2, let g = cal.date(byAdding: .day, value: gun, to: cal.startOfDay(for: simdi)),
           let z = cal.date(bySettingHour: s[0], minute: s[1], second: 0, of: g) {
            l[i]["sonraki"] = z.timeIntervalSince1970 * 1000
        }
        if let eski = (l[i]["stok"] as? NSNumber)?.doubleValue {
            let kalan = max(0, eski - ((l[i]["adet"] as? NSNumber)?.doubleValue ?? 1))
            l[i]["stok"] = kalan
            if azMi(l[i], kalan) { stokUyar(id, l[i], kalan) }
        }
        yaz(l)
        planla()
    }

    /// Kutuda son 2 adet (ya da bir içişlikten az) kaldı mı
    private static func azMi(_ m: [String: Any], _ kalan: Double) -> Bool {
        kalan <= max(2, (m["adet"] as? NSNumber)?.doubleValue ?? 1)
    }

    private static func stokYazi(_ m: [String: Any], _ k: Double, _ gorulecek: Date = Date()) -> String {
        if k <= 0 { return "Kutu bitti, yenisini al" }
        let s = k == k.rounded() ? String(Int(k)) : String(k).replacingOccurrences(of: ".", with: ",")
        let adet = (m["adet"] as? NSNumber)?.doubleValue ?? 1, aralik = (m["aralik"] as? NSNumber)?.intValue ?? 1
        let hak = adet > 0 ? Int((k / adet + 1e-9).rounded(.down)) : 0
        let cal = Calendar.current
        guard hak > 0, let t = zaman(m), let son = cal.date(byAdding: .day, value: hak * aralik, to: cal.startOfDay(for: t)),
              let gun = cal.dateComponents([.day], from: cal.startOfDay(for: max(gorulecek, Date())), to: son).day, gun > 0 else {
            return "Son \(s) adet kaldı. Yenisini al"
        }
        return "Son \(s) adet kaldı, \(gun) gün yeter. Yenisini al"
    }

    static func stokUyar(_ id: String, _ m: [String: Any], _ kalan: Double) {
        let ad = (m["ad"] as? String) ?? "İlaç"
        let c = UNMutableNotificationContent()
        c.title = "📦 \(ad) bitiyor"
        if kalan <= 0 { c.title = "📦 \(ad) bitti" }
        c.body = stokYazi(m, kalan) + "."
        c.sound = .default
        c.userInfo = ["ilacStok": id]
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "ilac-stok-\(id)", content: c,
                                  trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)), withCompletionHandler: nil)
    }

    /// Uygulama içinden "İçtim" denince sayfanın gönderdiği uyarı
    static func stokUyar(_ json: String) {
        guard let v = json.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: v)) as? [String: Any],
              let id = o["id"] as? String, let k = (o["stok"] as? NSNumber)?.doubleValue else { return }
        stokUyar(id, o, k)
    }

    static func bekleyenler() -> (String, Int) {
        let b = d.array(forKey: "ilac_bekleyen") as? [[String: Any]] ?? []
        guard let v = try? JSONSerialization.data(withJSONObject: b), let s = String(data: v, encoding: .utf8) else { return ("[]", 0) }
        return (s, b.count)
    }

    /// Sayfa kaydettikten sonra teslim edilen ilk n kaydı siler
    static func teslimEdildi(_ n: Int) {
        let b = d.array(forKey: "ilac_bekleyen") as? [[String: Any]] ?? []
        d.set(Array(b.dropFirst(n)), forKey: "ilac_bekleyen")
    }

    static func ayarlariAc() {
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    static func deneme() {
        let mrk = UNUserNotificationCenter.current()
        mrk.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else { DispatchQueue.main.async { ayarlariAc() }; return }
            let c = UNMutableNotificationContent()
            c.title = "💊 Deneme bildirimi"; c.body = "İlaç hatırlatman böyle gelecek."; c.sound = .default
            mrk.add(UNNotificationRequest(identifier: "ilac-deneme", content: c,
                                          trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)), withCompletionHandler: nil)
        }
    }
}

extension Notification.Name {
    static let ilacGuncel = Notification.Name("ilacGuncel")
    static let ilacAc = Notification.Name("ilacAc")
}
