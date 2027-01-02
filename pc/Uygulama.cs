using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Media;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.Wpf;
using QRCoder;

namespace AracPanosu;

/// Araçlarım'ın PC penceresi: telefondaki sayfaların aynısı (www.zip), kayıtlar telefonla şifreli eşitlenir (esit/pc.html). Yönetici: Ali Kıyak
public sealed class Uygulama : Window
{
    const string Ev = "araclarim.pano", Gelis = "/t", Gidis = "/b";
    static Uygulama? acik;
    readonly WebView2 web = new() { DefaultBackgroundColor = System.Drawing.Color.FromArgb(17, 18, 20) };
    readonly Anahtar anahtar;
    readonly string klasor;
    readonly CancellationTokenSource iptal = new();
    readonly bool[] bagli = new bool[Mqtt.Sunucular.Length];
    readonly SortedDictionary<ulong, byte[]?[]> parca = new();
    readonly SemaphoreSlim sira = new(1, 1);
    string? gidecek;
    bool hazir;
    public WebView2 Web => web;

    public static void Ac() => Ac(null);
    string? ilkSayfa;
    public static void Ac(string? sayfa)
    {
        if (acik == null) { acik = new Uygulama(Pano.Anahtar, Ayar.Klasor) { ilkSayfa = sayfa }; acik.Show(); }
        else if (sayfa != null) acik.Ver(new { c = "git", s = sayfa });
        if (acik.WindowState == WindowState.Minimized) acik.WindowState = WindowState.Normal;
        acik.Activate();
    }
    public Uygulama(Anahtar a, string klasor)
    {
        anahtar = a; this.klasor = klasor;
        Title = "Araçlarım"; Width = 1180; Height = 820; MinWidth = 760; MinHeight = 520; Background = new SolidColorBrush(Color.FromRgb(17, 18, 20)); WindowStartupLocation = WindowStartupLocation.CenterScreen;
        Content = web;
        Loaded += async (_, _) => await Baslat();
        Closed += (_, _) => { EkranDur(); iptal.Cancel(); web.Dispose(); if (acik == this) acik = null; };
    }

