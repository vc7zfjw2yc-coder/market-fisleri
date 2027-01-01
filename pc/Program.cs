using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Microsoft.Win32;

namespace AracPanosu;

/// Araç Panosu: masaüstünde duran pencere. Bilgiler Araçlarım'dan şifreli gelir. Yönetici: Ali Kıyak
public static class Program
{
    const string Cik = @"Local\AracPanosu.Kapan", Tek = @"Local\AracPanosu.Tek";
    static string Yer => Path.Combine(Ayar.Klasor, "AracPanosu.exe");

    [STAThread]
    public static int Main(string[] args)
    {
        if (args.Length == 2 && args[0] == "--sina") return Sinama.Calis(args[1]);
        if (args.Length == 2 && args[0] == "--sina-pencere") return Uygulama.Sina(args[1]);
        var ben = Environment.ProcessPath ?? "";
        // çalışan eski kopya kapanır
        using var kapan = new EventWaitHandle(false, EventResetMode.ManualReset, Cik);
        var tek = new Mutex(false, Tek); var aldim = false;
        try { aldim = tek.WaitOne(0); } catch (AbandonedMutexException) { aldim = true; }
        if (!aldim) { kapan.Set(); try { aldim = tek.WaitOne(8000); } catch (AbandonedMutexException) { aldim = true; } }
        if (!aldim) return 1;
        kapan.Reset();
        // ilk açılışta (ya da yeni sürümde) kendini kalıcı yerine koyar: indirilen dosya silinse de çalışır
        if (!string.Equals(ben, Yer, StringComparison.OrdinalIgnoreCase) && args.Length == 0 && ben.EndsWith("AracPanosu.exe", StringComparison.OrdinalIgnoreCase))
        {
            for (var i = 0; i < 10; i++)
            {
                try
                {
                    Directory.CreateDirectory(Ayar.Klasor); using (var g = File.OpenRead(ben)) using (var c = File.Create(Yer)) g.CopyTo(c);
                    tek.ReleaseMutex(); tek.Dispose();
                    Process.Start(new ProcessStartInfo(Yer) { UseShellExecute = false, WorkingDirectory = Ayar.Klasor });
                    return 0;
                }
                catch (IOException) { Thread.Sleep(400); }
                catch (Exception) { break; }
            }
            try { tek = new Mutex(true, Tek); } catch { }
        }
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        var bekle = new Thread(() => { kapan.WaitOne(); app.Dispatcher.BeginInvoke(() => app.Shutdown()); }) { IsBackground = true }; bekle.Start();
        Pano.Baslat();
        app.Run();
        return 0;
    }
    const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool Acilista
    {
        get { using var k = Registry.CurrentUser.OpenSubKey(Run); return k?.GetValue("AracPanosu") != null; }
        set { try { using var k = Registry.CurrentUser.CreateSubKey(Run); if (value) k.SetValue("AracPanosu", "\"" + (File.Exists(Yer) ? Yer : Environment.ProcessPath) + "\""); else k.DeleteValue("AracPanosu", false); } catch (Exception e) when (e is UnauthorizedAccessException or IOException) { } }
    }
}

/// İki pano, tek ayar dosyası ve tek anahtar
static class Pano
{
    public static readonly Ayar Ayar = Ayar.Yukle();
    public static Anahtar Anahtar = null!;
    static readonly Dictionary<bool, Pencere> acik = new();
    public static void Baslat()
    {
        var k = AracPanosu.Anahtar.Coz(Ayar.Anahtar);
        Anahtar = k ?? AracPanosu.Anahtar.Yeni();
        if (k == null) { Ayar.Anahtar = Anahtar.Metin; Ayar.Son = null; Ayar.SaatSon = null; }
        if (!Ayar.Kuruldu) { Ayar.Kuruldu = true; Program.Acilista = true; }
        if (Ayar.AracGizli && Ayar.SaatGizli) Ayar.AracGizli = false;
        Ayar.Kaydet();
        Goster();
    }
    public static bool Gizli(bool saat) => saat ? Ayar.SaatGizli : Ayar.AracGizli;
    public static void Cevir(bool saat)
    {
        if (saat) Ayar.SaatGizli = !Ayar.SaatGizli; else Ayar.AracGizli = !Ayar.AracGizli;
        Ayar.Kaydet(); Goster();
    }
    static void Goster()
    {
        foreach (var saat in new[] { false, true })
        {
            if (!Gizli(saat) && !acik.ContainsKey(saat)) { Pencere w = saat ? new SaatPencere() : new AracPencere(); acik[saat] = w; w.Show(); }
            else if (Gizli(saat) && acik.Remove(saat, out var e)) e.Close();
        }
    }
    public static Pencere? Arac => acik.GetValueOrDefault(false);
}

