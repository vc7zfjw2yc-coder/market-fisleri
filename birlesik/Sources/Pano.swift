import UIKit

/// Araç Ekranı paneli: aracın ekranını iPhone'da ve (bağlantı açıldıysa) PC'de gösterir, ayarlarını değiştirir.
/// PC'ye giden bilgi telefonda şifrelenir; anahtar yalnızca paylaşılan bağlantının içindedir.
final class Pano {
    static let ortak = Pano()
    static let sayfa = "https://raw.githack.com/vc7zfjw2yc-coder/market-fisleri/main/birlesik/pano/index.html"
    private let ud = UserDefaults.standard
    private var hatlar: [Mqtt] = []
    private var anahtar: PanoAnahtar?
    private var yerelIzle = Date.distantPast      // iPhone'daki panel açık
    private var uzakIzle = Date.distantPast       // PC'deki panel açık
    private var sonYayin = Date.distantPast
    private var kirli = false
    private var tekler: [String] = []             // son yayınlardaki tek kullanımlık sayılar: eski komut yeniden oynatılamaz
    private var gorulen: [String] = []
    private var bekleyen: [[String: Any]] = []    // araca gidecek komutlar
    private var bekleT: [String: Date] = [:]
    private var son: [String: Any]?               // {t, ekran, ok}
    private(set) var simgeIste = false
    /// Sayfaya verilecek JSON
    var goster: ((String) -> Void)?
    /// Düzeltme oranı telefonda tutulur
    var oranDegisti: ((Double) -> Void)?

