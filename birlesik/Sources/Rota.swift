import UIKit
import MapKit

/// Yolculuk rotasını harita görüntüsü olarak çizer (Apple Haritalar karosu + mavi rota çizgisi).
enum Rota {
    static func ciz(_ p: [Double], _ cb: @escaping (String?) -> Void) {
        let n = p.count / 2
        guard n >= 2 else { cb(nil); return }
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
            guard let s = s else { DispatchQueue.main.async { cb(nil) }; return }
            let img = UIGraphicsImageRenderer(size: s.image.size).image { ctx in
                s.image.draw(at: .zero)
                let g = ctx.cgContext
                g.setLineCap(.round)
                g.setLineJoin(.round)
                for (renk, kal) in [(UIColor.white, CGFloat(9)), (UIColor.systemBlue, CGFloat(5.5))] {
                    g.setStrokeColor(renk.cgColor)
                    g.setLineWidth(kal)
                    for (i, k) in c.enumerated() {
                        let pt = s.point(for: k)
                        if i == 0 { g.move(to: pt) } else { g.addLine(to: pt) }
                    }
                    g.strokePath()
                }
                func nokta(_ k: CLLocationCoordinate2D, _ renk: UIColor) {
                    let pt = s.point(for: k)
                    g.setFillColor(UIColor.white.cgColor)
                    g.fillEllipse(in: CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22))
                    g.setFillColor(renk.cgColor)
                    g.fillEllipse(in: CGRect(x: pt.x - 7.5, y: pt.y - 7.5, width: 15, height: 15))
                }
                nokta(c[0], .systemGreen)
                nokta(c[n - 1], .systemRed)
            }
            let b64 = img.jpegData(compressionQuality: 0.85)?.base64EncodedString()
            DispatchQueue.main.async { cb(b64.map { "data:image/jpeg;base64," + $0 }) }
        }
    }
}
