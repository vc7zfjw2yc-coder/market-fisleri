import UIKit
import Vision

// Karekodu olmayan fişin fotoğrafındaki yazıyı telefonda (internetsiz) okur.
enum FisOCR {
    static func oku(_ b64: String, bitti: @escaping (String) -> Void) {
        guard let d = Data(base64Encoded: b64), let img = UIImage(data: d), let cg = img.cgImage else {
            bitti(cagri("ocrHata", "fotoğraf açılamadı")); return
        }
        let istek = VNRecognizeTextRequest()
        let kare = VNDetectBarcodesRequest()       // e-fişin karekodunda toplam, KDV ve tarih hatasız yazar
        kare.symbologies = [.qr]
        istek.recognitionLevel = .accurate
        istek.usesLanguageCorrection = true
        if let destek = try? istek.supportedRecognitionLanguages() {
            let iste = ["tr-TR", "en-US"].filter { destek.contains($0) }
            if !iste.isEmpty { istek.recognitionLanguages = iste }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let i = VNImageRequestHandler(cgImage: cg, options: [:])
                try i.perform([istek])
                try? i.perform([kare])
                let qr = (kare.results as? [VNBarcodeObservation])?.compactMap { $0.payloadStringValue }.first ?? ""
                let metin = parcalar((istek.results as? [VNRecognizedTextObservation]) ?? [], CGFloat(cg.width), CGFloat(cg.height), qr)
                DispatchQueue.main.async { bitti(cagri("ocrSonuc", metin)) }
            }
            catch { DispatchQueue.main.async { bitti(cagri("ocrHata", error.localizedDescription)) } }
        }
    }

    // Fotoğraftaki karekodu telefonda okur (jsQR'ın okuyamadığı buruşuk fişler için)
    static func karekod(_ b64: String, bitti: @escaping (String) -> Void) {
        guard let d = Data(base64Encoded: b64), let img = UIImage(data: d), let cg = img.cgImage else {
            bitti(cagri("qrSonuc", "")); return
        }
        let istek = VNDetectBarcodesRequest { req, _ in
            let sonuclar = (req.results as? [VNBarcodeObservation]) ?? []
            let metin = sonuclar.compactMap { $0.payloadStringValue }.first ?? ""
            DispatchQueue.main.async { bitti(cagri("qrSonuc", metin)) }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([istek]) }
            catch { DispatchQueue.main.async { bitti(cagri("qrSonuc", "")) } }
        }
    }

    // Yazıların yeri ve eğimi de sayfaya gider: buruşuk ya da eğik fişte ürün adıyla fiyatı orada eşlenir (index.html satirla)
    private static func parcalar(_ g: [VNRecognizedTextObservation], _ en: CGFloat, _ boy: CGFloat, _ qr: String) -> String {
        let l: [[Any]] = g.compactMap { o in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let sol = CGPoint(x: (o.topLeft.x + o.bottomLeft.x) / 2 * en, y: (1 - (o.topLeft.y + o.bottomLeft.y) / 2) * boy)
            let sag = CGPoint(x: (o.topRight.x + o.bottomRight.x) / 2 * en, y: (1 - (o.topRight.y + o.bottomRight.y) / 2) * boy)
            let h = max(1, hypot((o.topLeft.x - o.bottomLeft.x) * en, (o.topLeft.y - o.bottomLeft.y) * boy))
            return [t, Double(sol.x), Double(sol.y), Double(sag.x), Double(sag.y), Double(h)]
        }
        guard let v = try? JSONSerialization.data(withJSONObject: ["parca": l, "qr": qr] as [String: Any]) else { return "" }
        return String(data: v, encoding: .utf8) ?? ""
    }

    private static func cagri(_ fn: String, _ metin: String) -> String {
        let veri = (try? JSONSerialization.data(withJSONObject: [metin])) ?? Data("[\"\"]".utf8)
        let dizi = String(data: veri, encoding: .utf8) ?? "[\"\"]"
        return "window.\(fn) && window.\(fn)(\(dizi)[0])"
    }
}
