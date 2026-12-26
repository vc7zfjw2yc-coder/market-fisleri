import Foundation

/// Biten yolculukların rotaları: her yolculuk ayrı küçük dosya (nokta başına 12 bayt).
/// Eskiden hepsi UserDefaults'taydı; tasi() onları dosyaya geçirir, doğrulamadan eskisini silmez.
struct RotaDepo {
    let klasor: URL
    private let fm = FileManager.default

    init(klasor: URL? = nil) {
        self.klasor = klasor ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("rotalar", isDirectory: true)
        try? fm.createDirectory(at: self.klasor, withIntermediateDirectories: true)
    }

    private func dosya(_ b: Int) -> URL { klasor.appendingPathComponent("\(b).rota") }

    @discardableResult
    func yaz(_ b: Int, _ p: [Double], _ t: [Double]) -> Bool {
        let n = p.count / 2, zaman = t.count == n
        var d = Data(capacity: 4 + n * 12)
        func ekle(_ v: Double) {
            let i = v.isFinite ? Int32(max(-2_000_000_000, min(2_000_000_000, v.rounded()))) : 0
            withUnsafeBytes(of: i.littleEndian) { d.append(contentsOf: $0) }
        }
        ekle(zaman ? 1 : 0)
        for i in 0..<n {
            ekle(p[2 * i] * 1e6)
            ekle(p[2 * i + 1] * 1e6)
            ekle(zaman ? (t[i] - Double(b)) * 10 : 0)
        }
        // Telefon kilitliyken de yazılabilsin
        return (try? d.write(to: dosya(b), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }

    func oku(_ b: Int) -> (p: [Double], t: [Double])? {
        guard let d = try? Data(contentsOf: dosya(b)), d.count >= 4, (d.count - 4) % 12 == 0 else { return nil }
        let a = [UInt8](d)
        func al(_ i: Int) -> Double {
            Double(Int32(bitPattern: UInt32(a[i]) | UInt32(a[i + 1]) << 8 | UInt32(a[i + 2]) << 16 | UInt32(a[i + 3]) << 24))
        }
        var p: [Double] = [], t: [Double] = []
        let zaman = al(0) == 1
        for i in stride(from: 4, to: a.count, by: 12) {
            p.append(al(i) / 1e6)
            p.append(al(i + 4) / 1e6)
            if zaman { t.append(al(i + 8) / 10 + Double(b)) }
        }
        return (p, t)
    }

    func sil(_ b: Int) { try? fm.removeItem(at: dosya(b)) }

    func tasi(_ ud: UserDefaults) {
        guard let r = ud.dictionary(forKey: "trip_rotalar") as? [String: [Double]] else { return }
        let z = (ud.dictionary(forKey: "trip_rotazaman") as? [String: [Double]]) ?? [:]
        for (k, p) in r {
            guard let b = Int(k) else { continue }
            guard yaz(b, p, z[k] ?? []), let g = oku(b), g.p.count == p.count / 2 * 2 else { return }   // sonraki açılışta yeniden dener
        }
        ud.removeObject(forKey: "trip_rotalar")
        ud.removeObject(forKey: "trip_rotazaman")
    }
}
