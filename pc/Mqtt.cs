using System.Net.WebSockets;
using System.Text;

namespace AracPanosu;

/// Küçük MQTT 3.1.1 istemcisi: bağlanır, konuyu dinler, koparsa yeniden dener
public sealed class Mqtt
{
    public static readonly string[] Sunucular = { "wss://broker.hivemq.com:8884/mqtt", "wss://broker.emqx.io:8084/mqtt" };
    readonly string adres, konu;
    readonly Action<byte[]> geldi;
    readonly Action<bool>? durum;
    volatile Func<byte[], Task>? yol;
    /// Açık bağlantıdan hemen yollar, sunucu saklamaz (ekran aynasının fare ve klavyesi)
    public async Task Gonder(string k, byte[] d) { if (yol is { } y) try { await y(Paket(0x30, Metin(k).Concat(d).ToArray())); } catch { } }
    public Mqtt(string adres, string konu, Action<byte[]> geldi, Action<bool>? durum = null) { this.adres = adres; this.konu = konu; this.geldi = geldi; this.durum = durum; }

    static byte[] Metin(string s) { var b = Encoding.UTF8.GetBytes(s); return new[] { (byte)(b.Length >> 8), (byte)b.Length }.Concat(b).ToArray(); }
    static byte[] Paket(byte bas, byte[] g)
    {
        var p = new List<byte> { bas }; var n = g.Length;
        do { var b = (byte)(n % 128); n /= 128; if (n > 0) b |= 128; p.Add(b); } while (n > 0);
        p.AddRange(g); return p.ToArray();
    }
    public async Task Calis(CancellationToken iptal)
    {
        var bekle = 5;
        while (!iptal.IsCancellationRequested)
        {
            try { await Oturum(iptal, () => bekle = 5); }
            catch (Exception) when (!iptal.IsCancellationRequested) { }
            catch (OperationCanceledException) { return; }
            durum?.Invoke(false);
            try { await Task.Delay(TimeSpan.FromSeconds(bekle), iptal); } catch (OperationCanceledException) { return; }
            bekle = Math.Min(60, bekle * 2);
        }
    }
    async Task Oturum(CancellationToken dis, Action baglandi)
    {
        using var ic = CancellationTokenSource.CreateLinkedTokenSource(dis);
        using var ws = new ClientWebSocket();
        ws.Options.AddSubProtocol("mqtt");
        using (var sure = CancellationTokenSource.CreateLinkedTokenSource(ic.Token)) { sure.CancelAfter(15000); await ws.ConnectAsync(new Uri(adres), sure.Token); }
        var kilit = new SemaphoreSlim(1, 1);
        async Task Yolla(byte[] d) { await kilit.WaitAsync(ic.Token); try { await ws.SendAsync(d, WebSocketMessageType.Binary, true, ic.Token); } finally { kilit.Release(); } }
        var g = Metin("MQTT").Concat(new byte[] { 4, 2, 0, 60 }).Concat(Metin("arcpc" + Guid.NewGuid().ToString("N")[..16])).ToArray();
        await Yolla(Paket(0x10, g));
        var sonGelen = DateTime.UtcNow;
        // uyku sonrası ölü bağlantı: 75 saniye ses gelmezse kopar
        var nabiz = Task.Run(async () =>
        {
            while (!ic.IsCancellationRequested)
            {
                await Task.Delay(25000, ic.Token);
                if ((DateTime.UtcNow - sonGelen).TotalSeconds > 75) { ic.Cancel(); return; }
                await Yolla(Paket(0xC0, Array.Empty<byte>()));
            }
        }, ic.Token);
        try
        {
            var tampon = new List<byte>(); var ara = new byte[16384];
            while (true)
            {
                var r = await ws.ReceiveAsync(ara, ic.Token);
                if (r.MessageType == WebSocketMessageType.Close) return;
                sonGelen = DateTime.UtcNow;
                tampon.AddRange(ara.AsSpan(0, r.Count).ToArray());
                if (tampon.Count > 1_000_000) return;
                while (tampon.Count >= 2)
                {
                    int n = 0, carp = 1, i = 1; var tam = false;
                    while (i < tampon.Count && i < 5) { n += (tampon[i] & 127) * carp; carp *= 128; if ((tampon[i++] & 128) == 0) { tam = true; break; } }
                    if (!tam) { if (i >= 5) return; break; }
                    if (tampon.Count < i + n) break;
                    var bas = tampon[0]; var v = tampon.GetRange(i, n).ToArray(); tampon.RemoveRange(0, i + n);
                    if (bas >> 4 == 2)
                    {
                        if (v.Length < 2 || v[1] != 0) return;
                        await Yolla(Paket(0x82, new byte[] { 0, 1 }.Concat(Metin(konu)).Append((byte)0).ToArray()));
                        yol = Yolla; baglandi(); durum?.Invoke(true);
                    }
                    else if (bas >> 4 == 3 && v.Length >= 2)
                    {
                        var u = v[0] << 8 | v[1]; var b2 = 2 + u + (((bas >> 1) & 3) > 0 ? 2 : 0);
                        if (v.Length > b2) geldi(v[b2..]);
                    }
                }
            }
        }
        finally { yol = null; ic.Cancel(); try { await nabiz; } catch { } }
    }
    /// Sınama: saklanan tek mesaj yollar (boş veri saklananı siler)
    public static async Task Yayinla(string adres, string konu, byte[] d)
    {
        using var ws = new ClientWebSocket(); ws.Options.AddSubProtocol("mqtt");
        using var c = new CancellationTokenSource(20000);
        await ws.ConnectAsync(new Uri(adres), c.Token);
        await ws.SendAsync(Paket(0x10, Metin("MQTT").Concat(new byte[] { 4, 2, 0, 60 }).Concat(Metin("arct" + Guid.NewGuid().ToString("N")[..16])).ToArray()), WebSocketMessageType.Binary, true, c.Token);
        await ws.ReceiveAsync(new byte[256], c.Token);
        await ws.SendAsync(Paket(0x31, Metin(konu).Concat(d).ToArray()), WebSocketMessageType.Binary, true, c.Token);
        await Task.Delay(1500);
    }
}
