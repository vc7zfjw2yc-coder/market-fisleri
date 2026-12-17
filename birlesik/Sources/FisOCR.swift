import UIKit
import Vision

// Karekodu olmayan fişin fotoğrafındaki yazıyı telefonda (internetsiz) okur.
enum FisOCR {
    static func oku(_ b64: String, bitti: @escaping (String) -> Void) {
        guard let d = Data(base64Encoded: b64), let img = UIImage(data: d), let cg = img.cgImage else {
            bitti(cagri("ocrHata", "fotoğraf açılamadı")); return
        }
        let istek = VNRecognizeTextRequest { req, hata in
            if let hata = hata { DispatchQueue.main.async { bitti(cagri("ocrHata", hata.localizedDescription)) }; return }
            let gozlem = (req.results as? [VNRecognizedTextObservation]) ?? []
            let metin = satirla(gozlem)
            DispatchQueue.main.async { bitti(cagri("ocrSonuc", metin)) }
        }
        istek.recognitionLevel = .accurate
        istek.usesLanguageCorrection = true
        if let destek = try? istek.supportedRecognitionLanguages() {
            let iste = ["tr-TR", "en-US"].filter { destek.contains($0) }
            if !iste.isEmpty { istek.recognitionLanguages = iste }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([istek]) }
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

    // Aynı hizadaki yazıları (ürün adı ve fiyatı) tek satırda birleştirir
    private static func satirla(_ g: [VNRecognizedTextObservation]) -> String {
        struct S { let yazi: String; let y: CGFloat; let h: CGFloat; let x: CGFloat }
        let hepsi = g.compactMap { o -> S? in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return S(yazi: t, y: 1 - b.midY, h: b.height, x: b.minX)
        }.sorted { $0.y < $1.y }
        var gruplar: [[S]] = []
        for s in hepsi {
            if var son = gruplar.last {
                let gy = son.map { $0.y }.reduce(0, +) / CGFloat(son.count)
                let gh = son.map { $0.h }.max() ?? s.h
                if abs(s.y - gy) < 0.5 * max(s.h, gh) { son.append(s); gruplar[gruplar.count - 1] = son; continue }
            }
            gruplar.append([s])
        }
        return gruplar.map { $0.sorted { $0.x < $1.x }.map { $0.yazi }.joined(separator: "  ") }.joined(separator: "\n")
    }

    private static func cagri(_ fn: String, _ metin: String) -> String {
        let veri = (try? JSONSerialization.data(withJSONObject: [metin])) ?? Data("[\"\"]".utf8)
        let dizi = String(data: veri, encoding: .utf8) ?? "[\"\"]"
        return "window.\(fn) && window.\(fn)(\(dizi)[0])"
    }
}
