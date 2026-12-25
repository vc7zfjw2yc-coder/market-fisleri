import Foundation
setvbuf(stdout, nil, _IONBF, 0)
let v = PanoAnahtar(Data(0..<32))
print(v.konu == "arck/b98c634954d5bc803731a08527501f2a" ? "TAMAM konu" : "HATA konu \(v.konu)")
print(v.ac(Data(base64Encoded: "BwcHBwcHBwcHBwcHKwlwHk9HBkC22u/eg0k6hn9FszYkwXTliupJRWiX")!, "/d").flatMap { String(data: $0, encoding: .utf8) } == "merhaba ğüş" ? "TAMAM sifre ayni" : "HATA sifre")
print(PanoAnahtar(metin: v.metin)?.konu == v.konu ? "TAMAM anahtar metni" : "HATA metin")
Mqtt.gunluk = { print("GUNLUK", $0) }
var hepsi: [Mqtt] = []
var bitti = Set<String>()
for u in ["ws://127.0.0.1:18830"] + Mqtt.sunucular {
    let k = PanoAnahtar.yeni(), a = Mqtt(dinle: [k.konu + "/k", k.konu + "/i"], adresler: [u])
    hepsi.append(a)
    let buyuk = String(repeating: "x", count: 30000)
    a.baglandi = {
        a.yayinla(k.konu + "/d", k.kapat(Data(buyuk.utf8), "/d")!, sakla: true)
        let b = Mqtt(dinle: [k.konu + "/d"], adresler: [u])
        hepsi.append(b)
        b.geldi = { _, d in
            guard k.ac(d, "/d") == Data(buyuk.utf8) else { return }
            print("TAMAM saklanan 30 KB geldi", u)
            b.yayinla(k.konu + "/k", k.kapat(Data("komut".utf8), "/k")!, sakla: false)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { b.ac() }
    }
    a.geldi = { _, d in
        print(k.ac(d, "/k") == Data("komut".utf8) ? "TAMAM komut geri geldi" : "HATA komut", u)
        bitti.insert(u)
        a.yayinla(k.konu + "/d", Data(), sakla: true)
    }
    a.ac()
}
RunLoop.main.run(until: Date().addingTimeInterval(40))
print("biten:", bitti.count, "/ 4")
exit(bitti.contains("ws://127.0.0.1:18830") && bitti.count >= 2 ? 0 : 1)
