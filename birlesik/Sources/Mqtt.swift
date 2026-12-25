import CryptoKit
import Foundation

/// Panel anahtarı: 32 rastgele bayt. Konu adı ve şifre bundan türetilir; sunucu ikisini de çözemez.
struct PanoAnahtar {
    let ham: Data
    let konu: String
    private let sifre: SymmetricKey

    init(_ h: Data) {
        ham = h
        konu = "arck/" + SHA256.hash(data: h + Data("konu".utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        sifre = SymmetricKey(data: Data(SHA256.hash(data: h + Data("sifre".utf8))))
    }
    static func yeni() -> PanoAnahtar { PanoAnahtar(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) }
    init?(metin: String) {
        var s = metin.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s), d.count == 32 else { return nil }
        self.init(d)
    }
    var metin: String {
        ham.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    /// 12 bayt nonce + şifreli metin + 16 bayt etiket. Konu eki de doğrulanır, bir konunun mesajı ötekine taşınamaz.
    func kapat(_ d: Data, _ ek: String) -> Data? { try? AES.GCM.seal(d, using: sifre, authenticating: Data(ek.utf8)).combined }
    func ac(_ d: Data, _ ek: String) -> Data? {
        guard let k = try? AES.GCM.SealedBox(combined: d) else { return nil }
        return try? AES.GCM.open(k, using: sifre, authenticating: Data(ek.utf8))
    }
}

/// Küçük MQTT 3.1.1 istemcisi (WebSocket, QoS 0). Ana iş parçacığında kullanılır.
final class Mqtt {
    static let sunucular = ["wss://broker.emqx.io:8084/mqtt", "wss://broker.hivemq.com:8884/mqtt", "wss://mqtt.eclipseprojects.io:443/mqtt"]
    private let adresler: [String]
    private let dinle: [String]
    private var sira = 0
    private var is_: URLSessionWebSocketTask?
    private var tampon = Data()
    private var nabiz: Timer?
    private var sonGelen = Date()
    private var dur = true
    private(set) var bagli = false
    static var gunluk: ((String) -> Void)?       // yalnızca deneme için
    var baglandi: (() -> Void)?
    var geldi: ((String, Data) -> Void)?
    private lazy var oturum: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 90
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    init(dinle: [String], adresler: [String] = Mqtt.sunucular) { self.dinle = dinle; self.adresler = adresler }

    func ac() {
        guard dur else { return }
        dur = false
        baglan()
    }
    func kapat() {
        dur = true
        temizle()
    }

    private func temizle() {
        nabiz?.invalidate()
        nabiz = nil
        bagli = false
        tampon = Data()
        let t = is_
        is_ = nil
        t?.cancel(with: .goingAway, reason: nil)
    }

    private func koptu(_ t: URLSessionWebSocketTask) {
        guard is_ === t else { return }
        temizle()
        sira = (sira + 1) % adresler.count
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self = self, !self.dur, self.is_ == nil else { return }
            self.baglan()
        }
    }

    private func baglan() {
        guard let u = URL(string: adresler[sira]) else { return }
        let t = oturum.webSocketTask(with: u, protocols: ["mqtt"])
        is_ = t
        t.maximumMessageSize = 2_000_000
        t.resume()
        oku(t)
        let kimlik = "arc" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(18)
        var g = metin("MQTT")
        g.append(contentsOf: [4, 2, 0, 60])              // sürüm 3.1.1, temiz oturum, 60 sn
        g.append(metin(String(kimlik)))
        yolla(t, 0x10, g)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let self = self, self.is_ === t, !self.bagli else { return }
            self.koptu(t)
        }
    }

    func yayinla(_ konu: String, _ d: Data, sakla: Bool) {
        guard bagli, let t = is_ else { return }
        yolla(t, sakla ? 0x31 : 0x30, metin(konu) + d)
    }

    private func metin(_ s: String) -> Data {
        let b = Data(s.utf8)
        return Data([UInt8(b.count >> 8), UInt8(b.count & 255)]) + b
    }

    private func yolla(_ t: URLSessionWebSocketTask, _ bas: UInt8, _ govde: Data) {
        var p = Data([bas])
        var n = govde.count
        repeat {
            var b = UInt8(n % 128)
            n /= 128
            if n > 0 { b |= 128 }
            p.append(b)
        } while n > 0
        p.append(govde)
        t.send(.data(p)) { [weak self] h in
            if let h = h { DispatchQueue.main.async { Mqtt.gunluk?("yollama \(h)"); self?.koptu(t) } }
        }
    }

    private func oku(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] r in
            DispatchQueue.main.async {
                guard let self = self, self.is_ === t else { return }
                switch r {
                case .success(.data(let d)):
                    Mqtt.gunluk?("gelen \(self.adresler[self.sira]) \(d.count) \(d.first ?? 0)")
                    self.sonGelen = Date()
                    self.tampon.append(d)
                    self.coz(t)
                    self.oku(t)
                case .success:
                    self.oku(t)
                case .failure(let h):
                    Mqtt.gunluk?("okuma \(self.adresler[self.sira]) \(h) \(t.closeCode.rawValue) \(String(describing: t.response))")
                    self.koptu(t)
                }
            }
        }
    }

    private func coz(_ t: URLSessionWebSocketTask) {
        while is_ === t {
            let b = [UInt8](tampon.prefix(5))
            guard b.count >= 2 else { return }
            var n = 0, carp = 1, i = 1
            while true {
                guard i < b.count else {
                    if b.count == 5 { koptu(t) }
                    return
                }
                n += Int(b[i] & 127) * carp
                carp *= 128
                i += 1
                if b[i - 1] & 128 == 0 { break }
            }
            guard tampon.count >= i + n else { return }
            let govde = Data(tampon.dropFirst(i).prefix(n))
            tampon = Data(tampon.dropFirst(i + n))
            paket(t, b[0], govde)
        }
    }

    private func paket(_ t: URLSessionWebSocketTask, _ bas: UInt8, _ g: Data) {
        let b = [UInt8](g)
        switch bas >> 4 {
        case 2:
            guard b.count >= 2, b[1] == 0 else { koptu(t); return }
            bagli = true
            sonGelen = Date()
            if !dinle.isEmpty {
                var s = Data([0, 1])
                for k in dinle { s.append(metin(k)); s.append(0) }
                yolla(t, 0x82, s)
            }
            let z = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                guard let self = self, self.is_ === t else { return }
                if Date().timeIntervalSince(self.sonGelen) > 75 { self.koptu(t) } else { self.yolla(t, 0xC0, Data()) }
            }
            RunLoop.main.add(z, forMode: .common)
            nabiz = z
            baglandi?()
        case 3:
            guard b.count >= 2 else { return }
            let u = Int(b[0]) << 8 | Int(b[1])
            let bas2 = 2 + u + ((bas >> 1) & 3 > 0 ? 2 : 0)
            guard b.count >= bas2, let k = String(bytes: b[2..<(2 + u)], encoding: .utf8) else { return }
            geldi?(k, Data(b[bas2...]))
        default:
            break
        }
    }
}
