import UIKit
import WebKit

/// Sayfanın alt sekmelerini iPhone'un kendi sıvı camıyla gösterir (iOS 26 ve sonrası; eskisinde sayfadaki çubuk kalır)
final class CamCubuk: NSObject, UITabBarDelegate {
    private let bar = UITabBar()
    private weak var web: WKWebView?
    private var anahtar = ""

    init(_ web: WKWebView) {
        self.web = web
        super.init()
        bar.delegate = self
        bar.isHidden = true
        bar.translatesAutoresizingMaskIntoConstraints = false
        web.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.leadingAnchor.constraint(equalTo: web.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: web.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: web.bottomAnchor)
        ])
    }

    /// l: [[simge, ad]], s: seçili sıra, g: görünsün mü, a/k: aydınlık ve karanlıktaki renk
    func al(_ s: String) {
        guard let d = s.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return }
        let l = o["l"] as? [[String]] ?? [], gor = (o["g"] as? Bool ?? false) && !l.isEmpty
        if gor {
            let iz = l.map { $0.joined(separator: "|") }.joined(separator: ";")
            if iz != anahtar {
                anahtar = iz
                bar.setItems(l.enumerated().map { i, x in
                    UITabBarItem(title: x.last, image: UIImage(systemName: x[0]) ?? UIImage(systemName: "circle"), tag: i)
                }, animated: false)
            }
            let a = CamCubuk.renk(o["a"] as? String), k = CamCubuk.renk(o["k"] as? String)
            bar.tintColor = UIColor { $0.userInterfaceStyle == .dark ? k : a }
            if let n = (o["s"] as? NSNumber)?.intValue, let it = bar.items, it.indices.contains(n), bar.selectedItem !== it[n] { bar.selectedItem = it[n] }
            web?.bringSubviewToFront(bar)
        }
        bar.isHidden = !gor
    }

    func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
        web?.evaluateJavaScript("window.yerelSec&&window.yerelSec(\(item.tag))", completionHandler: nil)
    }

    private static func renk(_ h: String?) -> UIColor {
        guard let h = h, h.count == 7, let v = Int(h.dropFirst(), radix: 16) else { return .systemIndigo }
        return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }

    static func hazirla(_ cfg: WKWebViewConfiguration) {
        guard #available(iOS 26.0, *) else { return }
        cfg.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }

    private static let js = #"""
    (function(){
     var SF={ekle:'plus',fisler:'doc.text.fill',kiyas:'chart.bar.fill',urun:'basket.fill',karsi:'scalemass.fill',cal:'calendar',ot:'clock.fill',lv:'sun.max.fill',pay:'creditcard.fill',sum:'chart.bar.fill',set:'gearshape.fill',i:'pills.fill',g:'clock.arrow.circlepath',home:'square.grid.2x2.fill',meter:'gauge',add:'plus.circle.fill',list:'list.bullet',cmp:'chart.bar.fill',car:'car.fill'};
     var r=document.documentElement,son='',bek=0;
     var c=document.createElement('style');c.textContent='html[data-yerel] :is(nav,.tabs){opacity:0!important;-webkit-backdrop-filter:none!important;backdrop-filter:none!important;transition:none!important}';document.head.appendChild(c);
     function N(){var l=document.querySelectorAll('nav button[data-v]');return Array.from(l.length?l:document.querySelectorAll('.tabs button[data-t]'))}
     function yolla(o){var s=JSON.stringify(o);if(s===son)return;son=s;try{window.webkit.messageHandlers.fis.postMessage({cmd:'sekme',data:s})}catch(e){}}
     function bak(){bek=0;var cam=r.getAttribute('data-theme')==='cam'||r.hasAttribute('data-cam'),l=cam?N():[],g=l.length>0;
      if(g!==r.hasAttribute('data-yerel'))r.toggleAttribute('data-yerel',g);
      if(g){var q=l[0].getBoundingClientRect(),e=document.elementFromPoint(q.left+q.width/2,q.top+q.height/2);if(e&&!l[0].parentNode.contains(e))g=false}
      var R=window.camRenkler||{};
      yolla({l:l.map(function(b){var k=b.dataset.v||b.dataset.t;return[SF[k]||'circle',k==='ot'?'Mesai':b.textContent.trim()]}),s:l.findIndex(function(b){return b.classList.contains('on')||b.getAttribute('aria-selected')==='true'||b.getAttribute('aria-pressed')==='true'}),g:g,a:R.a||'#6a45f0',k:R.k||'#b9a6ff'})}
     function iste(){if(!bek)bek=setTimeout(bak,40)}
     window.yerelSec=function(i){var b=N()[i];if(b)b.click();iste()};
     new MutationObserver(iste).observe(r,{subtree:true,childList:true,attributes:true,attributeFilter:['class','style','hidden','open','aria-selected','aria-pressed','data-theme','data-cam']});
     addEventListener('pagehide',function(){yolla({l:[],g:false})});addEventListener('pageshow',function(){son='';iste()});addEventListener('resize',iste);bak()})();
    """#
}
