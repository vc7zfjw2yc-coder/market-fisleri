import Foundation
// RotaDepo sınaması: eski kayıtlar eksiksiz taşınıyor mu, boyut ne
let k = FileManager.default.temporaryDirectory.appendingPathComponent("rt-\(UUID().uuidString)", isDirectory: true)
let ud = UserDefaults(suiteName: "rt.sinama")!
ud.removePersistentDomain(forName: "rt.sinama")
var r: [String: [Double]] = [:], z: [String: [Double]] = [:]
for y in 0..<300 {
    let b = 1_798_000_000 + y * 9000
    var p: [Double] = [], t: [Double] = []
    for i in 0..<190 { p += [39.925123 + Double(i) * 0.000271, 32.905456 - Double(i) * 0.000133]; t.append(Double(b) + 0.4 + Double(i) * 3.37) }
    r[String(b)] = p
    if y != 5 { z[String(b)] = t }        // birinin zamanı yok
}
ud.set(r, forKey: "trip_rotalar"); ud.set(z, forKey: "trip_rotazaman")
let eskiBoy = try! PropertyListSerialization.data(fromPropertyList: ["a": r, "b": z] as [String: Any], format: .binary, options: 0).count
let d = RotaDepo(klasor: k)
d.tasi(ud)
func sart(_ a: String, _ b: Bool) { print((b ? "TAMAM " : "HATA ") + a); if !b { exit(1) } }
sart("eski kayıt kaldırıldı", ud.object(forKey: "trip_rotalar") == nil && ud.object(forKey: "trip_rotazaman") == nil)
for (a, p) in r {
    let g = d.oku(Int(a)!)
    guard let g = g, g.p.count == p.count, zip(g.p, p).allSatisfy({ abs($0 - $1) < 1e-6 }) else { sart("rota \(a)", false); break }
    let t = z[a] ?? []
    if g.t.count != t.count || !zip(g.t, t).allSatisfy({ abs($0 - $1) < 0.06 }) { sart("zaman \(a)", false) }
}
sart("300 rota aynen okundu", true)
let ilk = Int(r.keys.first!)!
d.sil(ilk); sart("silme", d.oku(ilk) == nil)
// Yazılamıyorsa eskisi durmalı
ud.set(["1798000001": [39.1, 32.1]], forKey: "trip_rotalar")
let bozuk = k.appendingPathComponent("dosya"); try! Data([1]).write(to: bozuk)
RotaDepo(klasor: bozuk).tasi(ud)
sart("yazılamayınca eski kayıt korunur", ud.object(forKey: "trip_rotalar") != nil)
print("BOYUT 300 yolculuk, 190 nokta: eski \(eskiBoy) bayt, yeni dosya \(4 + 190 * 12) bayt/yolculuk")
ud.removePersistentDomain(forName: "rt.sinama")
yolSina()

yerSina()
