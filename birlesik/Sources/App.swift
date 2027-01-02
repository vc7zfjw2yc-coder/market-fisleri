import UIKit
import WebKit
import UserNotifications
import SwiftUI
import PDFKit
import UniformTypeIdentifiers
#if canImport(AppIntents)
import AppIntents
#endif
#if canImport(AlarmKit)
import AlarmKit
#endif

// Araçlarım (iPhone): Vardiya Takvimi + Market Fişlerim — Yönetici: Ali Kıyak
// İnternetsiz çalışır; kayıtlar telefonda saklanır.

#if canImport(AlarmKit)
/// iOS 26+ gerçek alarm (sessiz modda da çalar)
@available(iOS 26.0, *)
enum GercekAlarm {
    struct Bilgi: AlarmMetadata {}

    static func izin() async -> Bool {
        let m = AlarmManager.shared
        switch m.authorizationState {
        case .authorized: return true
        case .denied: return false
        default:
            do { return try await m.requestAuthorization() == .authorized } catch { return false }
        }
    }

    static func hepsiniSil() {
        let m = AlarmManager.shared
        if let mevcut = try? m.alarms { for a in mevcut { try? m.cancel(id: a.id) } }
    }

    static func kur(_ liste: [(Date, String)]) async -> Bool {
        guard await izin() else { return false }
        hepsiniSil()
        let m = AlarmManager.shared
        for (zaman, baslik) in liste.prefix(70) {
            let dur = AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle")
            let uyari = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: baslik), stopButton: dur)
            let ozellik = AlarmAttributes<Bilgi>(presentation: AlarmPresentation(alert: uyari), tintColor: .orange)
            let ayar = AlarmManager.AlarmConfiguration<Bilgi>.alarm(schedule: .fixed(zaman), attributes: ozellik)
            do { _ = try await m.schedule(id: UUID(), configuration: ayar) } catch { return false }
        }
        return true
    }
}
#endif

enum Alarm {
    static func liste(_ json: String) -> [(Date, String, String)] {
        guard let data = json.data(using: .utf8),
              let dizi = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { return [] }
        let simdi = Date()
        return dizi.compactMap { o in
            guard let t = (o["t"] as? NSNumber)?.doubleValue else { return nil }
            let z = Date(timeIntervalSince1970: t / 1000)
            return z > simdi ? (z, o["title"] as? String ?? "Vardiya", o["body"] as? String ?? "") : nil
        }
    }

