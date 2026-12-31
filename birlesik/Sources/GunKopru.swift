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