/// Masaüstünde duran pano penceresi: yeri, katmanı, menüsü ve internet yolu
public abstract class Pencere : Window
{
    protected readonly Ayar ayar = Pano.Ayar;
    readonly Border ic = new();
    readonly CancellationTokenSource iptal = new();
    readonly bool[] bagli = new bool[Mqtt.Sunucular.Length];
    protected bool karekod;

    protected abstract bool Saat { get; }
    protected abstract bool Bos { get; }
    protected abstract (double? X, double? Y) Yer { get; set; }
    protected abstract double Boyut { get; set; }
    protected abstract bool Ustte { get; set; }
    protected abstract DateTime? SonAn { get; }
    protected abstract FrameworkElement Kur(DateTime simdi);
    protected abstract FrameworkElement KurKod(string durum);
    protected abstract (bool Oldu, bool Yeni) Al(byte[] d);
    protected abstract void Ekle(ContextMenu m);

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetLong(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetLong(IntPtr h, int i, IntPtr v);

    protected Pencere()
    {
        WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false; ShowActivated = false; SizeToContent = SizeToContent.WidthAndHeight; WindowStartupLocation = WindowStartupLocation.Manual;
        UseLayoutRounding = true;
        karekod = Bos;
        ic.Margin = new Thickness(14); ic.Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.45, Direction = 270 };
        Content = ic;
        Loaded += (_, _) => Yerles();
        SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(this).Handle;
            SetLong(h, -20, GetLong(h, -20) | 0x80);   // Alt+Tab'da görünmez
            Katman();
        };
        MouseLeftButtonDown += (_, e) => { if (e.ClickCount == 2) { Uygulama.Ac(Saat ? "saatim" : "fatura"); return; } if (e.ButtonState == MouseButtonState.Pressed) { DragMove(); Yer = (Left, Top); ayar.Kaydet(); } };
        ContextMenuOpening += (_, _) => ContextMenu = Menu_();
        ContextMenu = new ContextMenu();
        var dk = new DispatcherTimer { Interval = TimeSpan.FromMinutes(1) }; dk.Tick += (_, _) => Ciz(); dk.Start();
        var kat = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(400) }; kat.Tick += (_, _) => Katman(); kat.Start();
        EventHandler ekran = (_, _) => Dispatcher.BeginInvoke(Yerles);
        SystemEvents.DisplaySettingsChanged += ekran;
        Closed += (_, _) => { iptal.Cancel(); dk.Stop(); kat.Stop(); SystemEvents.DisplaySettingsChanged -= ekran; };
        Dispatcher.BeginInvoke(() => { Ciz(); Yerles(); });
        Baglan();
    }
    void Baglan()
    {
        var a = Pano.Anahtar; var c = iptal.Token; var ek = Saat ? Anahtar.SaatEk : Anahtar.Ek;
        for (var i = 0; i < Mqtt.Sunucular.Length; i++)
        {
            var n = i;
            var m = new Mqtt(Mqtt.Sunucular[n], a.Konu + ek, d => Dispatcher.BeginInvoke(() => { if (!c.IsCancellationRequested && a.Ac(d, ek) is byte[] v) Geldi(v); }), b => Dispatcher.BeginInvoke(() => { if (bagli[n] != b) { bagli[n] = b; if (karekod && !c.IsCancellationRequested) Ciz(); } }));
            _ = Task.Run(() => m.Calis(c));
        }
    }
    void Geldi(byte[] v)
    {
        var (oldu, yeni) = Al(v);
        if (!oldu) return;
        var goster = yeni || karekod; karekod = false;
        if (goster) { ayar.Kaydet(); Ciz(); }
    }
    protected void Ciz()
    {
        var k = karekod || Bos ? KurKod(bagli.Any(x => x) ? "Telefon bekleniyor…" : "İnternete bağlanılıyor…") : Kur(DateTime.Now);
        k.LayoutTransform = new ScaleTransform(Boyut, Boyut);
        ic.Child = k;
        ToolTip = !karekod && SonAn is DateTime s ? "Son bilgi: " + s.ToString("d MMMM HH:mm", System.Globalization.CultureInfo.GetCultureInfo("tr-TR")) + "\nAçmak için çift tıkla, ayarlar için sağ tıkla" : null;
    }
    /// İlk açılışta sağ üst köşe, saat panosu araç panosunun altına; ekran değişince pencere dışarıda kalmaz
    void Yerles()
    {
        UpdateLayout();
        var a = SystemParameters.WorkArea;
        double x = a.Right - ActualWidth - 6, y = a.Top + 6;
        if (Saat && Pano.Arac is { IsLoaded: true } r)
        {
            r.UpdateLayout(); x = r.Left + r.ActualWidth - ActualWidth; y = r.Top + r.ActualHeight - 12;
            if (y + ActualHeight > a.Bottom) { y = r.Top; x = r.Left - ActualWidth + 12; if (x < a.Left) x = r.Left + r.ActualWidth - 12; }
        }
        x = Yer.X ?? x; y = Yer.Y ?? y;
        double sx = SystemParameters.VirtualScreenLeft, sy = SystemParameters.VirtualScreenTop;
        Left = Math.Clamp(x, sx, Math.Max(sx, sx + SystemParameters.VirtualScreenWidth - ActualWidth));
        Top = Math.Clamp(y, sy, Math.Max(sy, sy + SystemParameters.VirtualScreenHeight - ActualHeight));
    }
    int katman = -1;
    /// Masaüstüne dönülünce görünür, öbür pencerelerin altında durur
    void Katman()
    {
        var h = new WindowInteropHelper(this).Handle; if (h == IntPtr.Zero) return;
        var on = GetForegroundWindow(); if (on == h) return;
        var s = new StringBuilder(64); GetClassName(on, s, 64);
        var k = Ustte || Bos ? 1 : s.ToString() is "WorkerW" or "Progman" ? 1 : 0;
        if (k == katman) return;
        katman = k;
        const uint f = 0x1 | 0x2 | 0x10;
        if (k == 1) SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, f);
        else { SetWindowPos(h, new IntPtr(-2), 0, 0, 0, 0, f); SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, f); }
    }

    protected static MenuItem Ekle(ItemsControl ust, string ad, Action? is_, bool? tik = null) { var x = new MenuItem { Header = ad }; if (tik is bool t) x.IsChecked = t; if (is_ != null) x.Click += (_, _) => is_(); ust.Items.Add(x); return x; }
    ContextMenu Menu_()
    {
        var m = new ContextMenu();
        Ekle(m, "Araçlarım'ı aç", Uygulama.Ac).FontWeight = FontWeights.SemiBold;
        m.Items.Add(new Separator());
        Ekle(m);
        var b = Ekle(m, "Boyut", null);
        foreach (var (ad, z) in new[] { ("Küçük", 0.7), ("Orta", 0.85), ("Büyük", 1.05), ("Çok büyük", 1.3) }) Ekle(b, ad, () => { Boyut = z; Degisti(); Yerles(); }, Math.Abs(Boyut - z) < 0.01);
        m.Items.Add(new Separator());
        foreach (var s in new[] { false, true }) Ekle(m, s ? "Saat panosu görünsün" : "Araç panosu görünsün", () => Pano.Cevir(s), !Pano.Gizli(s)).IsEnabled = Pano.Gizli(s) || !Pano.Gizli(!s);   // ikisi birden gizlenmez
        Ekle(m, "Hep üstte dursun", () => { Ustte = !Ustte; katman = -1; ayar.Kaydet(); Katman(); }, Ustte);
        Ekle(m, "Windows açılınca başlasın", () => Program.Acilista = !Program.Acilista, Program.Acilista);
        Ekle(m, karekod && !Bos ? "Karekodu gizle" : "Karekodu göster", () => { karekod = Bos || !karekod; Ciz(); });
        m.Items.Add(new Separator());
        var y = Ekle(m, "Yönetici: Ali Kıyak", null); y.IsEnabled = false;
        Ekle(m, "Kapat", () => Application.Current.Shutdown());
        return m;
    }
    protected void Degisti() { ayar.Kaydet(); Ciz(); }
}

