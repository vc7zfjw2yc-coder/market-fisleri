import UIKit
import MapKit

/// Yolculuk rotasını harita görüntüsü olarak çizer (Apple Haritalar karosu + mavi rota çizgisi).
enum Rota {
    static func ciz(_ p: [Double], _ zaman: [Double], _ cb: @escaping (String?, String?) -> Void) {
        let n = p.count / 2
        guard n >= 2 else { cb(nil, nil); return }
        let c = (0..<n).map { CLLocationCoordinate2D(latitude: p[2 * $0], longitude: p[2 * $0 + 1]) }
        let poly = MKPolyline(coordinates: c, count: n)
        let boy = CGSize(width: 360, height: 440)
        let kutu = poly.boundingMapRect
        let ppm = MKMapPointsPerMeterAtLatitude(c[0].latitude)
        var w = max(kutu.size.width * 1.35, 1200 * ppm)
        var h = max(kutu.size.height * 1.35, 1200 * ppm)
        let hedef = Double(boy.width / boy.height)
        if w / h > hedef { h = w / hedef } else { w = h * hedef }
        let o = MKMapSnapshotter.Options()
        o.mapRect = MKMapRect(x: kutu.midX - w / 2, y: kutu.midY - h / 2, width: w, height: h)
        o.size = boy
        o.scale = 2
        MKMapSnapshotter(options: o).start(with: .global(qos: .userInitiated)) { s, _ in
            guard let s = s else { DispatchQueue.main.async { cb(nil, nil) }; return }
            // Harita görüntüsü çizgisiz; rota noktaları görüntü koordinatına çevrilip JS'e verilir (animasyon orada çizilir)
            let adim = max(1, n / 400)
            var idx = Array(stride(from: 0, to: n, by: adim))
            if idx.last != n - 1 { idx.append(n - 1) }
            let nk = idx.map { i -> String in
                let pt = s.point(for: c[i])
                return String(format: "%.1f,%.1f", pt.x, pt.y)
            }
            var zk = ""
            if zaman.count == n, let t0 = zaman.first {
                zk = ",\"t0\":\(Int(t0)),\"t\":[" + idx.map { String(format: "%.1f", zaman[$0] - t0) }.joined(separator: ",") + "]"
            }
            let gk = "," + "\"g\":[" + idx.map { String(format: "%.6f,%.6f", c[$0].latitude, c[$0].longitude) }.joined(separator: ",") + "]"
            let pix = "{\"w\":\(Int(s.image.size.width)),\"h\":\(Int(s.image.size.height)),\"p\":[\(nk.joined(separator: ","))]\(zk)\(gk)}"
            let b64 = s.image.jpegData(compressionQuality: 0.85)?.base64EncodedString()
            DispatchQueue.main.async { cb(b64.map { "data:image/jpeg;base64," + $0 }, pix) }
        }
    }
}