    /// Kadran Atölyesi aynı alarmları saate yazar (AlarmKopru). Telefon yeniden başlayınca sayılar silinir, açılışta yeniden verilir
    static func kadranaVer() {
        let ud = UserDefaults.standard, sinama = (ud.object(forKey: "vardiyaSinama") as? Int).flatMap { AlarmKopru.zaman($0) > Date() ? AlarmKopru.Bir(dakika: $0, tur: 3) : nil }
        guard let j = ud.string(forKey: "vardiyaAlarmSon") ?? (sinama == nil ? nil : "[]") else { return }
        AlarmKopru.yaz((sinama.map { [$0] } ?? []) + liste(j).sorted { $0.0 < $1.0 }.map { a in AlarmKopru.Bir(dakika: AlarmKopru.dakikaNo(a.0), tur: a.1.hasPrefix("Mola") ? 2 : a.1.hasSuffix("başlıyor") ? 0 : a.1.hasPrefix("Alarm ") ? 3 : 1) })
    }
    /// Önce gerçek alarm (iOS 26+), olmazsa bildirim
    /// tel: iPhone çalsın, saat: Kadran Atölyesi saate yazsın (Vardiya takvimindeki iki tuş)
    static func kur(_ json: String, tel: Bool = true, saat: Bool = true) {
        UserDefaults.standard.set(saat ? json : "[]", forKey: "vardiyaAlarmSon"); kadranaVer()
        let l = tel ? liste(json) : []
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task {
                if l.isEmpty { GercekAlarm.hepsiniSil(); bildirimleKur([]); return }
                if await GercekAlarm.kur(l.map { ($0.0, $0.1) }) { bildirimleKur([]) } else { bildirimleKur(l) }
            }
            return
        }
        #endif
        bildirimleKur(l)
    }

    /// Fazla mesai hatırlatmaları: sessiz olmayan normal bildirim (alarm değil); saat iPhone bildirimini gösterir
    static func hatirlat(_ json: String) {
        let l = liste(json)
        let m = UNUserNotificationCenter.current()
        m.getPendingNotificationRequests { bekleyen in
            m.removePendingNotificationRequests(withIdentifiers: bekleyen.map { $0.identifier }.filter { $0.hasPrefix("fm-") })
            guard !l.isEmpty else { return }
            m.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok else { return }
                for (zaman, baslik, metin) in l.prefix(40) {
                    let c = UNMutableNotificationContent()
                    c.title = baslik
                    c.body = metin
                    c.sound = .default
                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: zaman)
                    m.add(UNNotificationRequest(identifier: "fm-\(Int(zaman.timeIntervalSince1970))", content: c,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
    }

    static func bildirimleKur(_ l: [(Date, String, String)]) {
        let m = UNUserNotificationCenter.current()
        m.getPendingNotificationRequests { bekleyen in
            m.removePendingNotificationRequests(withIdentifiers: bekleyen.map { $0.identifier }.filter { $0.hasPrefix("alarm-") })
            guard !l.isEmpty else { return }
            m.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok else { return }
                for (zaman, baslik, metin) in l.prefix(60) {
                    let c = UNMutableNotificationContent()
                    c.title = "⏰ " + baslik
                    c.body = metin
                    c.sound = .default
                    c.interruptionLevel = .timeSensitive
                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: zaman)
                    m.add(UNNotificationRequest(identifier: "alarm-\(Int(zaman.timeIntervalSince1970))", content: c,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
    }

    /// Yalnız açık olan yerde çalar. Saat alarmı dakikayla çalışır: en az 75 saniye sonraki ilk dakika
    static func deneme(tel: Bool, saat: Bool) {
        if saat { UserDefaults.standard.set(AlarmKopru.dakikaNo(Date().addingTimeInterval(75)) + 1, forKey: "vardiyaSinama"); kadranaVer() }
        if tel { deneme() }
    }
    static func deneme() {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            Task {
                guard await GercekAlarm.izin() else { bildirimDeneme(); return }
                let dur = AlarmButton(text: "Durdur", textColor: .white, systemImageName: "stop.circle")
                let uyari = AlarmPresentation.Alert(title: "Deneme alarmı", stopButton: dur)
                let ozellik = AlarmAttributes<GercekAlarm.Bilgi>(presentation: AlarmPresentation(alert: uyari), tintColor: .orange)
                let ayar = AlarmManager.AlarmConfiguration<GercekAlarm.Bilgi>.alarm(schedule: .fixed(Date().addingTimeInterval(5)), attributes: ozellik)
                if (try? await AlarmManager.shared.schedule(id: UUID(), configuration: ayar)) == nil { bildirimDeneme() }
            }
            return
        }
        #endif
        bildirimDeneme()
    }

    static func bildirimDeneme() {
        let m = UNUserNotificationCenter.current()
        m.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
            guard ok else {
                DispatchQueue.main.async { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                return
            }
            let c = UNMutableNotificationContent()
            c.title = "⏰ Deneme alarmı"; c.body = "Mesai alarmın böyle çalacak"; c.sound = .default
            m.add(UNNotificationRequest(identifier: "deneme", content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)))
        }
    }
}

extension Alarm {
    /// Fatura son ödeme hatırlatmaları (od- önekli bildirimler)
    static func odemeHatirlat(_ json: String) {
        let l = liste(json)
        let m = UNUserNotificationCenter.current()
        m.getPendingNotificationRequests { bekleyen in
            m.removePendingNotificationRequests(withIdentifiers: bekleyen.map { $0.identifier }.filter { $0.hasPrefix("od-") })
            guard !l.isEmpty else { return }
            m.requestAuthorization(options: [.alert, .sound, .badge]) { ok, _ in
                guard ok else { return }
                for (zaman, baslik, metin) in l.prefix(45) {
                    let c = UNMutableNotificationContent()
                    c.title = baslik
                    c.body = metin
                    c.sound = .default
                    let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: zaman)
                    m.add(UNNotificationRequest(identifier: "od-\(Int(zaman.timeIntervalSince1970))-\(abs(metin.hashValue % 100000))", content: c,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
                }
            }
        }
    }
}

#if canImport(AppIntents)
/// Siri / Kestirmeler: "Araçlarım faturalarım" der demez son faturaları okur
@available(iOS 16.0, *)
struct FaturaOzetIntent: AppIntent {
    static var title: LocalizedStringResource = "Faturalarım"
    static var description = IntentDescription("Son faturaları ve son ödeme tarihlerini sesli okur")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = UserDefaults.standard.string(forKey: "fatura_ozet") ?? "Henüz fatura özeti yok. Araçlarım içinde Fatura Takip'i bir kez aç."
        return .result(dialog: IntentDialog(LocalizedStringResource(stringLiteral: s)))
    }
}

@available(iOS 16.0, *)
struct AraclarimKisayollari: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: FaturaOzetIntent(),
                    phrases: ["\(.applicationName) faturalarım", "\(.applicationName) fatura özeti", "\(.applicationName) faturalar"],
                    shortTitle: "Faturalarım", systemImageName: "doc.text")
    }
}
#endif


