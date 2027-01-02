import Foundation

@_silgen_name("notify_register_check") private func nRegister(_ name: UnsafePointer<CChar>, _ token: UnsafeMutablePointer<Int32>) -> UInt32
@_silgen_name("notify_set_state") private func nSet(_ token: Int32, _ state: UInt64) -> UInt32
@_silgen_name("notify_get_state") private func nGet(_ token: Int32, _ state: UnsafeMutablePointer<UInt64>) -> UInt32
@_silgen_name("notify_post") private func nPost(_ name: UnsafePointer<CChar>) -> UInt32

/// Vardiya takviminin alarmları Araçlarım'dan Kadran Atölyesi'ne telefonun içinde geçer (RotaKopru gibi): en çok 40 alarm, 20 sayı.
/// Her sayıda: işaret 6 bit, takım işareti 6 bit, iki alarm (26 bit: 1 Ocak 2020'den beri dakika 24, tür 2; 0: yok). Dosya iki uygulamada aynıdır. Yönetici: Ali Kıyak
enum AlarmKopru {
    /// tür: 0 mesai, 1 ikinci alarm, 2 mola bitti
    struct Bir: Equatable, Codable { var dakika: Int, tur: Int }
    static let ad = "com.alikiyak.vardiyaalarm", enCok = 40
    private static let token: [Int32] = (0..<20).map { i -> Int32 in var t: Int32 = -1; return nRegister(ad + "\(i)", &t) == 0 ? t : -1 }
    private static let bas: Double = 1_577_836_800   // 1 Ocak 2020

    static func sayilar(_ l: [Bir]) -> [UInt64] {
        let a = Array(l.prefix(enCok))
        func bir(_ i: Int) -> UInt64 { i < a.count ? UInt64(max(0, min(16_777_215, a[i].dakika))) << 2 | UInt64(a[i].tur & 3) : 0 }
        var t: UInt64 = 7
        for i in 0..<enCok { t = (t &* 31 &+ bir(i)) % 1_000_003 }
        return (0..<20).map { k in
            let u: UInt64 = bir(k * 2) << 26 | bir(k * 2 + 1)
            return UInt64(41) << 58 | (t % 64) << 52 | u
        }
    }
    static func coz(_ w: [UInt64]) -> [Bir]? {
        guard w.count == 20, let f = w.first else { return nil }
        var o: [Bir] = []
        for v in w {
            // yarısı yeni yarısı eski okunmuşsa bekle
            guard v >> 58 == 41, v >> 52 & 63 == f >> 52 & 63 else { return nil }
            for s in [26, 0] as [UInt64] { let x = v >> s & 0x3ff_ffff; if x >> 2 > 0 { o.append(Bir(dakika: Int(x >> 2), tur: Int(x & 3))) } }
        }
        return o
    }
    static func yaz(_ l: [Bir]) {
        guard token.allSatisfy({ $0 >= 0 }) else { return }
        for (i, v) in sayilar(l).enumerated() { _ = nSet(token[i], v) }
        _ = nPost(ad + "0")
    }
    static func oku() -> [Bir]? {
        var a: [UInt64] = []
        for t in token { var v: UInt64 = 0; guard t >= 0, nGet(t, &v) == 0 else { return nil }; a.append(v) }
        return coz(a)
    }
    static func dakikaNo(_ d: Date) -> Int { max(0, Int((d.timeIntervalSince1970 - bas) / 60)) }
    static func zaman(_ n: Int) -> Date { Date(timeIntervalSince1970: bas + Double(n) * 60) }
}