    /// Sayfalar programın içinden çıkarılır; yeni sürümde yenilenir
    static string Sayfalar(string klasor)
    {
        var hedef = Path.Combine(klasor, "www"); var im = Path.Combine(hedef, "surum.txt");
        using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("www.zip")!;
        var ozet = Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(s)); s.Position = 0;
        if (File.Exists(im) && File.ReadAllText(im) == ozet) return hedef;
        if (Directory.Exists(hedef)) Directory.Delete(hedef, true);
        Directory.CreateDirectory(hedef);
        using (var z = new ZipArchive(s)) z.ExtractToDirectory(hedef, true);
        File.WriteAllText(im, ozet);
        return hedef;
    }
    async Task Baslat()
    {
        try
        {
            var www = Sayfalar(klasor);
            var c = await CoreWebView2Environment.CreateAsync(null, Path.Combine(klasor, "web"), new CoreWebView2EnvironmentOptions { Language = "tr-TR" });
            await web.EnsureCoreWebView2Async(c);
            var k = web.CoreWebView2;
            k.SetVirtualHostNameToFolderMapping(Ev, www, CoreWebView2HostResourceAccessKind.Deny);
            k.Settings.AreDevToolsEnabled = false; k.Settings.IsStatusBarEnabled = false; k.Settings.IsPasswordAutosaveEnabled = false; k.Settings.IsGeneralAutofillEnabled = false;
            k.NewWindowRequested += (_, e) => { e.Handled = true; Disari(e.Uri); };
            k.NavigationStarting += (_, e) => { if (!Bizim(e.Uri)) { e.Cancel = true; Disari(e.Uri); } };
            k.FrameNavigationStarting += (_, e) => { if (!Bizim(e.Uri)) e.Cancel = true; };
            k.PermissionRequested += (_, e) => { if (e.PermissionKind != CoreWebView2PermissionKind.ClipboardRead) e.State = CoreWebView2PermissionState.Deny; };   // PC'nin konumu park yerinin üstüne yazılmasın
            k.LaunchingExternalUriScheme += (_, e) => e.Cancel = true;
            k.WebMessageReceived += (_, e) => { if (Bizim(e.Source)) Gelen(e.TryGetWebMessageAsString()); };
            k.Navigate($"https://{Ev}/esit/pc.html");
        }
        catch (Exception e)
        {
            if (acik == this) MessageBox.Show(e is WebView2RuntimeNotFoundException ? "Bu pencere için Windows'un Microsoft Edge WebView2 parçası gerekiyor. Edge'i güncelleyip yeniden dene." : "Araçlarım açılamadı: " + e.Message, "Araçlarım");
            Close();
        }
    }
    static bool Bizim(string u) => u.StartsWith($"https://{Ev}/", StringComparison.OrdinalIgnoreCase) || u is "about:blank" || u.StartsWith($"blob:https://{Ev}/", StringComparison.OrdinalIgnoreCase);
    static void Disari(string u) { if (Uri.TryCreate(u, UriKind.Absolute, out var x) && x.Scheme is "https" or "http") try { Process.Start(new ProcessStartInfo(x.AbsoluteUri) { UseShellExecute = true }); } catch { } }

    void Ver(object o) { if (hazir && !iptal.IsCancellationRequested) web.CoreWebView2?.PostWebMessageAsString(JsonSerializer.Serialize(o)); }
    void Gelen(string s)
    {
        using var d = JsonDocument.Parse(s); var c = d.RootElement.GetProperty("c").GetString();
        if (c == "ac") Disari(d.RootElement.GetProperty("u").GetString() ?? "");
        else if (c is "kadran" or "is") Emir(c == "is" ? Anahtar.IsEk : Anahtar.KadranEk, d.RootElement.GetProperty("d").GetString() ?? "{}");
        else if (c == "ekran") EkranGiris(d.RootElement.GetProperty("d").GetString() ?? "{}");
        else if (c == "ekranDur") EkranDur();
        else if (c == "yolla") { gidecek = d.RootElement.GetProperty("d").GetString(); _ = Yolla(); }
        else if (c == "hazir")
        {
            var ilk = !hazir; hazir = true;
            using var g = new QRCodeGenerator(); using var q = g.CreateQrCode("araclarim://pc?tam=1&k=" + anahtar.Metin, QRCodeGenerator.ECCLevel.M); using var p = new PngByteQRCode(q);
            Ver(new { c = "kod", r = "data:image/png;base64," + Convert.ToBase64String(p.GetGraphic(8)) });
            if (Pano.Ayar.SaatSon is { } sn && acik == this) Saat(sn);
            if (ilkSayfa != null) { Ver(new { c = "git", s = ilkSayfa }); ilkSayfa = null; }
            if (ilk) Baglan(); else Ver(new { c = "hat", ok = bagli.Any(x => x) });
        }
    }
    void Baglan()
    {
        for (var i = 0; i < Mqtt.Sunucular.Length; i++)
        {
            var n = i;
            var m = new Mqtt(Mqtt.Sunucular[n], anahtar.Konu + Gelis + "/+", d => { if (anahtar.Ac(d, Gelis) is byte[] v) Dispatcher.BeginInvoke(() => Parca(v)); },
                b => Dispatcher.BeginInvoke(() => { bagli[n] = b; Ver(new { c = "hat", ok = bagli.Any(x => x) }); }));
            _ = Task.Run(() => m.Calis(iptal.Token));
            var s = new Mqtt(Mqtt.Sunucular[n], anahtar.Konu + Anahtar.SaatEk, d => { if (anahtar.Ac(d, Anahtar.SaatEk) is byte[] v && SaatBilgi.Oku(v) is { t: > 0 } b) Dispatcher.BeginInvoke(() => Saat(b)); });
            _ = Task.Run(() => s.Calis(iptal.Token));
            var g = new Mqtt(Mqtt.Sunucular[n], anahtar.Konu + Anahtar.AyrintiEk, d => { if (anahtar.Ac(d, Anahtar.AyrintiEk) is byte[] v) Dispatcher.BeginInvoke(() => Ver(new { c = "ayrinti", d = Encoding.UTF8.GetString(v) })); });
            _ = Task.Run(() => g.Calis(iptal.Token));
            var h = new Mqtt(Mqtt.Sunucular[n], anahtar.Konu + Anahtar.GecmisEk, d => { if (anahtar.Ac(d, Anahtar.GecmisEk) is byte[] v) try { var j = Acik(v); Dispatcher.BeginInvoke(() => Ver(new { c = "saglik", d = j })); } catch (InvalidDataException) { } });
            _ = Task.Run(() => h.Calis(iptal.Token));
        }
    }
    CancellationTokenSource? ekranIptal; Mqtt[] ekran = Array.Empty<Mqtt>();
    /// Telefondaki uygulamanın ekranı: yalnız o sayfa açıkken bağlanır. Görüntü gelir, fare ve klavye gider
    void EkranGiris(string m)
    {
        if (ekranIptal == null)
        {
            ekranIptal = CancellationTokenSource.CreateLinkedTokenSource(iptal.Token); var t = ekranIptal.Token;
            ekran = Mqtt.Sunucular.Select(u => new Mqtt(u, anahtar.Konu + Anahtar.EkranEk, d =>
            {
                if (anahtar.Ac(d, Anahtar.EkranEk) is not { Length: >= 4 } v) return;
                var no = System.Buffers.Binary.BinaryPrimitives.ReadUInt32BigEndian(v); var r = Convert.ToBase64String(v, 4, v.Length - 4);
                Dispatcher.BeginInvoke(() => { if (!t.IsCancellationRequested) Ver(new { c = "ekran", n = no, r }); });
            })).ToArray();
            foreach (var x in ekran) _ = Task.Run(() => x.Calis(t));
        }
        var s = anahtar.Kapat(Encoding.UTF8.GetBytes(m), Anahtar.GirisEk);
        foreach (var x in ekran) _ = x.Gonder(anahtar.Konu + Anahtar.GirisEk, s);
    }
    void EkranDur() { ekranIptal?.Cancel(); ekranIptal = null; ekran = Array.Empty<Mqtt>(); }
    static string Acik(byte[] z) { using var y = new DeflateStream(new MemoryStream(z), CompressionMode.Decompress); using var o = new StreamReader(y, Encoding.UTF8); return o.ReadToEnd(); }
    readonly Dictionary<string, int> emirNo = new();
    /// İş telefona gider, sunucu saklar; yenisi geldiyse eskisi yeniden denenmez
    void Emir(string ek, string m)
    {
        var no = emirNo[ek] = emirNo.GetValueOrDefault(ek) + 1; var d = anahtar.Kapat(Encoding.UTF8.GetBytes(m), ek);
        foreach (var u in Mqtt.Sunucular) _ = Task.Run(async () =>
        {
            for (var i = 0; i < 4 && emirNo[ek] == no; i++) { try { await Mqtt.Yayinla(u, anahtar.Konu + ek, d); return; } catch { await Task.Delay(3000); } }
        });
    }
    void Saat(SaatBilgi b) => Ver(new { c = "saat", d = JsonSerializer.Serialize(new { b.t, b.kadran, b.emir, b.fav, b.gizli, b.resim, b.pil, b.biter, sarj = b.Sarjda(DateTime.Now), b.nabiz }) });
    /// 8 bayt an, sıra, adet, içerik: aynı anın bütün parçaları gelince açılır
    void Parca(byte[] v)
    {
        if (v.Length < 11 || iptal.IsCancellationRequested) return;
        var t = System.Buffers.Binary.BinaryPrimitives.ReadUInt64BigEndian(v); int s = v[8], n = v[9];
        if (s >= n) return;
        if (!parca.TryGetValue(t, out var l)) parca[t] = l = new byte[]?[n];
        if (l.Length != n) return;
        l[s] = v[10..];
        if (l.Any(x => x == null)) { while (parca.Count > 6) parca.Remove(parca.Keys.First()); return; }
        try
        {
            using var z = new DeflateStream(new MemoryStream(l.SelectMany(x => x!).ToArray()), CompressionMode.Decompress); using var r = new StreamReader(z, Encoding.UTF8);
            Ver(new { c = "hal", d = r.ReadToEnd() });
        }
        catch (InvalidDataException) { }
        foreach (var k in parca.Keys.Where(x => x < t).ToList()) parca.Remove(k);
    }
    /// Aynı anda tek gönderim; arada yenisi geldiyse en sonuncusu gider
    async Task Yolla()
    {
        await sira.WaitAsync();
        try
        {
            while (gidecek is string g)
            {
                gidecek = null;
                var d = anahtar.Kapat(Encoding.UTF8.GetBytes(g), Gidis);
                await Task.WhenAll(Mqtt.Sunucular.Select(u => Task.Run(async () => { try { await Mqtt.Yayinla(u, anahtar.Konu + Gidis, d); } catch { } })));
            }
        }
        finally { sira.Release(); }
    }

    static string OrnekGecmis()
    {
        var b = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(); var g = new DateTimeOffset(DateTime.Today).ToUnixTimeMilliseconds();
        return JsonSerializer.Serialize(new { t = b, hedef = 7000, gun = new[] { new { g, ad = 5200, km = 3.4, kc = 180, dk = 48, uy = 420, nb = 71, al = 54, us = 118, ox = 97, st = 32 } }, uyku = Array.Empty<int>(), nabiz = Enumerable.Range(0, 96).Select(i => new[] { b - (96 - i) * 300000L, 65 + i * 7 % 23 }), vucut = Array.Empty<int>(), pil = Array.Empty<int>() });
    }
    /// Derlemede çalışır: telefonun yerine örnek kayıt yollar, pencere gösterir mi ve değişiklik geri gelir mi bakar
    public static int Sina(string klasor)
    {
        Directory.CreateDirectory(klasor); var not = new StringBuilder(); var hata = 1;
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var a = Anahtar.Yeni(); var w = new Uygulama(a, Path.Combine(Path.GetTempPath(), "arac-sina")); w.Show();
        byte[]? pc = null; var ic = new CancellationTokenSource();
        foreach (var u in Mqtt.Sunucular) _ = Task.Run(() => new Mqtt(u, a.Konu + Gidis, d => pc = d).Calis(ic.Token));
        app.Dispatcher.BeginInvoke(async () =>
        {
            async Task Resim(string ad) { using var f = File.Create(Path.Combine(klasor, ad)); await w.web.CoreWebView2.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Png, f); }
            try
            {
                for (var i = 0; i < 60 && !w.hazir; i++) await Task.Delay(500);
                await Task.Delay(4000); await Resim("9.png");
                var sayfa = new Dictionary<string, string> { ["marketFisleri.v1"] = "[{\"id\":\"f1\",\"date\":\"2027-01-01\",\"store\":\"Örnek Market\",\"total\":250.5,\"vat\":2,\"no\":\"1\",\"vkn\":\"\",\"raw\":\"" + Convert.ToBase64String(System.Security.Cryptography.RandomNumberGenerator.GetBytes(90000)) + "\",\"items\":[],\"created\":1}]", ["ilac_v1"] = "{\"ilac\":[],\"kayit\":[]}", ["dg_seed1_p1"] = "1", ["dogalgaz_v9_records_2026"] = "[{\"id\":1,\"season\":\"2026\",\"month\":\"Ocak\",\"m3\":50,\"tl\":700}]" };
                var j = JsonSerializer.SerializeToUtf8Bytes(new { t = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), sayfa, onay = new { }, yol = new { toplam = 1000, gecmis = Array.Empty<int>() } });
                var ms = new MemoryStream(); using (var z = new DeflateStream(ms, CompressionLevel.Optimal, true)) z.Write(j);
                var b = ms.ToArray(); var n = (b.Length + 59999) / 60000;
                for (var i = 0; i < n; i++)
                {
                    var x = new byte[10]; System.Buffers.Binary.BinaryPrimitives.WriteUInt64BigEndian(x, 12345); x[8] = (byte)i; x[9] = (byte)n;
                    var d = a.Kapat(x.Concat(b.Skip(i * 60000).Take(60000)).ToArray(), Gelis); var no = i;
                    await Task.WhenAll(Mqtt.Sunucular.Select(u => Task.Run(async () => { try { await Mqtt.Yayinla(u, a.Konu + Gelis + "/" + no, d); } catch (Exception e) { lock (not) not.AppendLine("YAYIN " + e.Message); } })));
                }
                await Task.Delay(7000);
                var say = await w.web.ExecuteScriptAsync("JSON.stringify([!!taban,JSON.parse(localStorage.getItem('marketFisleri.v1')||'[]').length,sayfa])"); not.AppendLine($"PENCERE parça {n} {say}");
                await Resim("10.png"); await w.web.ExecuteScriptAsync("git('fis')"); await Task.Delay(2500); await Resim("11.png");
                await w.web.ExecuteScriptAsync("(()=>{const l=frames[0].localStorage,a=JSON.parse(l.getItem('marketFisleri.v1'));a.push({id:'pc1',date:'2027-01-02',store:'PC',total:10,items:[],created:2});l.setItem('marketFisleri.v1',JSON.stringify(a))})()");
                var s = "";
                for (var i = 0; i < 40 && !s.Contains("pc1"); i++) { await Task.Delay(500); if (pc is byte[] q && a.Ac(q, Gidis) is byte[] g) s = Encoding.UTF8.GetString(g); }
                not.AppendLine("GERİ " + s); if (say.Contains("true") && s.Contains("pc1")) { hata = 0; not.AppendLine("TAMAM pencere"); } else not.AppendLine("HATA pencere");
                byte[]? em = null; foreach (var u in Mqtt.Sunucular) _ = Task.Run(() => new Mqtt(u, a.Konu + Anahtar.KadranEk, d => em = d).Calis(ic.Token));
                w.Saat(new SaatBilgi { t = 5, kadran = "Kaplumbağa", fav = { 582, 585 } });
                await w.web.ExecuteScriptAsync("git('saat')"); await Task.Delay(4000); await Resim("12.png");
                await w.web.ExecuteScriptAsync("frames[0].document.querySelector('.k').click()"); await Task.Delay(1500); await Resim("13.png");
                await w.web.ExecuteScriptAsync("frames[0].document.getElementById('o').click()");
                for (var i = 0; i < 40 && em == null; i++) await Task.Delay(500);
                var es = em != null && a.Ac(em, Anahtar.KadranEk) is byte[] eb ? Encoding.UTF8.GetString(eb) : ""; not.AppendLine("EMİR " + es); await Resim("14.png");
                if (!es.Contains("\"n\"")) { hata = 1; not.AppendLine("HATA emir"); } else not.AppendLine("TAMAM emir");
                foreach (var u in Mqtt.Sunucular) await Mqtt.Yayinla(u, a.Konu + Anahtar.KadranEk, Array.Empty<byte>());
                byte[]? isv = null; foreach (var u in Mqtt.Sunucular) _ = Task.Run(() => new Mqtt(u, a.Konu + Anahtar.IsEk, d => isv = d).Calis(ic.Token));
                var ay = a.Kapat(Encoding.UTF8.GetBytes("{\"t\":5,\"gunler\":[],\"pil\":[],\"sayac\":[{\"id\":\"cay\",\"ad\":\"Çay\",\"dk\":15}],\"not\":[],\"stil\":[\"Kendi yazısı\",\"iPhone\"],\"renk\":[],\"gor\":{\"ad\":\"Kaplumbağa\",\"yazili\":true,\"boya\":false,\"ac\":{\"date\":true}}}"), Anahtar.AyrintiEk);
                foreach (var u in Mqtt.Sunucular) await Mqtt.Yayinla(u, a.Konu + Anahtar.AyrintiEk, ay);
                await w.web.ExecuteScriptAsync("git('saatim')"); await Task.Delay(3500); await Resim("15.png");
                var bas = await w.web.ExecuteScriptAsync("(()=>{const b=frames[0].document.querySelector('[data-bas]');if(b)b.click();return !!b})()");
                for (var i = 0; i < 40 && isv == null; i++) await Task.Delay(500);
                var iss = isv != null && a.Ac(isv, Anahtar.IsEk) is byte[] ib ? Encoding.UTF8.GetString(ib) : ""; not.AppendLine("İŞ " + bas + " " + iss);
                await w.web.ExecuteScriptAsync("git('ayar')"); await Task.Delay(2500); await Resim("16.png");
                if (!iss.Contains("sayacBas")) { hata = 1; not.AppendLine("HATA iş"); } else not.AppendLine("TAMAM iş");
                // sağlık geçmişi ve ekran aynası
                var hz = new MemoryStream(); using (var z = new DeflateStream(hz, CompressionLevel.Optimal, true)) z.Write(Encoding.UTF8.GetBytes(OrnekGecmis()));
                foreach (var u in Mqtt.Sunucular) await Mqtt.Yayinla(u, a.Konu + Anahtar.GecmisEk, a.Kapat(hz.ToArray(), Anahtar.GecmisEk));
                await w.web.ExecuteScriptAsync("git('saglik','nabiz')"); await Task.Delay(3500); await Resim("17.png");
                var sg = await w.web.ExecuteScriptAsync("!!saglik&&saglik.nabiz.length"); not.AppendLine(sg == "96" ? "TAMAM sağlık" : "HATA sağlık " + sg); if (sg != "96") hata = 1;
                var girdi = new List<string>(); uint kare = 0; var tel = Array.Empty<Mqtt>(); var jm = new MemoryStream(); var jk = new System.Windows.Media.Imaging.JpegBitmapEncoder(); jk.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(System.Windows.Media.Imaging.BitmapSource.Create(624, 1350, 96, 96, PixelFormats.Gray8, null, Enumerable.Range(0, 624 * 1350).Select(i => (byte)(i / 624 / 6)).ToArray(), 624))); jk.Save(jm); var resim = jm.ToArray();
                tel = Mqtt.Sunucular.Select(u => new Mqtt(u, a.Konu + Anahtar.GirisEk, d =>
                {
                    if (a.Ac(d, Anahtar.GirisEk) is not byte[] v) return;
                    byte[] y; lock (girdi) { girdi.Add(Encoding.UTF8.GetString(v)); var b4 = new byte[4]; System.Buffers.Binary.BinaryPrimitives.WriteUInt32BigEndian(b4, ++kare); y = b4.Concat(kare <= 2 ? resim : Array.Empty<byte>()).ToArray(); if (kare > 12) return; }
                    foreach (var x in tel) _ = x.Gonder(a.Konu + Anahtar.EkranEk, a.Kapat(y, Anahtar.EkranEk));
                })).ToArray();
                foreach (var x in tel) _ = Task.Run(() => x.Calis(ic.Token));
                await Task.Delay(3000); await w.web.ExecuteScriptAsync("git('ekran')"); await Task.Delay(8000);
                await w.web.ExecuteScriptAsync("(()=>{const w=frames[0],t=w.document.getElementById('t'),b=t.getBoundingClientRect();for(const e of ['pointerdown','pointerup'])t.dispatchEvent(new w.PointerEvent(e,{clientX:b.left+b.width/2,clientY:b.top+b.height/4,button:0,pointerId:1,bubbles:true}))})()");
                await Task.Delay(3000); await Resim("18.png");
                var eg = await w.web.ExecuteScriptAsync("frames[0].document.getElementById('g').naturalWidth"); bool dk; lock (girdi) dk = girdi.Any(x => x.Contains("[\"t\",0.5"));
                not.AppendLine($"EKRAN resim {eg} dokunuş {dk} giriş {girdi.Count}"); if (eg is "0" or "null" || !dk) { hata = 1; not.AppendLine("HATA ekran"); } else not.AppendLine("TAMAM ekran");
                foreach (var u in Mqtt.Sunucular) await Mqtt.Yayinla(u, a.Konu + Anahtar.GecmisEk, Array.Empty<byte>());
                foreach (var u in Mqtt.Sunucular) { await Mqtt.Yayinla(u, a.Konu + Anahtar.IsEk, Array.Empty<byte>()); await Mqtt.Yayinla(u, a.Konu + Anahtar.AyrintiEk, Array.Empty<byte>()); }
                foreach (var u in Mqtt.Sunucular) { for (var i = 0; i < n; i++) await Mqtt.Yayinla(u, a.Konu + Gelis + "/" + i, Array.Empty<byte>()); await Mqtt.Yayinla(u, a.Konu + Gidis, Array.Empty<byte>()); }
            }
            catch (Exception e) { not.AppendLine("HATA " + e); }
            File.WriteAllText(Path.Combine(klasor, "pencere.txt"), not.ToString()); ic.Cancel(); app.Shutdown(hata);
        });
        return app.Run();
    }
}
