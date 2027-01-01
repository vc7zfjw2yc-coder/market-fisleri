import Foundation

@_silgen_name("notify_register_check") private func nRegister(_ name: UnsafePointer<CChar>, _ token: UnsafeMutablePointer<Int32>) -> UInt32
@_silgen_name("notify_set_state") private func nSet(_ token: Int32, _ state: UInt64) -> UInt32
@_silgen_name("notify_get_state") private func nGet(_ token: Int32, _ state: UnsafeMutablePointer<UInt64>) -> UInt32
@_silgen_name("notify_post") private func nPost(_ name: UnsafePointer<CChar>) -> UInt32

/// Son yolculuğun çizgisi, km'si ve süresi Araçlarım'dan Kadran Atölyesi'ne telefonun içinde geçer (ParkKopru gibi), 13 sayıyla.
/// Her sayıda: sıra + 1 4 bit, yolculuk işareti 4 bit, bilgi 56 bit. Dosya iki uygulamada aynıdır. Yönetici: Ali Kıyak
enum RotaKopru {
    struct Yol: Equatable { var basla = 0, dakika = 0, km10 = 0, ilk = (0.0, 0.0), son = (0.0, 0.0), nokta: [(Int, Int)] = []
        static func == (a: Yol, b: Yol) -> Bool { a.basla == b.basla && a.dakika == b.dakika && a.km10 == b.km10 && a.ilk == b.ilk && a.son == b.son && a.nokta.count == b.nokta.count && zip(a.nokta, b.nokta).allSatisfy { $0 == $1 } }
    }
    static let ad = "com.alikiyak.aracrota", enCok = 40
    private static let token: [Int32] = (0..<13).map { i -> Int32 in var t: Int32 = -1; return nRegister(ad + "\(i)", &t) == 0 ? t : -1 }
    private static let bas: Double = 1_577_836_800   // 1 Ocak 2020

    static func sayilar(_ y: Yol) -> [UInt64] {
        let s = UInt64(y.basla % 16)
        func sar(_ i: Int, _ v: UInt64) -> UInt64 { UInt64(i + 1) << 60 | s << 56 | (v & 0xff_ffff_ffff_ffff) }
        func kis(_ v: Int, _ bit: Int) -> UInt64 { UInt64(max(0, min((1 << bit) - 1, v))) }
        func yer(_ p: (Double, Double)) -> UInt64 { kis(Int(((p.0 + 90) * 1e5).rounded()), 25) << 26 | kis(Int(((p.1 + 180) * 1e5).rounded()), 26) }
        let n = Array(y.nokta.prefix(enCok))
        var a = kis(y.basla, 24)
        a |= kis(y.dakika, 11) << 24
        a |= kis(y.km10, 14) << 35
        a |= kis(n.count, 6) << 49
        var o = [sar(0, a), sar(1, yer(y.ilk)), sar(2, yer(y.son))]
        for k in 0..<10 {
            var v: UInt64 = 0
            for j in 0..<4 where k * 4 + j < n.count {
                let p = n[k * 4 + j]
                v |= (kis(p.0, 7) << 7 | kis(p.1, 7)) << UInt64(j * 14)
            }
            o.append(sar(3 + k, v))
        }
        return o
    }
    static func coz(_ a: [UInt64]) -> Yol? {
        guard a.count == 13, let b = a.first, b >> 60 == 1 else { return nil }
        let s = b >> 56 & 15
        // yarısı yeni yarısı eski okunmuşsa bekle
        for (i, v) in a.enumerated() where v >> 60 != UInt64(i + 1) || v >> 56 & 15 != s { return nil }
        func yer(_ v: UInt64) -> (Double, Double) { (Double(v >> 26 & 0x1ff_ffff) / 1e5 - 90, Double(v & 0x3ff_ffff) / 1e5 - 180) }
        var y = Yol()
        y.basla = Int(b & 0xff_ffff); y.dakika = Int(b >> 24 & 0x7ff); y.km10 = Int(b >> 35 & 0x3fff)
        y.ilk = yer(a[1]); y.son = yer(a[2])
        let n = Int(b >> 49 & 63)
        for k in 0..<min(n, enCok) {
            let v = a[3 + k / 4] >> UInt64(k % 4 * 14)
            y.nokta.append((Int(v >> 7 & 127), Int(v & 127)))
        }
        return y
    }
    static func yaz(_ y: Yol) {
        guard token.allSatisfy({ $0 >= 0 }) else { return }
        for (i, v) in sayilar(y).enumerated() { _ = nSet(token[i], v) }
        _ = nPost(ad + "0")
    }
    static func oku() -> Yol? {
        var a: [UInt64] = []
        for t in token { var v: UInt64 = 0; guard t >= 0, nGet(t, &v) == 0 else { return nil }; a.append(v) }
        return coz(a)
    }
    static func dakikaNo(_ sn: Double) -> Int { max(0, Int((sn - bas) / 60)) }
    static func zaman(_ n: Int) -> Date { Date(timeIntervalSince1970: bas + Double(n) * 60) }

    /// Çizgi en çok 40 köşeye iner (Douglas-Peucker), sonra 0-127 kutusuna sığar; yukarısı kuzey, oranlar bozulmaz
    static func cizgi(_ p: [(Double, Double)]) -> [(Int, Int)] {
        guard p.count > 1, let f = p.first else { return [] }
        let k = cos(f.0 * .pi / 180)
        let q: [(Double, Double)] = p.map { ($0.1 * k, -$0.0) }
        let x0 = q.map { $0.0 }.min()!, x1 = q.map { $0.0 }.max()!, y0 = q.map { $0.1 }.min()!, y1 = q.map { $0.1 }.max()!
        let boy = max(x1 - x0, y1 - y0)
        guard boy > 0 else { return [] }
        let n: [(Double, Double)] = q.map { (($0.0 - x0) / boy * 127, ($0.1 - y0) / boy * 127) }
        var pay = 1.2, s = azalt(n, pay)
        while s.count > enCok, pay < 60 { pay *= 1.3; s = azalt(n, pay) }
        return s.prefix(enCok).map { (Int($0.0.rounded()), Int($0.1.rounded())) }
    }
    private static func azalt(_ p: [(Double, Double)], _ pay: Double) -> [(Double, Double)] {
        guard p.count > 2 else { return p }
        var tut = [Bool](repeating: false, count: p.count), is_ = [(0, p.count - 1)]
        tut[0] = true; tut[p.count - 1] = true
        while let (a, b) = is_.popLast() {
            guard b - a > 1 else { continue }
            let dx = p[b].0 - p[a].0, dy = p[b].1 - p[a].1, u = dx * dx + dy * dy
            var en = 0.0, yer = a
            for i in (a + 1)..<b {
                let px = p[i].0 - p[a].0, py = p[i].1 - p[a].1
                let t = u > 0 ? max(0, min(1, (px * dx + py * dy) / u)) : 0
                let ex = px - t * dx, ey = py - t * dy, m = ex * ex + ey * ey
                if m > en { en = m; yer = i }
            }
            if en > pay * pay { tut[yer] = true; is_.append((a, yer)); is_.append((yer, b)) }
        }
        return p.indices.filter { tut[$0] }.map { p[$0] }
    }
}
