import Foundation

/// Yer araması: uygulamadaki Ankara listesi (Mamak'tan bakarak)
func yerSina() {
    YerListesi.dosya = URL(fileURLWithPath: "birlesik/yerler.bin")
    let la = 39.925, lo = 32.925
    func ilk(_ m: String) -> String {
        let y = YerListesi.diz(m, YerListesi.ortak.ara(m, la, lo), la, lo).first
        return (y?["ad"] as? String ?? "-") + " | " + (y?["alt"] as? String ?? "")
    }
    for m in ["Miniciyt natoyolu", "Minicity natoyolu", "minicity nato yolu", "MİNİCİTY Natoyolu Caddesi 238", "Minicity AVM Mamak"] {
        let s = ilk(m)
        precondition(s.hasPrefix("Minicity AVM") && s.contains("Natoyolu"), "\(m) -> \(s)")
    }
    precondition(YerListesi.ortak.ara("qwxzqwxz", la, lo).isEmpty)
    // Semt adı, aynı adlı dükkândan önce; başka şehirdeki cadde yakındakinden sonra
    let k: [[String: Any]] = [["ad": "Kızılay", "alt": "Altındağ", "lat": 39.926, "lon": 32.926], ["ad": "Kızılay", "alt": "Çankaya", "lat": 39.92, "lon": 32.854, "onemli": 2]]
    precondition(YerListesi.diz("kızılay", k, la, lo).first?["alt"] as? String == "Çankaya")
    let c: [[String: Any]] = [["ad": "Natoyolu Caddesi", "alt": "Ümraniye", "lat": 41.0, "lon": 29.17], ["ad": "Natoyolu Caddesi", "alt": "Mamak", "lat": 39.9, "lon": 32.92]]
    precondition(YerListesi.diz("natoyolu caddesi", c, la, lo).first?["alt"] as? String == "Mamak")
    let a: [[String: Any]] = [["ad": "Armada Kuaför", "alt": "Çankaya", "lat": 39.93, "lon": 32.90], ["ad": "Armada", "alt": "Eskişehir Yolu, Söğütözü", "lat": 39.913, "lon": 32.81, "onemli": 1]]
    precondition(YerListesi.diz("armada", a, la, lo).first?["ad"] as? String == "Armada")
    let h: [[String: Any]] = [["ad": "Ankara Esenboğa Havalimani", "alt": "Yenimahalle", "lat": 39.95, "lon": 32.82], ["ad": "Ankara Esenboğa Havalimanı", "alt": "Özal Bulvarı, Akyurt", "lat": 40.11, "lon": 32.99]]
    precondition((YerListesi.diz("esenboğa havalimanı", h, la, lo).first?["alt"] as? String ?? "").contains("Akyurt"))
    print("yer araması tamam")
}