/// Araç panosu: bilgiler Araçlarım'dan
public sealed class AracPencere : Pencere
{
    ImageSource? araba;
    public AracPencere() { Title = "Araç Panosu"; ResimYukle(); }
    protected override bool Saat => false;
    protected override bool Bos => ayar.Son == null;
    protected override (double? X, double? Y) Yer { get => (ayar.X, ayar.Y); set { ayar.X = value.X; ayar.Y = value.Y; } }
    protected override double Boyut { get => ayar.Boyut; set => ayar.Boyut = value; }
    protected override bool Ustte { get => ayar.Ustte; set => ayar.Ustte = value; }
    protected override DateTime? SonAn => ayar.Son?.Zaman;
    protected override FrameworkElement Kur(DateTime simdi) => Kart.Ciz(ayar.Son!, ayar, simdi, araba);
    protected override FrameworkElement KurKod(string durum) => Kart.Karekod("araclarim://pc?k=" + Pano.Anahtar.Metin, durum, "Araç panosu");
    protected override (bool, bool) Al(byte[] d)
    {
        var b = Bilgi.Oku(d); if (b == null || b.t <= 0) return (false, false);
        // iki sunucudan da gelir: eski olan yenisinin üstüne yazmaz
        if (ayar.Son is { } s && b.t < s.t) return (false, false);
        var yeni = ayar.Son?.t != b.t; ayar.Son = b; return (true, yeni);
    }
    void ResimYukle()
    {
        try { if (File.Exists(Ayar.Resim)) { using var f = File.OpenRead(Ayar.Resim); araba = Kart.Resim(f, 620); return; } } catch { }
        using var s = Application.GetResourceStream(new Uri("pack://application:,,,/araba.png")).Stream; araba = Kart.Resim(s);
    }
    protected override void Ekle(ContextMenu m)
    {
        Ekle(m, "Plakayı yaz…", () => { if (Sor("Plaka", "Örnek: 06 ABC 123. Boş bırakırsan görünmez.", ayar.Plaka) is string s) { ayar.Plaka = s.Trim().ToUpper(System.Globalization.CultureInfo.GetCultureInfo("tr-TR")); Degisti(); } });
        Ekle(m, "Araba resmini değiştir…", ResimSec);
        if (File.Exists(Ayar.Resim)) Ekle(m, "İlk resme dön", () => { try { File.Delete(Ayar.Resim); } catch { } ResimYukle(); Degisti(); });
        Ekle(m, "Bakım yerine kasko görünsün", () => { ayar.Kasko = !ayar.Kasko; Degisti(); }, ayar.Kasko);
    }
    void ResimSec()
    {
        var d = new OpenFileDialog { Title = "Araba resmi", Filter = "Resimler|*.png;*.jpg;*.jpeg;*.bmp;*.webp" };
        if (d.ShowDialog() != true) return;
        try
        {
            BitmapSource r; using (var f = File.OpenRead(d.FileName)) r = Kart.Resim(f, 620);
            Directory.CreateDirectory(Ayar.Klasor);
            var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(r)); using (var f = File.Create(Ayar.Resim)) e.Save(f);
            araba = r; Degisti();
        }
        catch (Exception) { MessageBox.Show("Bu resim açılamadı, başka bir resim seç.", "Araç Panosu"); }
    }
    static string? Sor(string baslik, string not, string ilk)
    {
        var k = new TextBox { Text = ilk, FontSize = 18, Padding = new Thickness(6), MaxLength = 14, CharacterCasing = CharacterCasing.Upper };
        var t = new Button { Content = "Tamam", IsDefault = true, Width = 90, Height = 32, Margin = new Thickness(8, 0, 0, 0) };
        var v = new Button { Content = "Vazgeç", IsCancel = true, Width = 90, Height = 32 };
        var alt = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 14, 0, 0) }; alt.Children.Add(v); alt.Children.Add(t);
        var s = new StackPanel { Margin = new Thickness(18), Width = 300 }; s.Children.Add(new TextBlock { Text = not, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 10), FontSize = 13 }); s.Children.Add(k); s.Children.Add(alt);
        var w = new Window { Title = baslik, Content = s, SizeToContent = SizeToContent.WidthAndHeight, ResizeMode = ResizeMode.NoResize, WindowStartupLocation = WindowStartupLocation.CenterScreen, Topmost = true };
        t.Click += (_, _) => w.DialogResult = true;
        w.Loaded += (_, _) => { k.Focus(); k.SelectAll(); };
        return w.ShowDialog() == true ? k.Text : null;
    }
}

