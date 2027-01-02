import UIKit
import WebKit
import UniformTypeIdentifiers

/// Tam yedek: sayfaların kayıtları (localStorage), yolculuklar ve rotaları, ilaç listesi tek dosyada.
/// Araç Ekranı bağlantı anahtarları ve yarım kalan yolculuğun anlık bilgisi yedeğe girmez, geri yüklemede de değişmez.
final class Yedek: NSObject, UIDocumentPickerDelegate {
    private weak var vc: UIViewController?
    private weak var web: WKWebView?
    private let ud = UserDefaults.standard
    private var bekleyen: [String: Any]?
    private static let alanlar = ["trip_gecmis", "trip_toplam", "trip_carpan", "trip_yer", "es_yerler", "es_gec", "es_gec_iz", "es_depo",
                                  "es_logo", "es_logo_no", "pano_simge", "pano_simge_no", "fatura_ozet", "ilac_liste"]
    private static let klasor = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static var rotalar: URL { klasor.appendingPathComponent("rotalar", isDirectory: true) }
    private static var oncekiDosya: URL { klasor.appendingPathComponent("geri-yukleme-oncesi.json") }

    init(_ vc: UIViewController, _ web: WKWebView) { self.vc = vc; self.web = web; super.init() }

    /// Sayfadan gelen komutlar; veri: localStorage'ın JSON hali
    func komut(_ cmd: String, _ veri: String?) {
        switch cmd {
        case "yedekDurum": durum()
        case "yedekAl": if let v = veri { al(v) }
        case "yedekSec": sec()
        case "yedekGeriAl": if let d = try? Data(contentsOf: Self.oncekiDosya) { ac(d, geriAl: true) }
        case "yedekOnce": if let v = veri { once(v) }
        case "yedekYaz": yaz()
        case "yedekVazgec": bekleyen = nil
        default: break
        }
    }

    private func js(_ f: String, _ a: [Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: a), let s = String(data: d, encoding: .utf8) else { return }
        web?.evaluateJavaScript("window.\(f)&&window.\(f).apply(null,\(s))", completionHandler: nil)
    }

    private func durum() {
        js("yedekDurum", [ud.double(forKey: "yedek_son"), FileManager.default.fileExists(atPath: Self.oncekiDosya.path)])
    }

    private func topla(_ ls: String) -> Data? {
        guard let l = ls.data(using: .utf8), let sayfa = (try? JSONSerialization.jsonObject(with: l)) as? [String: String], !sayfa.isEmpty else { return nil }
        var u: [String: Any] = [:]
        for k in Self.alanlar { if let v = ud.object(forKey: k) { u[k] = v } }
        guard let p = try? PropertyListSerialization.data(fromPropertyList: u, format: .binary, options: 0) else { return nil }
        var r: [String: String] = [:]
        for f in (try? FileManager.default.contentsOfDirectory(at: Self.rotalar, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "rota" {
            guard let d = try? Data(contentsOf: f) else { return nil }          // okunamayan rota varsa eksik yedek verme
            r[f.lastPathComponent] = d.base64EncodedString()
        }
        return try? JSONSerialization.data(withJSONObject: ["tur": "araclarim-yedek", "surum": 1, "t": Date().timeIntervalSince1970,
                                                            "sayfa": sayfa, "uygulama": p.base64EncodedString(), "rota": r] as [String: Any])
    }

    private func al(_ ls: String) {
        let g = DateFormatter(); g.locale = Locale(identifier: "en_US_POSIX"); g.dateFormat = "yyyy-MM-dd HH.mm"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Araclarim yedek \(g.string(from: Date())).json")
        guard let d = topla(ls), coz(d) != nil, (try? d.write(to: url, options: .atomic)) != nil, let vc = vc else { js("yedekSonuc", [false, "Yedek hazırlanamadı."]); return }
        let p = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        p.completionWithItemsHandler = { [weak self] _, tamam, _, _ in
            try? FileManager.default.removeItem(at: url)
            guard let self = self, tamam else { return }
            self.ud.set(Date().timeIntervalSince1970, forKey: "yedek_son")
            self.durum(); self.js("yedekSonuc", [true, "Yedek alındı."])
        }
        if let pop = p.popoverPresentationController { pop.sourceView = vc.view; pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1) }
        vc.present(p, animated: true)
    }

    private func sec() {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        p.delegate = self
        vc?.present(p, animated: true)
    }

    func documentPicker(_ c: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let u = urls.first, let d = try? Data(contentsOf: u) else { js("yedekSonuc", [false, "Dosya okunamadı."]); return }
        ac(d, geriAl: false)
    }

    /// Dosyayı baştan sona denetler; bir yeri bozuksa hiçbir şey yüklenmez
    private func coz(_ d: Data) -> (sayfa: [String: String], uyg: [String: Any], rota: [String: Data], t: Double)? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["tur"] as? String == "araclarim-yedek", (o["surum"] as? Int ?? 0) == 1,
              let s = o["sayfa"] as? [String: String], !s.isEmpty,
              let b = (o["uygulama"] as? String).flatMap({ Data(base64Encoded: $0) }),
              let u = (try? PropertyListSerialization.propertyList(from: b, format: nil)) as? [String: Any],
              let r = o["rota"] as? [String: String] else { return nil }
        var rota: [String: Data] = [:]
        for (ad, x) in r {
            guard ad.hasSuffix(".rota"), Int(ad.dropLast(5)) != nil, let v = Data(base64Encoded: x), v.count >= 4, (v.count - 4) % 12 == 0 else { return nil }
            rota[ad] = v
        }
        return (s, u.filter { Self.alanlar.contains($0.key) }, rota, o["t"] as? Double ?? 0)
    }

