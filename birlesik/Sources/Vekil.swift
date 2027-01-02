import Foundation
import Network
import UIKit

/// Araç Ekranı'ndaki YouTube için internet geçidi (HTTP CONNECT).
/// Yalnızca eşleşmiş araç ekranından gelen ve yalnızca YouTube'un kullandığı adreslere giden bağlantıları geçirir;
/// içerik uçtan uca şifrelidir, burada okunmaz.
final class Vekil {
    static let ortak = Vekil()
    static let kapi: UInt16 = 47812
    private static let izinli = ["youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com", "ytimg.com", "ggpht.com",
                                 "google.com", "google.com.tr", "gstatic.com", "googleapis.com", "googleusercontent.com",
                                 "doubleclick.net", "googlesyndication.com", "googleadservices.com",
                                 // Yandex Harita ekranı
                                 "yandex.com.tr", "yandex.com", "yandex.net", "yandex.ru", "yandex.st", "yastatic.net"]
    private let q = DispatchQueue(label: "vekil")
    private var dinleyici: NWListener?

    private init() {
        // Uygulama askıya alınınca dinleyici ölebilir: öne gelince yeniden kur
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.q.async {
                guard let d = self.dinleyici else { return }
                self.dinleyici = nil
                d.cancel()
                self.kur()
            }
        }
    }

    func hazirla() { q.async { if self.dinleyici == nil { self.kur() } } }

    private func kur() {
        let p = NWParameters.tcp
        p.allowLocalEndpointReuse = true
        p.prohibitedInterfaceTypes = [.cellular]
        guard let kapi = NWEndpoint.Port(rawValue: Vekil.kapi), let d = try? NWListener(using: p, on: kapi) else { return }
        d.stateUpdateHandler = { [weak self, weak d] st in
            if case .failed = st {
                d?.cancel()
                if let self = self, self.dinleyici === d { self.dinleyici = nil }
            }
        }
        d.newConnectionHandler = { [weak self] b in self?.gelen(b) }
        dinleyici = d
        d.start(queue: q)
    }

    private func aractanMi(_ b: NWConnection) -> Bool {
        guard case let .hostPort(host, _) = b.endpoint, let a = UserDefaults.standard.string(forKey: "es_adres"), !a.isEmpty else { return false }
        let s = String("\(host)".split(separator: "%").first ?? "")
        return s == a || s.hasSuffix(":" + a)
    }

    private func gelen(_ b: NWConnection) {
        guard aractanMi(b) else { b.cancel(); return }
        b.start(queue: q)
        q.asyncAfter(deadline: .now() + 15) { if b.state != .ready { b.cancel() } }
        basligiOku(b, Data())
    }

    private func basligiOku(_ b: NWConnection, _ once: Data) {
        b.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, son, hata in
            guard let self = self else { b.cancel(); return }
            let hepsi = once + (d ?? Data())
            guard let bitis = hepsi.range(of: Data([13, 10, 13, 10])) else {
                if son || hata != nil || hepsi.count > 16384 { b.cancel() } else { self.basligiOku(b, hepsi) }
                return
            }
            let ilk = String(decoding: hepsi[hepsi.startIndex..<bitis.lowerBound], as: UTF8.self).components(separatedBy: "\r\n").first ?? ""
            self.baglan(b, ilk, Data(hepsi[bitis.upperBound...]))
        }
    }

    private func reddet(_ b: NWConnection, _ kod: String) {
        b.send(content: Data("HTTP/1.1 \(kod)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in b.cancel() })
    }

    private func baglan(_ b: NWConnection, _ satir: String, _ artan: Data) {
        let p = satir.split(separator: " ")
        guard p.count >= 2, p[0] == "CONNECT" else { reddet(b, "405 Method Not Allowed"); return }
        let hp = p[1].split(separator: ":")
        guard hp.count == 2, hp[1] == "443" else { reddet(b, "403 Forbidden"); return }
        let host = hp[0].lowercased()
        guard Vekil.izinli.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { reddet(b, "403 Forbidden"); return }
        let u = NWConnection(host: NWEndpoint.Host(host), port: 443, using: .tcp)
        var acildi = false
        u.stateUpdateHandler = { [weak self] st in
            switch st {
            case .ready:
                guard !acildi, let self = self else { return }
                acildi = true
                b.send(content: Data("HTTP/1.1 200 Connection established\r\n\r\n".utf8), completion: .contentProcessed { h in
                    if h != nil { b.cancel(); u.cancel(); return }
                    if !artan.isEmpty { u.send(content: artan, completion: .contentProcessed { _ in }) }
                    self.aktar(b, u)
                    self.aktar(u, b)
                })
            case .failed:
                if acildi { b.cancel() } else { acildi = true; self?.reddet(b, "502 Bad Gateway") }
                u.cancel()
            default:
                break
            }
        }
        u.start(queue: q)
        q.asyncAfter(deadline: .now() + 15) { [weak self] in
            if !acildi { acildi = true; self?.reddet(b, "504 Gateway Timeout"); u.cancel() }
        }
    }

    /// Bir yönde aktarır; karşı taraf yazmayı bitirmeden yenisini okumaz
    private func aktar(_ x: NWConnection, _ y: NWConnection) {
        x.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, son, hata in
            if let d = d, !d.isEmpty {
                y.send(content: d, completion: .contentProcessed { h in
                    if h != nil || son || hata != nil { x.cancel(); y.cancel() } else { self?.aktar(x, y) }
                })
            } else if son || hata != nil {
                x.cancel(); y.cancel()
            } else {
                self?.aktar(x, y)
            }
        }
    }
}
