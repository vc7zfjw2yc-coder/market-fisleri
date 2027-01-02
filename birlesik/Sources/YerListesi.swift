import Foundation

/// Uygulamanın içindeki Ankara yer listesi: dükkân, mağaza, kurum. İnternetsiz arar.
/// Veri: Overture Maps "places" (CDLA-Permissive-2.0). Dosya: www/yerler.bin, satır: ad, adres, ilçe, enlem, boylam
final class YerListesi {
    static let ortak = YerListesi()
    static var dosya: URL? = Bundle.main.url(forResource: "yerler", withExtension: "bin", subdirectory: "www")
    private lazy var veri: [UInt8] = {
        guard let u = Self.dosya, let d = try? Data(contentsOf: u), let a = try? (d as NSData).decompressed(using: .zlib) else { return [] }
        return [UInt8](a as Data)
    }()

    // MARK: Yazı benzetme

    /// Küçük harf, Türkçe harfler sadeleşir, kalan her şey boşluk olur
    static func sade<S: Sequence>(_ b: S) -> [UInt8] where S.Element == UInt8 {
        var r: [UInt8] = []
        var i = b.makeIterator()
        while let c = i.next() {
            switch c {
            case 0x61...0x7A, 0x30...0x39: r.append(c)
            case 0x41...0x5A: r.append(c + 32)
            case 0xC3, 0xC4, 0xC5, 0xCC:
                guard let d = i.next() else { return r }
                switch (c, d) {
                case (0xC3, 0xA7), (0xC3, 0x87): r.append(0x63)
                case (0xC3, 0xB6), (0xC3, 0x96): r.append(0x6F)
                case (0xC3, 0xBC), (0xC3, 0x9C), (0xC3, 0xBB), (0xC3, 0x9B): r.append(0x75)
                case (0xC3, 0xA2), (0xC3, 0x82): r.append(0x61)
                case (0xC3, 0xAE), (0xC3, 0x8E), (0xC4, 0xB1), (0xC4, 0xB0): r.append(0x69)
                case (0xC4, 0x9F), (0xC4, 0x9E): r.append(0x67)
                case (0xC5, 0x9F), (0xC5, 0x9E): r.append(0x73)
                case (0xCC, _), (0xC4, 0x87): break
                default: r.append(0x20)
                }
            case 0x27: break
            default: r.append(0x20)
            }
        }
        return r
    }
    private static let genel: Set<String> = ["cad", "cadde", "caddesi", "cd", "sok", "sokak", "sokagi", "sk", "no", "mah", "mahalle", "mahallesi", "mh", "bulvar", "bulvari", "blv", "avm", "ankara", "ve"]
    /// Aramanın asıl kelimeleri: "Minicity Natoyolu Caddesi" -> minicity, natoyolu
    static func kelimeler(_ m: String) -> [[UInt8]] {
        let h = sade(m.utf8).split(separator: 0x20).map(Array.init)
        let a = h.filter { !genel.contains(String(decoding: $0, as: UTF8.self)) }
        return a.isEmpty ? h : a
    }
    /// Yer değiştirmiş, eksik ya da fazla harf sayısı; sınırı geçince sınır+1
    static func fark(_ a: ArraySlice<UInt8>, _ b: ArraySlice<UInt8>, _ sinir: Int) -> Int {
        let a = Array(a), b = Array(b)
        if abs(a.count - b.count) > sinir { return sinir + 1 }
        var p2 = [Int](repeating: 0, count: b.count + 1), p = Array(0...b.count), s = p2
        for i in 1...a.count {
            s[0] = i
            var en = i
            for j in 1...b.count {
                var v = min(p[j] + 1, s[j - 1] + 1, p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, p2[j - 2] + 1) }
                s[j] = v
                en = min(en, v)
            }
            if en > sinir { return sinir + 1 }
            p2 = p; p = s
        }
        return p[b.count]
    }
    private static func icinde(_ t: [UInt8], _ y: [UInt8]) -> Bool {
        guard t.count <= y.count else { return false }
        for i in 0...(y.count - t.count) where y[i] == t[0] {
            var k = 1
            while k < t.count, y[i + k] == t[k] { k += 1 }
            if k == t.count { return true }
        }
        return false
    }
    /// 0 yok, 1 yazım hatasıyla, 2 tam
    private static func uyum(_ t: [UInt8], _ y: [UInt8], _ w: [ArraySlice<UInt8>]) -> Int {
        let sayi = t.allSatisfy { $0 < 0x3A }
        for x in w where x.count >= t.count {
            if sayi || t.count < 3 ? x.elementsEqual(t) : x.starts(with: t) { return 2 }
        }
        if sayi || t.count < 4 { return 0 }
        // "natoyolu" ile "nato yolu" aynı
        if icinde(t, y.filter { $0 != 0x20 }) { return 2 }
        guard t.count >= 5 else { return 0 }
        let sinir = t.count >= 8 ? 2 : 1
        for x in w where x.first == t.first && x.count >= 4 && fark(t[...], x, sinir) <= sinir { return 1 }
        return 0
    }
    /// 3: kelimelerin hepsi adında, 2: bir kısmı adresinde, 1: yazım hatasıyla, 0: uymuyor
    static func puan(_ k: [[UInt8]], ad: [UInt8], adres: [UInt8]) -> Int {
        let aw = ad.split(separator: 0x20)
        var bw: [ArraySlice<UInt8>]?
        var adda = 0, hata = false
        for t in k {
            let u = uyum(t, ad, aw)
            if u == 2 { adda += 1; continue }
            if bw == nil { bw = adres.split(separator: 0x20) }
            let v = uyum(t, adres, bw!)
            if v == 2 { continue }
            if u == 0 && v == 0 { return 0 }
            if u == 1 { adda += 1 }
            hata = true
        }
        return hata ? 1 : adda == k.count ? 3 : 2
    }

    // MARK: Arama

    static func uzak(_ la: Double?, _ lo: Double?, _ a: Double, _ b: Double) -> Double {
        guard let la = la, let lo = lo else { return 0 }
        let x = (a - la) * 111.2, y = (b - lo) * 111.2 * cos(la * .pi / 180)
        return (x * x + y * y).squareRoot()
    }

    /// En iyi 12 yer; ana iş parçacığında çağrılmaz
    func ara(_ m: String, _ la: Double?, _ lo: Double?) -> [[String: Any]] {
        let k = Self.kelimeler(m)
        guard let ilk = k.first, !ilk.isEmpty else { return [] }
        var b: [(Int, Double, Range<Int>)] = []
        let n = veri.count
        veri.withUnsafeBufferPointer { v in
            var i = 0
            while i < n {
                var s = i, t: [Int] = []
                while s < n, v[s] != 0x0A { if v[s] == 0x09 { t.append(s) }; s += 1 }
                if t.count == 4 {
                    let p = Self.puan(k, ad: Self.sade(v[i..<t[0]]), adres: Self.sade(v[(t[0] + 1)..<t[2]]))
                    if p > 0 {
                        let x = Double(String(decoding: v[(t[2] + 1)..<t[3]], as: UTF8.self)) ?? 0, y = Double(String(decoding: v[(t[3] + 1)..<s], as: UTF8.self)) ?? 0
                        b.append((p, Self.uzak(la, lo, x, y), i..<s))
                    }
                }
                i = s + 1
            }
        }
        b.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }
        return b.prefix(12).compactMap { z in
            let p = String(decoding: veri[z.2], as: UTF8.self).components(separatedBy: "\t")
            guard p.count == 5, let x = Double(p[3]), let y = Double(p[4]) else { return nil }
            return ["ad": p[0], "alt": [p[1], p[2]].filter { !$0.isEmpty }.joined(separator: ", "), "lat": x, "lon": y]
        }
    }

    /// Bütün kaynakları tek listede dizer. l: haritaların sırasıyla gelenler; "onemli" olan semt, durak, kurum adı tam tutuyorsa başa geçer
    static func diz(_ m: String, _ l: [[String: Any]], _ la: Double?, _ lo: Double?) -> [[String: Any]] {
        let k = kelimeler(m), tam = k.map { String(decoding: $0, as: UTF8.self) }
        let s: [(Int, Double, Int, [String: Any])] = l.enumerated().map { i, x in
            let ad = x["ad"] as? String ?? "", alt = x["alt"] as? String ?? ""
            let d = uzak(la, lo, x["lat"] as? Double ?? 0, x["lon"] as? Double ?? 0)
            var p = puan(k, ad: sade(ad.utf8), adres: sade(alt.utf8))
            let ayni = kelimeler(ad).map { String(decoding: $0, as: UTF8.self) } == tam
            let on = x["onemli"] as? Int ?? 0
            if ayni, on == 2 { p = 4 }
            // Başka şehirdeki aynı adlı cadde, yakındakilerin arkasına
            if d > 60, ad.range(of: "(cadde|sokak|sokağı|bulvar| cd| sk)", options: [.regularExpression, .caseInsensitive]) != nil { p = min(p, 1) }
            // Adı tam tutan ve büyük yerler, biraz uzakta da olsa öne geçer; açık adresi olmayanın yeri şaşabilir, geçmez
            return (p, p == 4 || p == 0 ? 0 : d * (ayni && alt.contains(",") ? 0.3 : 1) * (p == 3 && on == 1 ? 0.3 : 1), i, x)
        }.sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }
        var r: [[String: Any]] = [], uyan = 0
        let bos = s.contains { $0.0 == 0 }
        for (p, _, _, x) in s where r.count < 8 {
            if p > 0, bos, uyan >= 6 { continue }
            if p == 0, uyan > 0, uzak(la, lo, x["lat"] as? Double ?? 0, x["lon"] as? Double ?? 0) > 100 { continue }
            let a = kelimeler(x["ad"] as? String ?? "")
            if r.contains(where: { y in kelimeler(y["ad"] as? String ?? "") == a && uzak(x["lat"] as? Double, x["lon"] as? Double, y["lat"] as? Double ?? 0, y["lon"] as? Double ?? 0) < 0.25 }) { continue }
            var y = x
            y["onemli"] = nil
            r.append(y)
            if p > 0 { uyan += 1 }
        }
        return r
    }
}
