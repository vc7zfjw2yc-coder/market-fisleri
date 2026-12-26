import UIKit
import Security

/// TomTom trafiği: yolların renkleri ve olaylar (Araç Ekranı'nın haritası için). Anahtarı kullanıcı girer, yalnızca telefonun anahtarlığında durur.
final class Trafik {
    static let ortak = Trafik()
    static let Z = 16
    private let oturum: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        c.httpMaximumConnectionsPerHost = 3
        return URLSession(configuration: c)
    }()
    private var bekle = Date.distantPast       // anahtar reddedildiyse ya da kota dolduysa ara ver
    private var mesgul = false
    private(set) var anahtar: String?

    private init() { anahtar = Self.oku() }
    var acik: Bool { anahtar != nil && Date() > bekle }

    // MARK: Anahtar

    private static let kayit: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "tomtom", kSecAttrAccount as String: "anahtar"]

    private static func oku() -> String? {
        var q = kayit
        q[kSecReturnData as String] = true
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data, let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    /// Boşsa siler. Kaydedilemediyse false
    @discardableResult
    func kaydet(_ s: String) -> Bool {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(Self.kayit as CFDictionary)
        bekle = .distantPast
        guard !s.isEmpty else { anahtar = nil; return true }
        guard s.count >= 16, s.count <= 200, s.range(of: "^[A-Za-z0-9_.-]+$", options: .regularExpression) != nil else { anahtar = nil; return false }
        var q = Self.kayit
        q[kSecValueData as String] = Data(s.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let t = SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        anahtar = t ? s : nil
        return t
    }

    /// Kısa bir istekle dener: sonuç yazısı ana iş parçacığında
    func dene(_ cb: @escaping (Bool, String) -> Void) {
        guard let k = anahtar else { cb(false, ""); return }
        let bit: (Bool, String) -> Void = { a, b in DispatchQueue.main.async { cb(a, b) } }
        kod(Self.akis(9688, 6223, 14, k)) { c in     // Ankara, Kızılay
            guard c == 200 else {
                bit(false, c == 0 ? "TomTom'a ulaşılamadı, internete bak." : c == 403 || c == 401 ? "TomTom anahtarı kabul etmedi. Doğru kopyalandı mı, Traffic ürünü seçili mi bak." : c == 429 ? "Anahtarın kotası dolmuş." : "TomTom hata verdi (\(c)).")
                return
            }
            self.kod(YolBul.tomtomAdresi(39.933, 32.825, nil, 39.922, 32.8511, k)) { y in
                bit(true, y == 200 ? "Çalışıyor: yol renkleri ve trafiğe göre süre açık." : "Yol renkleri çalışıyor. Trafiğe göre süre için anahtarda Routing ürünü de seçili olmalı (\(y)).")
            }
        }
    }

    private func kod(_ u: URL, _ cb: @escaping (Int) -> Void) {
        oturum.dataTask(with: u) { _, r, _ in cb((r as? HTTPURLResponse)?.statusCode ?? 0) }.resume()
    }

    // MARK: Karolar

    private static func akis(_ x: Int, _ y: Int, _ z: Int, _ k: String) -> URL {
        URL(string: "https://api.tomtom.com/traffic/map/4/tile/flow/relative0/\(z)/\(x)/\(y).png?key=\(k)&tileSize=256")!
    }
    private static func olay(_ x: Int, _ y: Int, _ k: String) -> URL {
        URL(string: "https://api.tomtom.com/traffic/map/4/tile/incidents/s0/\(Z)/\(x)/\(y).png?key=\(k)&t=-1&tileSize=256")!
    }

    private func al(_ u: URL, _ cb: @escaping (UIImage?) -> Void) {
        oturum.dataTask(with: u) { [weak self] d, r, _ in
            let c = (r as? HTTPURLResponse)?.statusCode ?? 0
            if c == 401 || c == 403 || c == 429 { DispatchQueue.main.async { self?.bekle = Date().addingTimeInterval(900) } }
            cb(c == 200 ? d.flatMap { UIImage(data: $0) } : nil)
        }.resume()
    }

    /// "x_y" (yakınlık 16): akış ile olayları tek resimde birleştirir. Gelen {ad: png}; hiçbiri gelmediyse nil
    func karolar(_ l: [String], _ cb: @escaping ([String: String]?) -> Void) {
        guard acik, !mesgul, let k = anahtar else { return }
        let adlar = l.filter { $0.range(of: "^[0-9]{1,5}_[0-9]{1,5}$", options: .regularExpression) != nil }.prefix(6)
        guard !adlar.isEmpty else { return }
        mesgul = true
        var akislar: [String: UIImage] = [:], olaylar: [String: UIImage] = [:]
        let g = DispatchGroup()
        for ad in adlar {
            let p = ad.split(separator: "_").compactMap { Int($0) }
            g.enter()
            al(Self.akis(p[0], p[1], Self.Z, k)) { i in DispatchQueue.main.async { akislar[ad] = i; g.leave() } }
            g.enter()
            al(Self.olay(p[0], p[1], k)) { i in DispatchQueue.main.async { olaylar[ad] = i; g.leave() } }
        }
        g.notify(queue: .main) { [weak self] in
            self?.mesgul = false
            var s: [String: String] = [:]
            let b = UIGraphicsImageRendererFormat()
            b.scale = 1
            b.opaque = false
            for (ad, i) in akislar {
                let r = CGRect(x: 0, y: 0, width: 256, height: 256)
                s[ad] = UIGraphicsImageRenderer(size: r.size, format: b).pngData { _ in
                    i.draw(in: r)
                    olaylar[ad]?.draw(in: r)
                }.base64EncodedString()
            }
            cb(s.isEmpty ? nil : s)
        }
    }
}
