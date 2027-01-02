import Foundation

@_silgen_name("notify_register_check") private func nRegister(_ name: UnsafePointer<CChar>, _ token: UnsafeMutablePointer<Int32>) -> UInt32
@_silgen_name("notify_set_state") private func nSet(_ token: Int32, _ state: UInt64) -> UInt32
@_silgen_name("notify_get_state") private func nGet(_ token: Int32, _ state: UnsafeMutablePointer<UInt64>) -> UInt32
@_silgen_name("notify_post") private func nPost(_ name: UnsafePointer<CChar>) -> UInt32

/// Muayene, sigorta ve kasko günleri Kadran Atölyesi'ne telefonun içinde geçer (park yeri gibi): 64 bitlik sayıda üç tarih,
/// her biri 1 Ocak 2020'den beri gün, 16 bit; 0: yazılmamış. Yönetici: Ali Kıyak
enum GunKopru {
    static let ad = "com.alikiyak.aracgun"
    private static let token: Int32 = { var t: Int32 = -1; return nRegister(ad, &t) == 0 ? t : -1 }()
    private static let im: UInt64 = 91
    static func yaz(_ g: [Int]) {
        guard token >= 0, g.count == 3 else { return }
        var v = im << 57
        for (i, x) in g.enumerated() { v |= UInt64(max(0, min(65535, x))) << UInt64(i * 16) }
        _ = nSet(token, v); _ = nPost(ad)
    }
    static func oku() -> [Int]? {
        var v: UInt64 = 0
        guard token >= 0, nGet(token, &v) == 0, v >> 57 == im else { return nil }
        return (0..<3).map { Int(v >> UInt64($0 * 16) & 0xffff) }
    }
}

/// Sıradaki bakım Kadran Atölyesi'ne geçer: işaret 7 bit, kalan km + 500000 20 bit (0: yok), gün 16 bit (1 Ocak 2020'den beri, 0: yok)
enum BakimKopru {
    private static let ad = "com.alikiyak.aracbakim"
    private static let token: Int32 = { var t: Int32 = -1; return nRegister(ad, &t) == 0 ? t : -1 }()
    static func yaz(_ gun: Int, _ km: Int?, _ litre: Int?, _ yuzde: Int?) {
        guard token >= 0 else { return }
        let k = km.map { max(1, min(1_048_575, $0 + 500_000)) } ?? 0
        let l = UInt64(litre.map { max(0, min(200, $0)) + 1 } ?? 0)   // depoda kalan litre, 0: bilinmiyor
        let y = UInt64(yuzde.map { max(0, min(100, $0)) + 1 } ?? 0)    // deponun yüzdesi
        var v = UInt64(94) << 57
        v |= y << 44
        v |= l << 36
        v |= UInt64(k) << 16
        v |= UInt64(max(0, min(65535, gun)))
        _ = nSet(token, v); _ = nPost(ad)
    }
}

/// Bu ayın yakıtı ve masrafı iki 64 bitlik sayıyla geçer; düzen Kadran Atölyesi'ndeki YakitKopru ile aynı:
/// 1: işaret 7 bit, dolum 5, kalan km 11, ₺/km kuruş 11, yol km 14, gün 16 · 2: işaret 7, öbür masraf 20, yakıt ₺ 20, gün 16
enum YakitKopru {
    private static let ad = ["com.alikiyak.aracyakit1", "com.alikiyak.aracyakit2"]
    private static let token: [Int32] = ad.map { var t: Int32 = -1; return nRegister($0, &t) == 0 ? t : -1 }
    static func yaz(_ d: (String) -> Int) {
        guard token[0] >= 0, token[1] >= 0 else { return }
        func s(_ k: String, _ bit: UInt64) -> UInt64 { UInt64(max(0, min(Int(1) << Int(bit) - 1, d(k)))) }
        let gun = s("gun", 16)
        var a = UInt64(92) << 57 | gun, b = UInt64(93) << 57 | gun
        a |= s("km", 14) << 16 | s("kurus", 11) << 30
        a |= s("kalan", 11) << 41 | s("dolum", 5) << 52
        b |= s("tl", 20) << 16 | s("diger", 20) << 36
        _ = nSet(token[0], a); _ = nSet(token[1], b)
        for n in ad { _ = nPost(n) }
    }
}
