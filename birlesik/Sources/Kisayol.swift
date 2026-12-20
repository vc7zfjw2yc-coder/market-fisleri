import AppIntents

/// Kısayollar'da "Araçlarım › Yolculuğu başlat / bitir" işlemleri.
/// Uygulamayı açmadan arka planda çalışır; telefon kilitliyken de (CarPlay otomasyonu) işe yarar.
@available(iOS 16.0, *)
struct YolculukBaslatIntent: AppIntent {
    static var title: LocalizedStringResource = "Yolculuğu başlat"
    static var description = IntentDescription("GPS ile gidilen km'yi saymaya başlar.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { Yolculuk.ortak.baslat() }
        return .result()
    }
}

@available(iOS 16.0, *)
struct YolculukBitirIntent: AppIntent {
    static var title: LocalizedStringResource = "Yolculuğu bitir"
    static var description = IntentDescription("Yolculuğu bitirir, km'yi kaydeder ve park yerini işaretler.")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await MainActor.run { Yolculuk.ortak.bitir() }
        try? await Task.sleep(nanoseconds: 4_000_000_000)   // park konumu alınana kadar süreç canlı kalsın
        return .result()
    }
}
