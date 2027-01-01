import UIKit
import CoreLocation

/// Yolculukların başlangıç ve bitiş yerinin adı. Rotanın iki ucundan bir kez bulunur ve saklanır; eski yolculuklar da sırayla tamamlanır.
final class YerAdi {
    static let ortak = YerAdi()
    private let ud = UserDefaults.standard
    private let bulucu = CLGeocoder()
    private var mesgul = false
    private var beklet = Date.distantPast      // hata sonrası bir süre sorma
    /// başlangıç sn -> [başlangıç semti, sokağı, bitiş semti, sokağı]
    private(set) var yerler: [String: [String]]
    /// Ad eklendikçe değişir; sayfa listeyi ancak o zaman yeniden alır
    private(set) var surum = 0

    private init() {
        yerler = (ud.dictionary(forKey: "trip_yer") as? [String: [String]]) ?? [:]
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.doldur() }
    }

    /// Yedekten geri yüklenince kayıtlı adlar yeniden okunur
    func yenile() {
        yerler = (ud.dictionary(forKey: "trip_yer") as? [String: [String]]) ?? [:]
        surum += 1
    }

    func doldur() {
        guard !mesgul, Date() > beklet else { return }
        let g = Yolculuk.ortak.gecmis
        guard let b = g.last(where: { yerler[Self.anahtar($0["b"] ?? 0)] == nil })?["b"] else { return }
        let p = Yolculuk.ortak.rotaBul(b) ?? []
        guard p.count >= 4 else { kaydet(b, ["", "", "", ""]); DispatchQueue.main.async { self.doldur() }; return }   // rotası olmayan eski yolculuk
        mesgul = true
        sor(p[0], p[1]) { [weak self] x in
            guard let self = self else { return }
            guard let x = x else { self.dur(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                self.sor(p[p.count - 2], p[p.count - 1]) { y in
                    guard let y = y else { self.dur(); return }
                    self.kaydet(b, x + y)
                    Yolculuk.ortak.bildir?()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        self.mesgul = false
                        self.doldur()
                    }
                }
            }
        }
    }

    private static func anahtar(_ b: Double) -> String { String(Int(b)) }

    private func dur() {      // internet yok ya da çok sık soruldu: bir dakika sonra kaldığı yerden
        mesgul = false
        beklet = Date().addingTimeInterval(60)
        DispatchQueue.main.asyncAfter(deadline: .now() + 62) { [weak self] in self?.doldur() }
    }

    private func kaydet(_ b: Double, _ l: [String]) {
        let duran = Set(Yolculuk.ortak.gecmis.map { Self.anahtar($0["b"] ?? 0) })
        yerler[Self.anahtar(b)] = l
        yerler = yerler.filter { duran.contains($0.key) }
        ud.set(yerler, forKey: "trip_yer")
        surum += 1
    }

    /// [semt, sokak]; yer bulunamadıysa boş yazılar, bağlantı hatasında nil
    private func sor(_ la: Double, _ lo: Double, _ cb: @escaping ([String]?) -> Void) {
        bulucu.reverseGeocodeLocation(CLLocation(latitude: la, longitude: lo), preferredLocale: Locale(identifier: "tr_TR")) { pm, hata in
            DispatchQueue.main.async {
                guard let p = pm?.first else {
                    let kod = (hata as? CLError)?.code
                    cb(kod == .geocodeFoundNoResult || kod == .geocodeFoundPartialResult ? ["", ""] : nil)
                    return
                }
                var semt: [String] = []
                for s in [p.subLocality, p.locality ?? p.subAdministrativeArea ?? p.administrativeArea] {
                    if let s = s, !s.isEmpty, !semt.contains(s) { semt.append(s) }
                }
                cb([semt.joined(separator: ", "), p.thoroughfare ?? ""])
            }
        }
    }
}