    private init() {
        if let s = ud.string(forKey: "pano_son"), let d = s.data(using: .utf8) { son = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
        if let s = ud.string(forKey: "pano_anahtar") { anahtar = PanoAnahtar(metin: s) }
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.baglantiAyarla() }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in self?.baglantiAyarla() }
    }

    var link: String? { anahtar.map { Pano.sayfa + "#k=" + $0.metin } }

    /// PC bağlantısını açar; yeni: eski bağlantı geçersiz olur
    func linkAc(yeni: Bool) {
        if anahtar == nil || yeni {
            linkKapat()
            let a = PanoAnahtar.yeni()
            anahtar = a
            ud.set(a.metin, forKey: "pano_anahtar")
        }
        kirli = true
        baglantiAyarla()
        gosterYap()
    }

    func linkKapat() {
        // Sunucuda saklanan son bilgi de silinir
        if let a = anahtar {
            for m in hatlar {
                m.yayinla(a.konu + "/d", Data(), sakla: true)
                m.yayinla(a.konu + "/s", Data(), sakla: true)
            }
        }
        let eski = hatlar
        hatlar = []
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { eski.forEach { $0.kapat() } }
        anahtar = nil
        ud.removeObject(forKey: "pano_anahtar")
        tekler = []
        gosterYap()
    }

    /// Yolculukta ya da uygulama açıkken bağlı kalır
    func baglantiAyarla() {
        guard let a = anahtar, Yolculuk.ortak.aktif || UIApplication.shared.applicationState != .background else {
            hatlar.forEach { $0.kapat() }
            hatlar = []
            return
        }
        guard hatlar.isEmpty else { return }
        for u in Mqtt.sunucular {
            let m = Mqtt(dinle: [a.konu + "/k", a.konu + "/i"], adresler: [u])
            hatlar.append(m)
            m.baglandi = { [weak self] in
                self?.yayinla()
                self?.simgeYayinla()
            }
            m.geldi = { [weak self] k, d in self?.uzaktan(k, d) }
            m.ac()
        }
    }

    private func uzaktan(_ konu: String, _ d: Data) {
        guard let a = anahtar, d.count < 4000 else { return }
        let ek = String(konu.suffix(2))
        guard let v = a.ac(d, ek), let o = (try? JSONSerialization.jsonObject(with: v)) as? [String: Any] else { return }
        if ek == "/i" {
            let ilk = !izleniyor
            uzakIzle = Date()
            if ilk || Date().timeIntervalSince(sonYayin) > 15 { yayinla() }
            if ilk { AracEs.ortak.gonder(hemen: true) }
        } else if ek == "/k", let n = o["n"] as? String, tekler.contains(n) {
            uzakIzle = Date()
            komut(o)
        }
    }

    // MARK: AracEs ile

    var izleniyor: Bool { Date().timeIntervalSince(max(yerelIzle, uzakIzle)) < 45 }
    /// Araçtan ekran bilgisi istenecek mi: izleyen varsa her seferinde, yoksa PC için dakikada bir
    var iste: Bool { izleniyor || acele || son == nil || Date().timeIntervalSince(sonAlinan) > 50 }
    private var sonAlinan = Date.distantPast
    var siradaki: [String: Any]? {
        // Hedef evde yazılabilir: araca binilene kadar 3 saat bekler
        let eski = bekleyen.filter { k in
            guard let id = k["id"] as? String, let t = bekleT[id] else { return true }
            return Date().timeIntervalSince(t) > (k["ad"] as? String == "hedef" ? 3 * 3600 : 60)
        }.compactMap { $0["id"] as? String }
        bekleyen.removeAll { eski.contains($0["id"] as? String ?? "") }
        for id in eski {
            bekleT[id] = nil
            sonuc(id, "Araca ulaşılamadı, değiştirilmedi.")
        }
        return bekleyen.first
    }
    /// Sık denemeye değer komut var mı (bekleyen hedef için araç bütün ağda sürekli aranmasın)
    var acele: Bool {
        guard let id = siradaki?["id"] as? String, let t = bekleT[id] else { return false }
        return Date().timeIntervalSince(t) < 60
    }

    /// Telefonda seçilen yer araca gider; öncekini geçersiz kılar
    var hedefSonuc: ((String) -> Void)?       // boş: araca ulaştı
    func hedefGonder(_ y: [String: Any]) {
        let id = "hdf" + String(UUID().uuidString.prefix(12))
        let eski = bekleyen.filter { $0["ad"] as? String == "hedef" }.compactMap { $0["id"] as? String }
        bekleyen.removeAll { $0["ad"] as? String == "hedef" }
        eski.forEach { bekleT[$0] = nil }
        let k: [String: Any] = ["id": id, "ad": "hedef", "deger": y]
        bekleyen.append(k)
        bekleT[id] = Date()
        AracEs.ortak.gonder(hemen: true)
        // Yolculuk başlamamışsa kendiliğinden konuşulmaz; ilk yarım dakika birkaç kez dene
        for s in [2.5, 5, 9, 15, 25] {
            DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in
                if self?.bekleT[id] != nil { AracEs.ortak.gonder(hemen: true) }
            }
        }
    }

    func aractan(_ o: [String: Any]) {
        if let k = o["kmdOk"] as? [String: Any], let id = k["id"] as? String {
            bekleyen.removeAll { $0["id"] as? String == id }
            bekleT[id] = nil
            sonuc(id, k["mesaj"] as? String ?? "")
        }
        guard let e = o["ekran"] as? [String: Any] else { return }
        sonAlinan = Date()
        var s = son ?? [:]
        s["ekran"] = e
        s["t"] = Int(Date().timeIntervalSince1970 * 1000)
        son = s
        simgeIste = (e["simge"] as? NSNumber)?.intValue != (ud.object(forKey: "pano_simge_no") as? NSNumber)?.intValue
        kirli = true
        sakla()
        gosterYap()
        if izleniyor || Date().timeIntervalSince(sonYayin) > 55 { yayinla() }
    }

    func simgeler(_ l: [String]) {
        simgeIste = false
        guard let e = son?["ekran"] as? [String: Any], let v = try? JSONSerialization.data(withJSONObject: l), let t = String(data: v, encoding: .utf8) else { return }
        ud.set(t, forKey: "pano_simge")
        ud.set((e["simge"] as? NSNumber)?.intValue ?? 0, forKey: "pano_simge_no")
        simgeYayinla()
        gosterYap(simge: true)
    }

    /// Araca artık ulaşılamıyor: son hâli PC'ye yolla
    func kapandi() { if kirli { yayinla() } }

    // MARK: Komutlar

    func yerelKomut(_ o: [String: Any]) { komut(o) }
    func yerelBak() {
        let ilk = Date().timeIntervalSince(yerelIzle) > 45
        yerelIzle = Date()
        if ilk { gosterYap(simge: true) }
        AracEs.ortak.gonder(hemen: true)
    }

    private func komut(_ o: [String: Any]) {
        guard let id = o["id"] as? String, id.count <= 40, let ad = o["ad"] as? String, !gorulen.contains(id) else { return }
        gorulen.append(id)
        if gorulen.count > 60 { gorulen.removeFirst(20) }
        if ad == "oran" {
            guard let v = (o["deger"] as? NSNumber)?.doubleValue, v >= 0.9, v <= 1.15 else { sonuc(id, "Oran 0,900 ile 1,150 arasında olmalı."); return }
            AracEs.ortak.oranDegistir(v)
            oranDegisti?(v)
            sonuc(id, "")
            return
        }
        guard ["km", "sinir", "canli", "kuzey", "balon", "acilis", "yolBitir", "dokun"].contains(ad), bekleyen.count < 5 else { return }
        var k: [String: Any] = ["id": id, "ad": ad]
        if let d = o["deger"] { k["deger"] = d }
        bekleyen.append(k)
        bekleT[id] = Date()
        AracEs.ortak.gonder(hemen: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 62) { [weak self] in _ = self?.siradaki }
    }

    private func sonuc(_ id: String, _ mesaj: String) {
        if id.hasPrefix("hdf") { hedefSonuc?(mesaj); return }
        var s = son ?? [:]
        s["ok"] = ["id": id, "mesaj": mesaj]
        son = s
        gosterYap()
        yayinla()
    }

    // MARK: Yayın

    private func sakla() {
        guard let s = son, let v = try? JSONSerialization.data(withJSONObject: s) else { return }
        ud.set(String(data: v, encoding: .utf8), forKey: "pano_son")
    }

    private func yayinla() {
        guard let a = anahtar, hatlar.contains(where: { $0.bagli }), var s = son else { return }
        let n = UUID().uuidString
        s["n"] = n
        guard let v = try? JSONSerialization.data(withJSONObject: s), let k = a.kapat(v, "/d") else { return }
        tekler.append(n)
        if tekler.count > 40 { tekler.removeFirst() }
        sonYayin = Date()
        kirli = false
        hatlar.forEach { $0.yayinla(a.konu + "/d", k, sakla: true) }
    }

    private func simgeYayinla() {
        guard let a = anahtar, let s = ud.string(forKey: "pano_simge"), let k = a.kapat(Data(s.utf8), "/s") else { return }
        hatlar.forEach { $0.yayinla(a.konu + "/s", k, sakla: true) }
    }

    func gosterYap(simge: Bool = false) {
        var o: [String: Any] = son ?? [:]
        o["link"] = link ?? ""
        o["yerel"] = true
        if simge, let s = ud.string(forKey: "pano_simge"), let d = s.data(using: .utf8), let l = try? JSONSerialization.jsonObject(with: d) { o["simge"] = l }
        if let v = try? JSONSerialization.data(withJSONObject: o), let t = String(data: v, encoding: .utf8) { goster?(t) }
    }
}
