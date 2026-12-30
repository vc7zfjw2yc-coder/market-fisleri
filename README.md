# Market Fişlerim

Market fişlerini kaydet, aylık ve yıllık harcamalarını kıyasla. İnternetsiz çalışır, fişler telefonda saklanır.

- Fiş ekle: karekodu kamerayla canlı okut (tarih, tutar, KDV, fiş no otomatik dolar); karekod yoksa fişin fotoğrafını çek, yazılar telefonda okunup market, tarih, toplam ve ürünler doldurulur (iPhone: Apple Vision, Android: ML Kit, internetsiz)
- Fişler: aya göre süz, market/ürün ara, düzenle, sil; yedek kopyala / yükle
- Kıyas: bu ay / geçen ay / geçen yıl aynı ay, ay ay iki yıl yan yana, yıllar, marketler, kategoriler
- Ürünler: her ürünün ilk ve son birim fiyatı, yüzde değişim

## İndirme
- **Android:** Actions → "Android APK derle" → en son çalışma → Artifacts → `MarketFislerim-Android`
- **iPhone:** Actions → "iPhone IPA derle" → Artifacts → `MarketFislerim-iPhone` → Sideloadly ile kur (Mac sunucusu doluysa Codemagic: `codemagic.yaml`)

Yönetici: Ali Kıyak

## iPhone: Araçlarım (Vardiya + Market Fişlerim tek uygulamada)
Ücretsiz Apple hesabındaki 3 uygulama sınırı için iki uygulama tek IPA'da: açılışta menü, sol alttaki ⌂ düğmesiyle (ya da soldan kaydırarak) menüye dönülür.
Actions → "iPhone birleşik IPA derle" → Artifacts → `Araclarim-iPhone` → Sideloadly ile kur. Bölümler: Vardiya Takvimi, Market Fişlerim, Fatura Takip, İlaç Takip (`birlesik/ilac`: kaç günde bir içildiğine göre hatırlatır, bildirimdeki "İçtim" ile kaydeder). Vardiya sayfası her derlemede `vardiya-takvimi` deposundan alınır.