    private func ac(_ d: Data, geriAl: Bool) {
        bekleyen = nil
        guard let y = coz(d) else { js("yedekSonuc", [false, "Bu dosya Araçlarım yedeği değil ya da bozulmuş. Hiçbir şey değişmedi."]); return }
        guard !Yolculuk.ortak.aktif else { js("yedekSonuc", [false, "Yolculuk sürüyor. Önce yolculuğu bitir, sonra geri yükle."]); return }
        bekleyen = ["uyg": y.uyg, "rota": y.rota]
        js("yedekGeldi", [y.sayfa, y.t, (y.uyg["trip_gecmis"] as? [Any])?.count ?? 0, geriAl])
    }

    /// Geri yüklemeden önce şimdiki kayıtları saklar
    private func once(_ ls: String) {
        let ok = bekleyen != nil && !Yolculuk.ortak.aktif && topla(ls).map { (try? $0.write(to: Self.oncekiDosya, options: .atomic)) != nil } ?? false
        js("yedekHazir", [ok])
    }

    private func yaz() {
        guard let b = bekleyen, let u = b["uyg"] as? [String: Any], let r = b["rota"] as? [String: Data], !Yolculuk.ortak.aktif else { js("yedekBitti", [false]); return }
        // Rotalar önce yeni klasöre yazılır; biri bile yazılamazsa eskisi yerinde kalır
        let fm = FileManager.default, yeni = Self.klasor.appendingPathComponent("rotalar-yeni", isDirectory: true)
        do {
            try? fm.removeItem(at: yeni)
            try fm.createDirectory(at: yeni, withIntermediateDirectories: true)
            for (ad, d) in r { try d.write(to: yeni.appendingPathComponent(ad), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
            if fm.fileExists(atPath: Self.rotalar.path) { _ = try fm.replaceItemAt(Self.rotalar, withItemAt: yeni) } else { try fm.moveItem(at: yeni, to: Self.rotalar) }
        } catch { try? fm.removeItem(at: yeni); js("yedekBitti", [false]); return }
        for k in Self.alanlar { if let v = u[k] { ud.set(v, forKey: k) } else { ud.removeObject(forKey: k) } }
        bekleyen = nil
        YerAdi.ortak.yenile()
        Ilac.planla()
        Yolculuk.ortak.bildir?()
        js("yedekBitti", [true]); durum()
    }
}