extension AnaViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let u = urls.first else { return }
        let metin = PDFDocument(url: u)?.string ?? ""
        if let d = try? JSONSerialization.data(withJSONObject: [metin], options: []), let j = String(data: d, encoding: .utf8) {
            web.evaluateJavaScript("window.pdfGot((\(j))[0])", completionHandler: nil)
        }
    }
}

@main
class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Ilac.kategoriKur()
        Alarm.kadranaVer()
        _ = PcPano.ortak
        return true
    }

    // İlaç bildirimi: "İçtim" düğmesi kaydeder, bildirime dokunmak İlaç Takip'i açar
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse,
                                withCompletionHandler h: @escaping () -> Void) {
        let bilgi = r.notification.request.content.userInfo
        if let id = (bilgi["ilac"] ?? bilgi["ilacStok"]) as? String {
            if r.actionIdentifier == Ilac.ictimEylem {
                Ilac.ictim(id)
                NotificationCenter.default.post(name: .ilacGuncel, object: nil)
            } else if r.actionIdentifier == UNNotificationDefaultActionIdentifier {
                Ilac.sayfaAc = true
                NotificationCenter.default.post(name: .ilacAc, object: nil)
            }
        }
        h()
    }

    // Uygulama açıkken de alarmı göster ve çal
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification,
                                withCompletionHandler h: @escaping (UNNotificationPresentationOptions) -> Void) {
        h([.banner, .sound, .list])
    }

    func application(_ application: UIApplication, configurationForConnecting s: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let cfg = UISceneConfiguration(name: "Default", sessionRole: s.role)
        cfg.delegateClass = SceneDelegate.self
        return cfg
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let w = UIWindow(windowScene: ws)
        w.rootViewController = AnaViewController()
        w.makeKeyAndVisible()
        window = w
        for c in options.urlContexts { if !PcPano.ortak.url(c.url) { Yolculuk.ortak.url(c.url) } }
    }
    func scene(_ scene: UIScene, openURLContexts ctxs: Set<UIOpenURLContext>) {
        for c in ctxs { if !PcPano.ortak.url(c.url) { Yolculuk.ortak.url(c.url) } }
    }
}

class AnaViewController: UIViewController, WKUIDelegate, WKScriptMessageHandler {
    private var web: WKWebView!
    private var cubuk: CamCubuk?
    private var yedek: Yedek?

