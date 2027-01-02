import UIKit

/// PC'deki Araç Panosu penceresi: kalan yol, yakıt, aylık rakamlar ve günler. PC'nin gösterdiği karekod okununca bağlanır
/// (araclarim://pc?k=…). Bilgi telefonda şifrelenir; anahtar yalnız karekodda ve bu telefondadır. Yönetici: Ali Kıyak
final class PcPano {
    static let ortak = PcPano()
    private static let ek = "/w"
    private let ud = UserDefaults.standard
    private var hatlar: [Mqtt] = []
    private var anahtar: PanoAnahtar?
    private var bekle: DispatchWorkItem?
    /// Araçlarım'ın PC penceresi de aynı anahtarı kullanır (PcTam)
    var anahtari: PanoAnahtar? { anahtar }
    private var sonGiden = ""
    private var arka: UIBackgroundTaskIdentifier = .invalid

    private init() {
        anahtar = ud.string(forKey: "pcpano_anahtar").flatMap { PanoAnahtar(metin: $0) }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.gonder(hemen: false) }
    }

    /// Fatura Takip'in hesapladığı rakamlar; PC bağlı olmasa da saklanır, bağlanınca hemen gitsin
    private var bilgi: [String: Int] {
        get { ud.dictionary(forKey: "pcpano_bilgi") as? [String: Int] ?? [:] }
        set { ud.set(newValue, forKey: "pcpano_bilgi") }
    }
    private func koy(_ d: [String: Int?]) {
        var b = bilgi
        for (k, v) in d { b[k] = v }
        guard b != bilgi else { return }
        bilgi = b
        gonder(hemen: false)
    }
    func gunler(_ g: [Int]) { if g.count == 3 { koy(["mu": g[0], "si": g[1], "ks": g[2]]) } }
    func bakim(_ gun: Int, _ km: Int?, _ litre: Int?, _ yuzde: Int?) { koy(["bg": gun, "bk": km, "lt": litre, "yz": yuzde]) }
    func yakit(_ d: (String) -> Int) { koy(["kalan": d("kalan"), "km": d("km"), "tl": d("tl"), "dolum": d("dolum"), "gun": d("gun")]) }

    /// Değişmeyen bilgi uygulama her açıldığında yeniden gitmez
    func gonder(hemen: Bool) {
        guard anahtar != nil, !bilgi.isEmpty else { return }
        bekle?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.yolla(zorla: hemen) }
        bekle = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (hemen ? 0.2 : 2), execute: w)
    }
    private func yolla(zorla: Bool) {
        guard let a = anahtar else { return }
        let b = bilgi, ozet = b.sorted { $0.key < $1.key }.map { "\($0.key)\($0.value)" }.joined(separator: ",")
        guard zorla || ozet != sonGiden else { return }
        var o: [String: Any] = b
        o["t"] = Int64(Date().timeIntervalSince1970 * 1000)
        guard let d = try? JSONSerialization.data(withJSONObject: o), let s = a.kapat(d, PcPano.ek) else { return }
        yayinla(a, s) { [weak self] in self?.sonGiden = ozet }
    }
    /// Kısa bağlantı: bırakır ve kapanır; sunucu son bilgiyi şifreli saklar, PC sonra açılsa da alır
    private func yayinla(_ a: PanoAnahtar, _ d: Data, _ tamam: @escaping () -> Void = {}) {
        hatlar.forEach { $0.kapat() }
        var yeni: [Mqtt] = []
        for u in Mqtt.sunucular {
            let m = Mqtt(dinle: [], adresler: [u])
            m.baglandi = { [weak m] in m?.yayinla(a.konu + PcPano.ek, d, sakla: true); tamam() }
            m.ac()
            yeni.append(m)
        }
        hatlar = yeni
        if arka == .invalid { arka = UIApplication.shared.beginBackgroundTask { [weak self] in self?.birak() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 14) { [weak self] in
            yeni.forEach { $0.kapat() }
            guard let self = self, self.hatlar.first === yeni.first else { return }
            self.hatlar = []
            self.birak()
        }
    }
    private func birak() {
        guard arka != .invalid else { return }
        UIApplication.shared.endBackgroundTask(arka)
        arka = .invalid
    }

    // MARK: karekod

    /// true: bağlantı PC panosunundu
    func url(_ u: URL) -> Bool {
        guard u.scheme == "araclarim", u.host?.lowercased() == "pc" else { return false }
        let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let k = q.first { $0.name == "k" }?.value ?? "", tam = q.contains { $0.name == "tam" }
        // uygulama yeni açılıyorsa ekran hazır olsun
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if tam { self.tamSor(k) } else { self.sor(k) } }
        return true
    }
    private func sor(_ k: String) {
        guard let a = PanoAnahtar(metin: k) else { uyar("Karekod okunamadı", "PC'deki karekodu yeniden okut."); return }
        let ayni = anahtar?.konu == a.konu
        let s = UIAlertController(title: ayni ? "PC zaten bağlı" : "PC'deki araç panosuna bağlansın mı?",
                                  message: ayni ? "Bilgiler yeniden gönderilebilir ya da bağlantı kesilebilir. Kesersen Araçlarım PC'de de güncellenmez." : "Kalan yol, yakıt, aylık km ve masraf, muayene, sigorta ve bakım günleri PC'ye şifreli gider. Yalnız kendi PC'nin karekodunu onayla.",
                                  preferredStyle: .alert)
        if ayni { s.addAction(UIAlertAction(title: "Bağlantıyı kes", style: .destructive) { _ in self.kes() }) }
        s.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        s.addAction(UIAlertAction(title: ayni ? "Yeniden gönder" : "Bağla", style: .default) { _ in self.bagla(a) })
        goster(s)
    }
    /// Bütün kayıtların PC'de açılması ayrıca sorulur
    private func tamSor(_ k: String) {
        guard let a = PanoAnahtar(metin: k) else { uyar("Karekod okunamadı", "PC'deki karekodu yeniden okut."); return }
        let s = UIAlertController(title: "Araçlarım PC'de açılsın mı?",
                                  message: "Faturalar, araç ve yolculuklar, market fişleri, vardiyalar ve ilaçlar PC'ye gider, PC'de değişen buraya gelir. İnternetten şifreli geçer, şifreyi yalnız telefonun ve PC'n açar. Yalnız kendi PC'nin karekodunu onayla.",
                                  preferredStyle: .alert)
        s.addAction(UIAlertAction(title: "Vazgeç", style: .cancel))
        s.addAction(UIAlertAction(title: "Aç", style: .default) { _ in
            if self.anahtar?.konu != a.konu { PcTam.ortak.kapat(); self.bagla(a, sessiz: true) }
            PcTam.ortak.ac()
            self.uyar("PC'de açılıyor", "Araçlarım'ı birkaç saniye açık tut. PC'de yaptığın değişiklik, Araçlarım telefonda açıkken geçer.")
        })
        goster(s)
    }
    private func bagla(_ a: PanoAnahtar, sessiz: Bool = false) {
        if !sessiz, anahtar != nil, anahtar?.konu != a.konu { PcTam.ortak.kapat() }
        if let e = anahtar, e.konu != a.konu { yayinla(e, Data()) }   // eski PC'nin sunucuda kalan bilgisi silinir
        let gecis = anahtar != nil && anahtar?.konu != a.konu
        anahtar = a
        ud.set(a.metin, forKey: "pcpano_anahtar")
        sonGiden = ""
        if sessiz { gonder(hemen: true); return }
        if bilgi.isEmpty { uyar("PC bağlandı", "Fatura Takip'i bir kez aç, rakamlar PC'ye gider."); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (gecis ? 6 : 0)) { self.gonder(hemen: true) }
        uyar("PC bağlandı", "Bilgiler birkaç saniye içinde PC'de görünür. Bundan sonra Fatura Takip açıldıkça kendiliğinden yenilenir.")
    }
    private func kes() {
        PcTam.ortak.kapat()
        if let a = anahtar { yayinla(a, Data()) }
        anahtar = nil
        ud.removeObject(forKey: "pcpano_anahtar")
        uyar("Bağlantı kesildi", "PC'ye artık bilgi gitmez.")
    }
    private func uyar(_ b: String, _ m: String) {
        let s = UIAlertController(title: b, message: m, preferredStyle: .alert)
        s.addAction(UIAlertAction(title: "Tamam", style: .default))
        goster(s)
    }
    private func goster(_ s: UIAlertController) {
        let w = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first
        var v = w?.rootViewController
        while let p = v?.presentedViewController, !p.isBeingDismissed { v = p }
        v?.present(s, animated: true)
    }
}