/// Saat panosu: bilgiler Kadran Atölyesi'nden
public sealed class SaatPencere : Pencere
{
    public SaatPencere() => Title = "Saat Panosu";
    protected override bool Saat => true;
    protected override bool Bos => ayar.SaatSon == null;
    protected override (double? X, double? Y) Yer { get => (ayar.SaatX, ayar.SaatY); set { ayar.SaatX = value.X; ayar.SaatY = value.Y; } }
    protected override double Boyut { get => ayar.SaatBoyut; set => ayar.SaatBoyut = value; }
    protected override bool Ustte { get => ayar.SaatUstte; set => ayar.SaatUstte = value; }
    protected override DateTime? SonAn => ayar.SaatSon?.Zaman;
    protected override FrameworkElement Kur(DateTime simdi) => Kart.Saat(ayar.SaatSon!, ayar.SaatKucuk, simdi);
    protected override FrameworkElement KurKod(string durum) => Kart.Karekod("kadranatolyesi://pc?k=" + Pano.Anahtar.Metin, durum, "Saat panosu", "Kadran Atölyesi");
    protected override (bool, bool) Al(byte[] d)
    {
        var b = SaatBilgi.Oku(d); if (b == null || b.t <= 0) return (false, false);
        if (ayar.SaatSon is { } s && b.t < s.t) return (false, false);
        var yeni = ayar.SaatSon?.t != b.t; ayar.SaatSon = b; return (true, yeni);
    }
    protected override void Ekle(ContextMenu m) => Kisa(m);
    void Kisa(ContextMenu m)
    {
        Ekle(m, "Kadran seç", () => Uygulama.Ac("saat"));
        Ekle(m, "Alarm, sayaç, not", () => Uygulama.Ac("saatim"));
        Ekle(m, "Kısa görünüm", () => { ayar.SaatKucuk = !ayar.SaatKucuk; Degisti(); }, ayar.SaatKucuk);
    }
}