    override func loadView() {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(self, name: "vardiya")
        cfg.userContentController.add(self, name: "fis")
        // Uygulamaların içinden menüye dönüş düğmesi
        let menuJS = """
        (function(){var p=location.pathname;if(p.indexOf('/vardiya/')<0&&p.indexOf('/fis/')<0&&p.indexOf('/fatura/')<0&&p.indexOf('/ilac/')<0&&p.indexOf('/pano/')<0)return;
        var b=document.createElement('a');b.href='../index.html';b.setAttribute('aria-label','Menü');b.textContent='⌂';
        b.style.cssText='position:fixed;z-index:8;left:max(12px,env(safe-area-inset-left));bottom:calc('+(p.indexOf('/fatura/')<0?14:96)+'px + env(safe-area-inset-bottom));width:46px;height:46px;border-radius:23px;display:flex;align-items:center;justify-content:center;font-size:24px;line-height:1;text-decoration:none;color:#fff;background:rgba(29,34,48,.72);box-shadow:0 6px 16px -8px rgba(0,0,0,.6);-webkit-backdrop-filter:blur(6px)';
        document.body.appendChild(b);})();
        """
        for ad in ["esit", "telefon"] {
            if let u = Bundle.main.url(forResource: ad, withExtension: "js", subdirectory: "www/esit"), let t = try? String(contentsOf: u, encoding: .utf8) {
                cfg.userContentController.addUserScript(WKUserScript(source: t, injectionTime: .atDocumentStart, forMainFrameOnly: true))
            }
        }
        PcTam.ortak.vc = self
        cfg.userContentController.addUserScript(WKUserScript(source: menuJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        CamCubuk.hazirla(cfg)
        web = WKWebView(frame: .zero, configuration: cfg)
        web.allowsBackForwardNavigationGestures = true
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.contentInsetAdjustmentBehavior = .never
        view = web
        yedek = Yedek(self, web)
        if #available(iOS 26.0, *) { cubuk = CamCubuk(web) }
    }

    func pcJs(_ s: String) { if isViewLoaded { web.evaluateJavaScript(s, completionHandler: nil) } }
    var pcSayfa: String { isViewLoaded ? web.url?.path ?? "" : "" }

    /// "Araca hedef gönder": telefonun yakınındaki yerler önce
    func hedefAra(_ m: String) {
        var basladi = false
        let ara: (Double?, Double?) -> Void = { [weak self] la, lo in
            guard !basladi else { return }
            basladi = true
            YolBul.ortak.ara(String(m.prefix(100)), la, lo) { l in
                DispatchQueue.main.async {
                    var o: [String: Any] = ["q": m]
                    if let l = l { o["l"] = l } else { o["hata"] = "İnternete çıkılamadı." }
                    if let la = la, let lo = lo { o["lat"] = la; o["lon"] = lo }
                    guard let v = try? JSONSerialization.data(withJSONObject: o), let t = String(data: v, encoding: .utf8) else { return }
                    self?.web.evaluateJavaScript("window.hedefSonuc&&window.hedefSonuc(\(t))", completionHandler: nil)
                }
            }
        }
        if let k = Yolculuk.ortak.sonKonum, Date().timeIntervalSince(k.timestamp) < 600 { ara(k.coordinate.latitude, k.coordinate.longitude); return }
        Yolculuk.ortak.konumAl { d in DispatchQueue.main.async { ara(d["lat"] as? Double, d["lon"] as? Double) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { ara(nil, nil) }
    }

    func parkIste() {
        Yolculuk.ortak.konumAl { [weak self] d in
            guard let j = try? JSONSerialization.data(withJSONObject: d), let t = String(data: j, encoding: .utf8) else { return }
            self?.web.evaluateJavaScript("window.parkSonuc&&window.parkSonuc(\(t))", completionHandler: nil)
        }
    }

    /// Araç ekranından gelen km'yi sayfaya verir; sayfa işleyince silinir
    func aracKmGonder() {
        let v = UserDefaults.standard.double(forKey: "oran_bekleyen")
        if v > 0 {
            web.evaluateJavaScript("window.oranGelen?window.oranGelen(\(v)):''") { r, _ in
                if r as? String == "ok" { UserDefaults.standard.removeObject(forKey: "oran_bekleyen") }
            }
        }
        if let p = AracEs.ortak.depo { web.evaluateJavaScript("window.aracDepo&&window.aracDepo(\(p))", completionHandler: nil) }
        if let l = AracEs.ortak.gecmis { web.evaluateJavaScript("window.aracGec&&window.aracGec(\(l))", completionHandler: nil) }
        let g = AracEs.ortak.gelen
        web.evaluateJavaScript("window.aracKm?window.aracKm(\(g ?? "null")):''") { r, _ in
            if g != nil, r as? String == "ok" { AracEs.ortak.islendi(g!) }
        }
    }

    func parkGonder() {
        guard let d = Yolculuk.ortak.parkBekleyen, let j = try? JSONSerialization.data(withJSONObject: d), let t = String(data: j, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.parkSonuc&&window.parkSonuc(\(t))", completionHandler: nil)
    }

    func rotaGoster(_ b: Double) {
        let anahtar = String(Int(b))
        Rota.ciz(Yolculuk.ortak.rotaBul(b) ?? [], Yolculuk.ortak.zamanBul(b) ?? []) { [weak self] img, pix in
            let p = Yolculuk.ortak.rotaBul(b) ?? []
            let uc = p.count >= 4 ? "[\(p[0]),\(p[1]),\(p[p.count - 2]),\(p[p.count - 1])]" : "null"
            let js = img != nil ? "window.rotaSonuc&&window.rotaSonuc('\(anahtar)','\(img!)',\(uc),\(pix ?? "null"))" : "window.rotaSonuc&&window.rotaSonuc('\(anahtar)',null)"
            self?.web.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func trafikDurum(_ calisiyor: Bool, _ m: String) {
        guard let d = try? JSONSerialization.data(withJSONObject: ["ok": calisiyor, "var": Trafik.ortak.anahtar != nil, "m": m] as [String: Any]), let t = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.trafikDurum&&window.trafikDurum(\(t))", completionHandler: nil)
    }

    private var gecmisIzi = ""
    func gecmisJSON(_ y: Yolculuk) -> String {
        let l: [[String: Any]] = y.gecmis.map { g in
            var o: [String: Any] = g
            if let a = YerAdi.ortak.yerler[String(Int(g["b"] ?? 0))], a.count == 4, a.contains(where: { !$0.isEmpty }) { o["yer"] = a }
            return o
        }
        guard let d = try? JSONSerialization.data(withJSONObject: l), let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }

    /// tam değilse yolculuk listesi yalnızca değişince yollanır (her konumda büyük liste taşınmasın)
    func tripGonder(tam: Bool = true) {
        let y = Yolculuk.ortak
        y.bitisKontrol()
        let g = y.gecmis, iz = "\(g.count)_\(g.last?["b"] ?? 0)_\(YerAdi.ortak.surum)"
        let liste = tam || iz != gecmisIzi ? ",gecmis:\(gecmisJSON(y))" : ""
        gecmisIzi = iz
        let js = "window.tripDurum&&window.tripDurum({aktif:\(y.aktif),bekle:\(y.bitisBekliyor),toplam:\(y.toplam),yolc:\(y.yolc),basla:\(y.basla)\(liste)})"
        web.evaluateJavaScript(js, completionHandler: nil)
        parkGonder()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Yolculuk.ortak.bildir = { [weak self] in self?.tripGonder(tam: false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { YerAdi.ortak.doldur() }
        YolBul.ortak.anahtar = { Trafik.ortak.acik ? Trafik.ortak.anahtar : nil }
        Yolculuk.ortak.parkHazir = { [weak self] in self?.parkGonder() }
        Pano.ortak.goster = { [weak self] j in self?.web.evaluateJavaScript("window.panoAl&&window.panoAl(\(j))", completionHandler: nil) }
        Pano.ortak.hedefSonuc = { [weak self] m in
            guard let v = try? JSONSerialization.data(withJSONObject: [m]), let t = String(data: v, encoding: .utf8) else { return }
            self?.web.evaluateJavaScript("window.hedefGitti&&window.hedefGitti(\(t)[0])", completionHandler: nil)
        }
        Pano.ortak.oranDegisti = { [weak self] _ in self?.aracKmGonder() }
        Pano.ortak.baglantiAyarla()
        AracEs.ortak.yerGeldi = { [weak self] j in self?.web.evaluateJavaScript("window.yerGelen&&window.yerGelen(\(j))", completionHandler: nil) }
        AracEs.ortak.geldi = { [weak self] in self?.aracKmGonder() }
        if let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www") {
            web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(ilacSayfasi), name: .ilacAc, object: nil)
        nc.addObserver(self, selector: #selector(ilacYenile), name: .ilacGuncel, object: nil)
        nc.addObserver(self, selector: #selector(ilacYenile), name: UIApplication.didBecomeActiveNotification, object: nil)
        ilacSayfasi()
    }

    @objc func ilacSayfasi() {
        guard Ilac.sayfaAc, isViewLoaded else { return }
        Ilac.sayfaAc = false
        if web.url?.path.contains("/ilac/") == true { ilacYenile(); return }
        if let ana = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www"),
           let url = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www/ilac") {
            web.loadFileURL(url, allowingReadAccessTo: ana.deletingLastPathComponent())
        }
    }

    @objc func ilacYenile() {
        web.evaluateJavaScript("window.ilacAl&&window.ilacAl()", completionHandler: nil)
    }

    /// Bildirimden işaretlenenleri sayfaya verir; sayfa kaydedince listeden düşer
    func ilacGonder() {
        let (s, n) = Ilac.bekleyenler()
        web.evaluateJavaScript("window.ilacBekleyen?window.ilacBekleyen(\(s)):''") { r, _ in
            if n > 0, r as? String == "ok" { Ilac.teslimEdildi(n) }
        }
    }

    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.name == "vardiya" || m.name == "fis", let b = m.body as? [String: Any], let cmd = b["cmd"] as? String else { return }
        if cmd.hasPrefix("pc") { PcTam.ortak.komut(cmd, b) }
        if cmd == "copy", let s = b["data"] as? String { UIPasteboard.general.string = s }
        if cmd == "ocr", let s = b["data"] as? String { FisOCR.oku(s) { [weak self] js in self?.web.evaluateJavaScript(js, completionHandler: nil) } }
        if cmd == "qr", let s = b["data"] as? String { FisOCR.karekod(s) { [weak self] js in self?.web.evaluateJavaScript(js, completionHandler: nil) } }
        if cmd == "alarms", let s = b["data"] as? String { Alarm.kur(s, tel: b["tel"] as? Bool ?? true, saat: b["saat"] as? Bool ?? true) }
        if cmd == "test" { Alarm.deneme(tel: b["tel"] as? Bool ?? true, saat: b["saat"] as? Bool ?? false) }
        if cmd == "hatirlat", let s = b["data"] as? String { Alarm.hatirlat(s) }
        if cmd.hasPrefix("yedek") { yedek?.komut(cmd, b["data"] as? String) }
        if cmd == "sekme", let s = b["data"] as? String { cubuk?.al(s) }
        if cmd == "pdfpick" { pdfSec() }
        if cmd == "ilacAl" { ilacGonder() }
        if cmd == "ilac", let s = b["data"] as? String {
            Ilac.esitle(s) { [weak self] ok in self?.web.evaluateJavaScript("window.ilacIzin&&window.ilacIzin(\(ok))", completionHandler: nil) }
        }
        if cmd == "ilacStok", let s = b["data"] as? String { Ilac.stokUyar(s) }
        if cmd == "ilacTest" { Ilac.deneme() }
        if cmd == "ilacAyar" { Ilac.ayarlariAc() }
        if cmd == "park" { parkIste() }
        if cmd == "parkyeri", let la = (b["lat"] as? NSNumber)?.doubleValue, let lo = (b["lon"] as? NSNumber)?.doubleValue { ParkKopru.yaz(la, lo) }
        // muayene, sigorta, kasko: 1 Ocak 2020'den beri gün
        if cmd == "aracgun", let g = b["g"] as? [NSNumber] { GunKopru.yaz(g.map { $0.intValue }); PcPano.ortak.gunler(g.map { $0.intValue }) }
        if cmd == "aracbakim" { BakimKopru.yaz((b["gun"] as? NSNumber)?.intValue ?? 0, (b["km"] as? NSNumber)?.intValue, (b["lt"] as? NSNumber)?.intValue, (b["yz"] as? NSNumber)?.intValue)
            PcPano.ortak.bakim((b["gun"] as? NSNumber)?.intValue ?? 0, (b["km"] as? NSNumber)?.intValue, (b["lt"] as? NSNumber)?.intValue, (b["yz"] as? NSNumber)?.intValue) }
        if cmd == "aracyakit", let y = b["y"] as? [String: Any] { YakitKopru.yaz { (y[$0] as? NSNumber)?.intValue ?? 0 }; PcPano.ortak.yakit { (y[$0] as? NSNumber)?.intValue ?? 0 } }
        if cmd == "imza" {
            let ms = Imza.kur()
            web.evaluateJavaScript("window.imzaSonuc&&window.imzaSonuc(\(ms))", completionHandler: nil)
        }
        if cmd == "url", let s = b["data"] as? String, let u = URL(string: s), ["maps", "http", "https"].contains(u.scheme ?? "") {
            UIApplication.shared.open(u, options: [:], completionHandler: nil)
        }
        if cmd == "trip", let s = b["data"] as? String {
            if s.hasPrefix("kal:"), let v = Double(s.dropFirst(4)), v > 0.5, v < 2 { UserDefaults.standard.set(v, forKey: "trip_carpan") } else if s == "parkok" { Yolculuk.ortak.parkTemizle() } else if s == "basla" { Yolculuk.ortak.baslat() } else if s == "bitir" { Yolculuk.ortak.bitir() } else if s.hasPrefix("sil:"), let v = Double(s.dropFirst(4)) { Yolculuk.ortak.sil(v) } else if s.hasPrefix("rota:"), let v = Double(s.dropFirst(5)) { rotaGoster(v) } else { tripGonder() }
        }
        if cmd == "aracGelen" { aracKmGonder() }
        if cmd == "pano", let s = b["data"] as? String {
            if s == "bak" { Pano.ortak.yerelBak() } else if s == "ac" { Pano.ortak.linkAc(yeni: false) } else if s == "yeni" { Pano.ortak.linkAc(yeni: true) } else if s == "kapat" { Pano.ortak.linkKapat() } else if s == "paylas", let l = Pano.ortak.link, let u = URL(string: l) {
                let vc = UIActivityViewController(activityItems: [u], applicationActivities: nil)
                if let pop = vc.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
                present(vc, animated: true)
            } else if s.hasPrefix("karo:") {
                AracEs.ortak.panelKaro(s.dropFirst(5).split(separator: ",").map(String.init)) { [weak self] ad, d in
                    self?.web.evaluateJavaScript("window.panoKaro&&window.panoKaro('\(ad)','\(d)')", completionHandler: nil)
                }
            }
        }
        if cmd == "panoKmd", let s = b["data"] as? String, let d = s.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {
            Pano.ortak.yerelKomut(o)
        }
        if cmd == "trafik", let s = b["data"] as? String {
            // "?": durum; "sil"; "k:" + anahtar
            var yazildi = true
            if s == "sil" { Trafik.ortak.kaydet("") } else if s.hasPrefix("k:") { yazildi = Trafik.ortak.kaydet(String(s.dropFirst(2))) }
            if !yazildi { trafikDurum(false, "Bu bir TomTom anahtarına benzemiyor, yeniden kopyala.") } else { Trafik.ortak.dene { [weak self] a, m in self?.trafikDurum(a, m) } }
        }
        if cmd == "yerler", let s = b["data"] as? String { AracEs.ortak.yerler(s) }
        if cmd == "hedefAra", let s = b["data"] as? String { hedefAra(s) }
        if cmd == "hedefGonder", let s = b["data"] as? String, let d = s.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
           let la = (o["lat"] as? NSNumber)?.doubleValue, let lo = (o["lon"] as? NSNumber)?.doubleValue {
            Pano.ortak.hedefGonder(["ad": o["ad"] as? String ?? "", "alt": o["alt"] as? String ?? "", "lat": la, "lon": lo])
        }
        if cmd == "aracLogo", let s = b["data"] as? String { AracEs.ortak.logoKaydet(s) }
        if cmd == "aracEs", let s = b["data"] as? String { AracEs.ortak.kaydet(s) }
        if cmd == "share", let s = b["data"] as? String { dosyaPaylas(s) }
        if cmd == "pdf", let s = b["data"] as? String { pdfYap(s) }
        if cmd == "odeme", let s = b["data"] as? String { Alarm.odemeHatirlat(s) }
        if cmd == "ozet", let s = b["data"] as? String { UserDefaults.standard.set(s, forKey: "fatura_ozet") }
        // Kadran Atölyesi'ne gönder: market / fatura özeti URL ile öbür uygulamaya geçer
        if cmd == "kadran", let s = b["data"] as? String, let d = s.data(using: .utf8) {
            let b64 = d.base64EncodedString()
            var c = URLComponents(); c.scheme = "kadranatolyesi"; c.host = (b["host"] as? String) ?? "harcama"; c.queryItems = [URLQueryItem(name: "d", value: b64)]
            if let u = c.url {
                UIApplication.shared.open(u, options: [:]) { ok in
                    if !ok { self.web.evaluateJavaScript("alert('Kadran Atölyesi bulunamadı. Uygulamanın yüklü olduğundan emin ol.')", completionHandler: nil) }
                }
            }
        }
    }

    /// Sayfanın uyarı ve soruları. Önde başka pencere varsa onun üstünde açılır; hiç açılamazsa cevap yine de verilir
    /// (cevapsız kalan uyarı uygulamayı kapatıyordu)
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage msg: String, initiatedByFrame f: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let c = TekCevap { _ in completionHandler() }
        let a = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Tamam", style: .default) { _ in c.ver(true) })
        enUstte(a)
    }

    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage msg: String, initiatedByFrame f: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let c = TekCevap(completionHandler)
        let a = UIAlertController(title: nil, message: msg, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Vazgeç", style: .cancel) { _ in c.ver(false) })
        a.addAction(UIAlertAction(title: "Tamam", style: .default) { _ in c.ver(true) })
        enUstte(a)
    }

    private func enUstte(_ a: UIAlertController, _ kalan: Int = 8) {
        var t: UIViewController = self
        while let p = t.presentedViewController, !p.isBeingDismissed { t = p }
        if kalan > 0, t.presentedViewController != nil || t.isBeingPresented {      // pencere açılıyor ya da kapanıyor: biraz bekle
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.enUstte(a, kalan - 1) }
            return
        }
        guard t.viewIfLoaded?.window != nil else { return }
        t.present(a, animated: true)
    }

    // Kamera izni (Market Fişlerim karekod okuma)
    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .deny : .grant)
    }

    // E-posta faturası (PDF): dosya seç, yazıyı çıkar, sayfaya gönder
    // Excel vb. dosyayı geçici klasöre yazıp paylaşma menüsünü açar (Dosyalar'a kaydet, Excel, AirDrop...)
    func dosyaPaylas(_ json: String) {
        guard let d = json.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let ad = o["name"] as? String, let b64 = o["b64"] as? String, let veri = Data(base64Encoded: b64) else { return }
        let temiz = ad.replacingOccurrences(of: "/", with: "_")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(temiz)
        do { try veri.write(to: url, options: .atomic) } catch { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = vc.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
        present(vc, animated: true)
    }

    // Fatura listesini A4 yatay PDF olarak çizip paylaşma menüsünü açar
    func pdfYap(_ json: String) {
        guard let d = json.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let ad = o["name"] as? String, let baslik = o["head"] as? [String], let satirlar = o["rows"] as? [[String]] else { return }
        let ust = (o["title"] as? String) ?? "Fatura Kayıtları"
        let alt = (o["sub"] as? String) ?? ""
        let ozet = (o["sum"] as? String) ?? ""
        let W: CGFloat = 842, H: CGFloat = 595, kenar: CGFloat = 36
        let oran: [CGFloat] = (o["w"] as? [Double])?.map { CGFloat($0) } ?? [0.12, 0.15, 0.13, 0.12, 0.12, 0.12, 0.14, 0.10]
        let genislik = W - 2 * kenar
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: W, height: H))
        let govde = UIFont.systemFont(ofSize: 10)
        let kalin = UIFont.boldSystemFont(ofSize: 10)
        func yaz(_ t: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ f: UIFont, _ c: UIColor) {
            (t as NSString).draw(in: CGRect(x: x, y: y, width: w, height: 14), withAttributes: [.font: f, .foregroundColor: c])
        }
        var sayfa = 0
        let veri = r.pdfData { ctx in
            var y: CGFloat = 0
            func yeniSayfa() {
                ctx.beginPage(); sayfa += 1
                y = kenar
                if sayfa == 1 {
                    yaz(ust, kenar, y, genislik, UIFont.boldSystemFont(ofSize: 20), .black); y += 28
                    yaz(alt, kenar, y, genislik, govde, .darkGray); y += 16
                    if !ozet.isEmpty { yaz(ozet, kenar, y, genislik, govde, .darkGray); y += 20 }
                }
                UIColor(red: 0.01, green: 0.52, blue: 0.78, alpha: 1).setFill()
                UIRectFill(CGRect(x: kenar, y: y, width: genislik, height: 20))
                var x = kenar
                for (i, b) in baslik.enumerated() {
                    let gw = genislik * (i < oran.count ? oran[i] : 0.1)
                    yaz(b, x + 4, y + 4, gw - 8, kalin, .white); x += gw
                }
                y += 22
            }
            yeniSayfa()
            for (n, s) in satirlar.enumerated() {
                if y > H - kenar - 20 { yeniSayfa() }
                if n % 2 == 1 {
                    UIColor(white: 0.95, alpha: 1).setFill()
                    UIRectFill(CGRect(x: kenar, y: y - 1, width: genislik, height: 18))
                }
                var x = kenar
                for (i, h) in s.enumerated() {
                    let gw = genislik * (i < oran.count ? oran[i] : 0.1)
                    yaz(h, x + 4, y + 2, gw - 8, govde, .black); x += gw
                }
                y += 18
            }
            yaz("Sayfa \(sayfa)", W - kenar - 60, H - 24, 60, govde, .gray)
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(ad.replacingOccurrences(of: "/", with: "_"))
        do { try veri.write(to: url, options: .atomic) } catch { return }
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let pop = vc.popoverPresentationController { pop.sourceView = view; pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1) }
        present(vc, animated: true)
    }

    func pdfSec() {
        let p = UIDocumentPickerViewController(forOpeningContentTypes: [UTType.pdf], asCopy: true)
        p.delegate = self
        p.allowsMultipleSelection = false
        present(p, animated: true)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
}

/// Cevabı bir kez verir; pencere hiç açılamadan yok olursa "hayır" der
final class TekCevap {
    private var f: ((Bool) -> Void)?
    init(_ f: @escaping (Bool) -> Void) { self.f = f }
    func ver(_ b: Bool) { let g = f; f = nil; g?(b) }
    deinit { f?(false) }
}
