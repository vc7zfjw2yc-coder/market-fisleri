import UIKit
import WebKit
import CryptoKit

/// Araçlarım'ın PC'deki penceresi: kayıtlar PC'ye şifreli gider, PC'de yapılan değişiklik telefona işlenir.
/// Telefon esastır; PC değişikliklerini sırayla yollar, telefon işlediği son sırayı bildirir (www/esit/esit.js). Yönetici: Ali Kıyak
final class PcTam {
    static let ortak = PcTam()
    /// Telefondan giden parçalar ve PC'den gelen sıra
    private static let gidis = "/t", gelis = "/b", parcaBoyu = 60_000
    private let ud = UserDefaults.standard
    weak var vc: AnaViewController?
    private var hatlar: [Mqtt] = []
    private var anahtar: PanoAnahtar?
    private var onde = false
    private var bekle: DispatchWorkItem?
    private var depo: String?                       // sayfaların son hâli
    private var parcalar: [Data] = []
    private var arka: UIBackgroundTaskIdentifier = .invalid
    private var gizli: WKWebView?, sirada: [String] = []
    private var sonOzet = "", sonAn = Date.distantPast

    var acik: Bool { ud.bool(forKey: "pctam") && PcPano.ortak.anahtari != nil }

    private init() {
        let n = NotificationCenter.default
        n.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.one() }
        n.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.arkaya() }
    }

    // MARK: aç, kapat

    func ac() {
        ud.set(true, forKey: "pctam")
        sonOzet = ""
        kes()
        one()
    }
    /// Bağlantı kesildi: sunucuda şifreli duran kayıtlar silinir
    func kapat() {
        guard ud.bool(forKey: "pctam") else { return }
        ud.set(false, forKey: "pctam")
        let eski = anahtar ?? PcPano.ortak.anahtari, n = max(parcalar.count, ud.integer(forKey: "pctam_parca"))
        kes()
        parcalar = []; depo = nil; sonOzet = ""
        guard let a = eski else { return }
        let l = Mqtt.sunucular.map { Mqtt(dinle: [], adresler: [$0]) }
        for m in l {
            m.baglandi = { [weak m] in
                for i in 0..<max(1, n) { m?.yayinla(a.konu + PcTam.gidis + "/\(i)", Data(), sakla: true) }
                m?.yayinla(a.konu + PcTam.gelis, Data(), sakla: true)
            }
            m.ac()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { l.forEach { $0.kapat() } }
    }

    private func kes() { hatlar.forEach { $0.kapat() }; hatlar = []; anahtar = nil }

    /// Uygulama öndeyken bağlı kalır: PC'deki değişiklik hemen gelir
    private func one() {
        onde = true
        guard acik, let a = PcPano.ortak.anahtari else { return }
        vc?.pcJs("window.pcBasla&&window.pcBasla()")
        guard hatlar.isEmpty || anahtar?.konu != a.konu else { return }
        kes()
        anahtar = a
        for u in Mqtt.sunucular {
            let m = Mqtt(dinle: [a.konu + PcTam.gelis], adresler: [u])
            m.geldi = { [weak self] _, d in
                guard let self = self, self.anahtar?.konu == a.konu, let v = a.ac(d, PcTam.gelis), let s = String(data: v, encoding: .utf8) else { return }
                self.pcden(s)
            }
            m.baglandi = { [weak self, weak m] in if let m = m { self?.parcaYolla(m) } }
            m.ac()
            hatlar.append(m)
        }
    }
    private func arkaya() {
        onde = false
        guard !hatlar.isEmpty else { return }
        if bekle != nil { bekle?.cancel(); gonder() }
        if arka == .invalid { arka = UIApplication.shared.beginBackgroundTask { [weak self] in self?.birak() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self = self else { return }
            if !self.onde { self.kes() }
            self.birak()
        }
    }
    private func birak() {
        guard arka != .invalid else { return }
        UIApplication.shared.endBackgroundTask(arka)
        arka = .invalid
    }

    // MARK: PC'den gelen

    private func pcden(_ s: String) {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]), let j = String(data: d, encoding: .utf8) else { return }
        vc?.pcJs("window.pcUygula&&window.pcUygula((\(j))[0])")
        bekleyenPc = s
    }
    /// Sayfa değişirse gelen sıra yeni sayfaya da verilir (işlenmişse sayfa kendisi atlar)
    private var bekleyenPc: String?

    /// Sayfadan gelen komutlar
    func komut(_ cmd: String, _ b: [String: Any]) {
        guard acik else { return }
        if cmd == "pcVar" {
            vc?.pcJs("window.pcBasla&&window.pcBasla()")
            if let s = bekleyenPc { pcden(s) }
        }
        if cmd == "pcDepo", let s = b["data"] as? String {
            depo = s
            let c = b["c"] as? [String] ?? []
            tazele(c)
            bekle?.cancel()
            let w = DispatchWorkItem { [weak self] in self?.bekle = nil; self?.gonder() }
            bekle = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (c.isEmpty ? 1 : 0.1), execute: w)
        }
    }

    // MARK: PC'ye giden

    private func gonder() {
        bekle = nil
        guard acik, let a = PcPano.ortak.anahtari, let s = depo, let d = s.data(using: .utf8),
              var o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        let y = Yolculuk.ortak
        if let v = vc?.gecmisJSON(y).data(using: .utf8), let g = try? JSONSerialization.jsonObject(with: v) { o["yol"] = ["toplam": y.toplam, "gecmis": g] as [String: Any] }
        guard let sabit = try? JSONSerialization.data(withJSONObject: o, options: .sortedKeys) else { return }
        let ozet = SHA256.hash(data: sabit).map { String(format: "%02x", $0) }.joined()
        // değişmeyen kayıt uygulama her açıldığında yeniden gitmez
        guard ozet != sonOzet || Date().timeIntervalSince(sonAn) > 3600 else { return }
        let t = UInt64(Date().timeIntervalSince1970 * 1000)
        o["t"] = t
        guard let j = try? JSONSerialization.data(withJSONObject: o), let z = try? (j as NSData).compressed(using: .zlib) as Data else { return }
        // parça: 8 bayt an, sıra, adet, içerik
        let n = max(1, (z.count + PcTam.parcaBoyu - 1) / PcTam.parcaBoyu)
        guard n < 200 else { return }
        var p: [Data] = []
        for i in 0..<n {
            var x = Data((0..<8).map { UInt8(truncatingIfNeeded: t >> (UInt64(7 - $0) * 8)) })
            x.append(contentsOf: [UInt8(i), UInt8(n)])
            x.append(z.subdata(in: (i * PcTam.parcaBoyu)..<min(z.count, (i + 1) * PcTam.parcaBoyu)))
            guard let c = a.kapat(x, PcTam.gidis) else { return }
            p.append(c)
        }
        parcalar = p
        ud.set(max(n, ud.integer(forKey: "pctam_parca")), forKey: "pctam_parca")
        sonOzet = ozet; sonAn = Date()
        for m in hatlar where m.bagli { parcaYolla(m) }
    }
    private func parcaYolla(_ m: Mqtt) {
        guard let a = anahtar else { return }
        for (i, d) in parcalar.enumerated() { m.yayinla(a.konu + PcTam.gidis + "/\(i)", d, sakla: true) }
    }

    // MARK: hatırlatmalar

    /// PC'den değişen kaydın hatırlatması sayfası açılınca kurulur: sayfa görünmeden bir kez açılır
    private func tazele(_ c: [String]) {
        for k in c {
            let s = k.hasPrefix("vardiya") ? "vardiya" : k == "ilac_v1" ? "ilac" : k.hasPrefix("dogalgaz") || k.hasPrefix("dg_car_") ? "fatura" : ""
            if !s.isEmpty, !sirada.contains(s) { sirada.append(s) }
        }
        if gizli == nil { sonraki() }
    }
    private func sonraki() {
        guard !sirada.isEmpty, let v = vc, let ana = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "www") else { gizli = nil; return }
        let s = sirada.removeFirst()
        // ekrandaki sayfa zaten kendisi yenilenir
        if v.pcSayfa.contains("/\(s)/") { sonraki(); return }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        let al = PcArka(v)
        cfg.userContentController.add(al, name: "vardiya")
        cfg.userContentController.add(al, name: "fis")
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
        gizli = w
        w.loadFileURL(ana.deletingLastPathComponent().appendingPathComponent("\(s)/index.html"), allowingReadAccessTo: ana.deletingLastPathComponent())
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            w.evaluateJavaScript("try{sendAlarms()}catch(e){};try{esle()}catch(e){};try{nativeSync()}catch(e){};1", completionHandler: nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                w.configuration.userContentController.removeAllScriptMessageHandlers()
                self?.gizli = nil
                self?.sonraki()
            }
        }
    }
}

/// Görünmeyen sayfadan yalnız hatırlatma ve özet komutları geçer
final class PcArka: NSObject, WKScriptMessageHandler {
    private weak var v: AnaViewController?
    init(_ v: AnaViewController) { self.v = v; super.init() }
    func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let b = m.body as? [String: Any], let c = b["cmd"] as? String, ["alarms", "hatirlat", "odeme", "ozet", "ilac"].contains(c) else { return }
        v?.userContentController(u, didReceive: m)
    }
}