/// Derlemede çalışır: görünüşleri resme çizer, şifreyi ve internet yolunu dener
static class Sinama
{
    public static int Calis(string klasor)
    {
        Directory.CreateDirectory(klasor);
        var not = new StringBuilder(); var hata = 0;
        void Sart(string ad, bool ok) { not.AppendLine((ok ? "TAMAM " : "HATA ") + ad); if (!ok) hata++; }
        try
        {
            _ = new Application();
            ImageSource araba; using (var s = Application.GetResourceStream(new Uri("pack://application:,,,/araba.png")).Stream) araba = Kart.Resim(s);
            var n = new DateTime(2027, 1, 1, 21, 45, 0); var g = Bilgi.GunNo(n); var ms = new DateTimeOffset(n).ToUnixTimeMilliseconds();
            var b = new Bilgi { t = ms, mu = g + 219, si = g + 223, ks = g + 90, bk = 8260, lt = 10, yz = 31, kalan = 80, km = 180, tl = 2450, dolum = 1, gun = g };
            Kart.Kaydet(Kart.Ciz(b, new Ayar { Plaka = "06 ABC 123" }, n, araba), Path.Combine(klasor, "1.png"));
            var c = new Bilgi { t = ms - 5L * 86400000, mu = g - 1, si = g, ks = g + 90, bg = g + 41, lt = 3, yz = 8, kalan = 0, km = 12345, tl = 104857, dolum = 31, gun = g };
            Kart.Kaydet(Kart.Ciz(c, new Ayar { Plaka = "34 WWW 8888", Kasko = true }, n, araba), Path.Combine(klasor, "2.png"));
            Kart.Kaydet(Kart.Ciz(new Bilgi { t = ms }, new Ayar(), n, araba), Path.Combine(klasor, "3.png"));
            var a = Anahtar.Yeni();
            Kart.Kaydet(Kart.Karekod("araclarim://pc?k=" + a.Metin, "Telefon bekleniyor…"), Path.Combine(klasor, "4.png"));
            var yuz = new DrawingVisual(); using (var dc = yuz.RenderOpen()) { dc.DrawRectangle(new LinearGradientBrush(Colors.Teal, Colors.Navy, 90), null, new Rect(0, 0, 205, 251)); dc.DrawText(new FormattedText("10:09", System.Globalization.CultureInfo.InvariantCulture, FlowDirection.LeftToRight, new Typeface("Segoe UI"), 48, Brushes.White, 1), new Point(42, 30)); }
            var rb = new RenderTargetBitmap(205, 251, 96, 96, PixelFormats.Pbgra32); rb.Render(yuz); var je = new JpegBitmapEncoder(); je.Frames.Add(BitmapFrame.Create(rb)); var jm = new MemoryStream(); je.Save(jm);
            var sn = new DateTime(2027, 1, 1, 23, 45, 0); long M(DateTime d) => new DateTimeOffset(d).ToUnixTimeMilliseconds();
            var sb = new SaatBilgi { t = M(sn.AddMinutes(-15)), gun = M(sn.Date), pil = 84, pilAn = M(sn.AddMinutes(-15)), biter = M(sn.AddHours(50)), adim = 6240, nabiz = 72, uyku = 432, kadran = "Kaplumbağa", resim = Convert.ToBase64String(jm.ToArray()), alarm = { new() { m = 470, n = "İşe kalk" }, new() { m = 1380 } }, ilac = { M(sn.Date.AddHours(9)), M(sn.Date.AddHours(33)) } };
            Kart.Kaydet(Kart.Saat(sb, false, sn), Path.Combine(klasor, "5.png")); Kart.Kaydet(Kart.Saat(sb, true, sn), Path.Combine(klasor, "6.png"));
            var sc = new SaatBilgi { t = M(sn.AddHours(-20)), gun = M(sn.Date.AddDays(-1)), pil = 9, pilAn = M(sn.AddHours(-20)), biter = M(sn.AddHours(2)), adim = 12345, nabiz = 72, uyku = 432, kadran = "Hareketli Fiorino dünya turu uzun ad", alarm = { new() { m = 1430, n = "Çok uzun bir alarm adı burada" } }, ilac = { M(sn.Date.AddDays(4).AddHours(9)) } };
            Kart.Kaydet(Kart.Saat(sc, false, sn), Path.Combine(klasor, "7.png"));
            Kart.Kaydet(Kart.Saat(new SaatBilgi { t = M(sn), gun = M(sn.Date) }, false, sn), Path.Combine(klasor, "8.png"));
            Sart("saat yazıları", sb.Kalan(sn) == "2 gün" && sb.Siradaki(sn)[0] == ("z", "İşe kalk", "Yarın 07:50") && sb.Siradaki(sn)[1] == ("h", "İlaç", "Yarın 09:00") && sc.Noktalar(sn)[0].Yazi == "—" && new SaatBilgi { sarj = true, pilAn = M(sn) }.Kalan(sn) == "Şarjda");
            var sj = SaatBilgi.Oku(Encoding.UTF8.GetBytes("{\"t\":5,\"gun\":1,\"pil\":84,\"sarj\":false,\"alarm\":[{\"m\":470,\"n\":\"Kalk\"}],\"ilac\":[9],\"adim\":3}"));
            Sart("saat json", sj is { pil: 84, adim: 3 } && sj.alarm[0].n == "Kalk" && sj.ilac[0] == 9);
            Sart("ay başı", b.BuAy(new DateTime(2027, 2, 1)).km == 0 && b.BuAy(n).km == 180);
            // telefondaki CryptoKit ile aynı düzen: sabit örnek (Python cryptography ile üretildi)
            var sabit = new Anahtar(Enumerable.Range(0, 32).Select(i => (byte)i).ToArray());
            Sart("konu", sabit.Konu == "arck/b98c634954d5bc803731a08527501f2a");
            Sart("şifre", Encoding.UTF8.GetString(sabit.Ac(Convert.FromHexString("000102030405060708090a0b428f2d26c42681752eb5407a6c1d0c2a0c19ed22e00a26d1da5e943452cc740e2c90")) ?? Array.Empty<byte>()) == "{\"t\":1,\"kalan\":80}");
            Sart("anahtar", Anahtar.Coz(a.Metin)?.Konu == a.Konu && Anahtar.Coz("x") == null);
            foreach (var u in Mqtt.Sunucular)
            {
                byte[]? geldi = null; using var ic = new CancellationTokenSource();
                try
                {
                    var is_ = Task.Run(() => new Mqtt(u, a.Konu + Anahtar.Ek, d => geldi = d).Calis(ic.Token));
                    Thread.Sleep(6000);
                    Mqtt.Yayinla(u, a.Konu + Anahtar.Ek, a.Kapat(JsonSerializer.SerializeToUtf8Bytes(b))).GetAwaiter().GetResult();
                    for (var i = 0; i < 40 && geldi == null; i++) Thread.Sleep(250);
                    var o = geldi == null ? null : a.Ac(geldi);
                    not.AppendLine("CANLI " + new Uri(u).Host + " " + (o != null && Bilgi.Oku(o)?.kalan == 80));
                    // sonradan açılan PC de görsün: saklanan bilgi
                    geldi = null; using var ic2 = new CancellationTokenSource();
                    var is2 = Task.Run(() => new Mqtt(u, a.Konu + Anahtar.Ek, d => geldi = d).Calis(ic2.Token));
                    for (var i = 0; i < 40 && geldi == null; i++) Thread.Sleep(250);
                    not.AppendLine("SAKLANAN " + new Uri(u).Host + " " + (geldi != null)); ic2.Cancel();
                    Mqtt.Yayinla(u, a.Konu + Anahtar.Ek, Array.Empty<byte>()).GetAwaiter().GetResult();
                }
                catch (Exception e) { not.AppendLine("CANLI " + new Uri(u).Host + " " + e.Message); }
                ic.Cancel();
            }
        }
        catch (Exception e) { not.AppendLine("HATA " + e); hata++; }
        File.WriteAllText(Path.Combine(klasor, "sonuc.txt"), not.ToString());
        return hata;
    }
}
