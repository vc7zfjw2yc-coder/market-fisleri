import Foundation
import Vision
import CoreImage
import ImageIO

// Fişin fotoğrafındaki yazıyı telefonda (internetsiz) okur.
enum FisOCR {
    /// Bir yazı parçası; uçları fotoğrafın noktalarıyla, y aşağı doğru
    struct Parca { var yazi: String; var sol: CGPoint; var sag: CGPoint; var boy: CGFloat; var guven: Float }

    static func oku(_ b64: String, bitti: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let d = Data(base64Encoded: b64), let cg = resim(d) else {
                DispatchQueue.main.async { bitti(cagri("ocrHata", "fotoğraf açılamadı")) }; return
            }
            let js: String
            do {
                let l = try parcalar(cg)
                js = cagri("ocrSonuc", yaz(l, kareOku(cg)))
            } catch { js = cagri("ocrHata", error.localizedDescription) }
            DispatchQueue.main.async { bitti(js) }
        }
    }

    // Fotoğraftaki karekodu telefonda okur (jsQR'ın okuyamadığı buruşuk fişler için)
    static func karekod(_ b64: String, bitti: @escaping (String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let m = Data(base64Encoded: b64).flatMap { resim($0) }.map { kareOku($0) } ?? ""
            DispatchQueue.main.async { bitti(cagri("qrSonuc", m)) }
        }
    }

    static func resim(_ d: Data) -> CGImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(s, 0, nil)
    }

    // e-fişin karekodunda toplam, KDV ve tarih hatasız yazar
    static func kareOku(_ cg: CGImage) -> String {
        let k = VNDetectBarcodesRequest()
        k.symbologies = [.qr]
        let bak = { (g: CGImage) -> String in
            try? VNImageRequestHandler(cgImage: g, options: [:]).perform([k])
            return (k.results as? [VNBarcodeObservation])?.compactMap { $0.payloadStringValue }.first ?? ""
        }
        let ilk = bak(cg)
        if !ilk.isEmpty { return ilk }
        // Karekod fotoğrafta küçük kaldıysa yarım yarım, büyütülerek aranır
        let W = cg.width, H = cg.height, cx = CIContext()
        for (x, y) in [(1, 2), (0, 2), (2, 2), (1, 1), (0, 1), (2, 1), (1, 0), (0, 0), (2, 0)] {
            guard let p = cg.cropping(to: CGRect(x: x * W / 4, y: y * H / 4, width: W / 2, height: H / 2)) else { continue }
            let c = CIImage(cgImage: p).applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": 1.6, "inputAspectRatio": 1])
            guard let g = cx.createCGImage(c, from: c.extent.integral) else { continue }
            let m = bak(g)
            if !m.isEmpty { return m }
        }
        return ""
    }

    // MARK: Yazı

    /// Önce fişin hangi yöne baktığı bulunur, sonra yalnız fişin olduğu yer parça parça, büyütülerek okunur:
    /// uzun fişte yazılar fotoğrafa göre çok küçük kalıyor ve bütün hâlde okununca atlanıyordu.
    static func parcalar(_ ham: CGImage) throws -> [Parca] {
        let cx = CIContext()
        let tam = CIImage(cgImage: ham)
        let kucuk = min(1, 2000 / max(tam.extent.width, tam.extent.height))
        var en: (puan: Double, yon: CGImagePropertyOrientation, l: [Parca], olcu: CGSize) = (-1, .up, [], .zero)
        for yon in [CGImagePropertyOrientation.up, .right, .left, .down] {
            let c = sifirla(tam.oriented(yon).transformed(by: CGAffineTransform(scaleX: kucuk, y: kucuk)))
            guard let g = cx.createCGImage(c, from: c.extent.integral) else { continue }
            let l = try tani(g)
            let p = l.filter { duzgun($0) }.reduce(0.0) { $0 + Double($1.guven) * Double($1.yazi.filter { $0.isLetter || $0.isNumber }.count) }
            if p > en.puan { en = (p, yon, l, CGSize(width: g.width, height: g.height)) }
            // Yazıların çoğu düzgün duruyorsa öbür yönlere bakmaya gerek yok
            let harf = { (q: [Parca]) in q.reduce(0) { $0 + $1.yazi.count } }
            if harf(l) > 60, harf(l.filter { duzgun($0) }) * 10 > harf(l) * 8 { break }
        }
        let iyi = en.l.filter { duzgun($0) }
        guard !iyi.isEmpty else { return en.l }

        // Fişin kapladığı yer (tam boy resimde, y aşağı)
        let duz = sifirla(tam.oriented(en.yon)), W = duz.extent.width, H = duz.extent.height
        let o = W / max(1, en.olcu.width)
        let boy = orta(iyi.map { $0.boy }) * o
        let pay = boy * 2.5
        let x0 = max(0, iyi.map { min($0.sol.x, $0.sag.x) }.min()! * o - pay), x1 = min(W, iyi.map { max($0.sol.x, $0.sag.x) }.max()! * o + pay)
        // Fişin başı ve sonu küçük resimde seçilememiş olabilir (tarih, fiş no): yukarı ve aşağı bolca pay bırakılır
        let ilkY = iyi.map { min($0.sol.y, $0.sag.y) }.min()! * o, sonY = iyi.map { max($0.sol.y, $0.sag.y) }.max()! * o
        let ek = max(boy * 8, (sonY - ilkY) * 0.25)
        let y0 = max(0, ilkY - ek), y1 = min(H, sonY + ek)
        let en1 = x1 - x0, bin = max(boy * 5, en1 * 0.08)
        let n = min(8, max(1, Int(((y1 - y0) / max(en1 * 0.9, boy * 14)).rounded(.up))))
        let dilim = (y1 - y0) / CGFloat(n)
        let buyut = min(3, max(1, 40 / max(1, boy)), 4000 / max(1, en1))
        var hepsi: [Parca] = []
        for i in 0..<n {
            let ust = max(y0, y0 + dilim * CGFloat(i) - bin), alt = min(y1, y0 + dilim * CGFloat(i + 1) + bin)
            let k = CGRect(x: x0, y: H - alt, width: en1, height: alt - ust)
            let c = sifirla(duz.cropped(to: k)).applyingFilter("CILanczosScaleTransform", parameters: ["inputScale": buyut, "inputAspectRatio": 1])
            guard let g = cx.createCGImage(c, from: CGRect(x: 0, y: 0, width: (en1 * buyut).rounded(.down), height: ((alt - ust) * buyut).rounded(.down))) else { continue }
            for var p in try tani(g) where duzgun(p) {
                let f = { (q: CGPoint) in CGPoint(x: x0 + q.x / buyut, y: ust + q.y / buyut) }
                p.sol = f(p.sol); p.sag = f(p.sag); p.boy /= buyut
                // Dilimlerin bindiği yerde aynı yazı iki kez okunur: kenara uzak olanı kalır
                let orta = (p.sol.y + p.sag.y) / 2, kenar = min(i == 0 ? .infinity : orta - ust, i == n - 1 ? .infinity : alt - orta)
                if kenar < p.boy { continue }
                if let j = hepsi.firstIndex(where: { ayni($0, p) }) {
                    if p.yazi.count > hepsi[j].yazi.count || (p.yazi.count == hepsi[j].yazi.count && p.guven > hepsi[j].guven) { hepsi[j] = p }
                } else { hepsi.append(p) }
            }
        }
        let say = { (l: [Parca]) in l.reduce(0) { $0 + $1.yazi.count } }
        if say(hepsi) * 10 >= say(iyi) * 9 { return hepsi }
        return iyi.map { var p = $0; p.sol.x *= o; p.sol.y *= o; p.sag.x *= o; p.sag.y *= o; p.boy *= o; return p }
    }

    private static func tani(_ g: CGImage) throws -> [Parca] {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        r.usesLanguageCorrection = true
        r.minimumTextHeight = 0.004            // verilmezse resmin 1/32'sinden küçük yazı atlanabiliyor
        if let destek = try? r.supportedRecognitionLanguages() {
            let iste = ["tr-TR", "en-US"].filter { destek.contains($0) }
            if !iste.isEmpty { r.recognitionLanguages = iste }
        }
        try VNImageRequestHandler(cgImage: g, options: [:]).perform([r])
        let W = CGFloat(g.width), H = CGFloat(g.height)
        return ((r.results as? [VNRecognizedTextObservation]) ?? []).compactMap { o in
            guard let t = o.topCandidates(1).first else { return nil }
            let f = { (a: CGPoint, b: CGPoint) in CGPoint(x: (a.x + b.x) / 2 * W, y: (1 - (a.y + b.y) / 2) * H) }
            return Parca(yazi: t.string, sol: f(o.topLeft, o.bottomLeft), sag: f(o.topRight, o.bottomRight),
                         boy: max(1, hypot((o.topLeft.x - o.bottomLeft.x) * W, (o.topLeft.y - o.bottomLeft.y) * H)), guven: t.confidence)
        }
    }

    /// Soldan sağa yazılmış (yan ya da ters durmayan) yazı
    private static func duzgun(_ p: Parca) -> Bool {
        let dx = p.sag.x - p.sol.x
        return dx > abs(p.sag.y - p.sol.y) * 1.5 && (dx > p.boy * 0.8 || p.yazi.count < 3)
    }
    private static func ayni(_ a: Parca, _ b: Parca) -> Bool {
        let ort = min(a.sag.x, b.sag.x) - max(a.sol.x, b.sol.x), kisa = min(a.sag.x - a.sol.x, b.sag.x - b.sol.x)
        return ort > kisa * 0.5 && abs((a.sol.y + a.sag.y) - (b.sol.y + b.sag.y)) / 2 < min(a.boy, b.boy) * 0.6
    }
    private static func orta(_ l: [CGFloat]) -> CGFloat { l.sorted()[l.count / 2] }
    private static func sifirla(_ c: CIImage) -> CIImage { c.transformed(by: CGAffineTransform(translationX: -c.extent.minX, y: -c.extent.minY)) }

    // MARK: Sayfaya

    // Yazıların yeri de gider: buruşuk ya da eğik fişte ürün adıyla fiyatı orada eşlenir (index.html satirla)
    static func yaz(_ l: [Parca], _ qr: String) -> String {
        let p: [[Any]] = l.map { [$0.yazi, Double($0.sol.x), Double($0.sol.y), Double($0.sag.x), Double($0.sag.y), Double($0.boy)] }
        guard let v = try? JSONSerialization.data(withJSONObject: ["parca": p, "qr": qr] as [String: Any]) else { return "" }
        return String(data: v, encoding: .utf8) ?? ""
    }

    private static func cagri(_ fn: String, _ metin: String) -> String {
        let veri = (try? JSONSerialization.data(withJSONObject: [metin])) ?? Data("[\"\"]".utf8)
        let dizi = String(data: veri, encoding: .utf8) ?? "[\"\"]"
        return "window.\(fn) && window.\(fn)(\(dizi)[0])"
    }
}
