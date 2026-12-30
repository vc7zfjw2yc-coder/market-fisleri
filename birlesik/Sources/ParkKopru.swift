import Foundation

@_silgen_name("notify_register_check") private func nRegister(_ name: UnsafePointer<CChar>, _ token: UnsafeMutablePointer<Int32>) -> UInt32
@_silgen_name("notify_set_state") private func nSet(_ token: Int32, _ state: UInt64) -> UInt32
@_silgen_name("notify_get_state") private func nGet(_ token: Int32, _ state: UnsafeMutablePointer<UInt64>) -> UInt32
@_silgen_name("notify_post") private func nPost(_ name: UnsafePointer<CChar>) -> UInt32

/// Arabanın park yeri Araçlarım'dan Kadran Atölyesi'ne telefonun içinde geçer (internet yok, düğme yok). iOS'un uygulamalar arası
/// bildirimindeki 64 bitlik sayıya enlem ve boylam yazılır; sayı, iki uygulamadan biri açık kaldıkça durur. Yönetici: Ali Kıyak
enum ParkKopru {
    static let ad = "com.alikiyak.parkyeri"
    private static let token: Int32 = { var t: Int32 = -1; return nRegister(ad, &t) == 0 ? t : -1 }()
    private static let im: UInt64 = 90
    static func yaz(_ lat: Double, _ lon: Double) {
        guard token >= 0, abs(lat) <= 90, abs(lon) <= 180 else { return }
        let a = UInt64(((lat + 90) * 1e6).rounded()), b = UInt64(((lon + 180) * 1e6).rounded())
        _ = nSet(token, im << 57 | a << 29 | b)
        _ = nPost(ad)
    }
    static func oku() -> (sayi: UInt64, lat: Double, lon: Double)? {
        var v: UInt64 = 0
        guard token >= 0, nGet(token, &v) == 0, v >> 57 == im else { return nil }
        return (v, Double(v >> 29 & 0xfffffff) / 1e6 - 90, Double(v & 0x1fffffff) / 1e6 - 180)
    }
}
