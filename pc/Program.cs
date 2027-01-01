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
        var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
        var w = new Pencere();
        var bekle = new Thread(() => { kapan.WaitOne(); app.Dispatcher.BeginInvoke(() => app.Shutdown()); }) { IsBackground = true }; bekle.Start();
        app.Run(w);
        return 0;
    }
    const string Run = @"Software\Microsoft\Windows\CurrentVersion\Run";
    public static bool Acilista
    {
        get { using var k = Registry.CurrentUser.OpenSubKey(Run); return k?.GetValue("AracPanosu") != null; }
        set { try { using var k = Registry.CurrentUser.CreateSubKey(Run); if (value) k.SetValue("AracPanosu", "\"" + (File.Exists(Yer) ? Yer : Environment.ProcessPath) + "\""); else k.DeleteValue("AracPanosu", false); } catch (Exception e) when (e is UnauthorizedAccessException or IOException) { } }
    }
}

public sealed class Pencere : Window
{
    readonly Ayar ayar = Ayar.Yukle();
    readonly Border ic = new();
    readonly CancellationTokenSource iptal = new();
    Anahtar anahtar;
    CancellationTokenSource? hat;
    readonly bool[] bagli = new bool[Mqtt.Sunucular.Length];
    ImageSource? araba;
    bool karekod;

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] static extern IntPtr GetLong(IntPtr h, int i);
    [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] static extern IntPtr SetLong(IntPtr h, int i, IntPtr v);

    public Pencere()
    {
        Title = "Araç Panosu"; WindowStyle = WindowStyle.None; AllowsTransparency = true; Background = Brushes.Transparent; ResizeMode = ResizeMode.NoResize;
        ShowInTaskbar = false; ShowActivated = false; SizeToContent = SizeToContent.WidthAndHeight; WindowStartupLocation = WindowStartupLocation.Manual;
        UseLayoutRounding = true;
        var k = Anahtar.Coz(ayar.Anahtar);
        anahtar = k ?? Anahtar.Yeni();
        if (k == null) { ayar.Anahtar = anahtar.Metin; ayar.Son = null; }
        if (!ayar.Kuruldu) { ayar.Kuruldu = true; Program.Acilista = true; }
        ayar.Kaydet();
        karekod = ayar.Son == null;
        ResimYukle();
        ic.Margin = new Thickness(14); ic.Effect = new DropShadowEffect { BlurRadius = 18, ShadowDepth = 4, Opacity = 0.45, Direction = 270 };
        Content = ic;
        Ciz();
        Loaded += (_, _) => Yerles();
        SourceInitialized += (_, _) =>
        {
            var h = new WindowInteropHelper(this).Handle;
            SetLong(h, -20, GetLong(h, -20) | 0x80);   // Alt+Tab'da görünmez
            Katman();
        };
        MouseLeftButtonDown += (_, e) => { if (e.ButtonState == MouseButtonState.Pressed) { DragMove(); ayar.X = Left; ayar.Y = Top; ayar.Kaydet(); } };
        ContextMenuOpening += (_, _) => ContextMenu = Menu_();
        ContextMenu = Menu_();
        var dk = new DispatcherTimer { Interval = TimeSpan.FromMinutes(1) }; dk.Tick += (_, _) => Ciz(); dk.Start();
        var kat = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(400) }; kat.Tick += (_, _) => Katman(); kat.Start();
        SystemEvents.DisplaySettingsChanged += (_, _) => Dispatcher.BeginInvoke(Yerles);
        Closed += (_, _) => iptal.Cancel();
        Baglan();
    }

    void Baglan()
    {
        hat?.Cancel(); hat = CancellationTokenSource.CreateLinkedTokenSource(iptal.Token);
        var a = anahtar; var c = hat.Token;
        for (var i = 0; i < Mqtt.Sunucular.Length; i++)
        {
            var n = i; bagli[n] = false;
            var m = new Mqtt(Mqtt.Sunucular[n], a.Konu + Anahtar.Ek, d => Dispatcher.BeginInvoke(() => { if (a == anahtar) Geldi(a, d); }), v => Dispatcher.BeginInvoke(() => { if (a == anahtar && bagli[n] != v) { bagli[n] = v; if (karekod) Ciz(); } }));
            _ = Task.Run(() => m.Calis(c));
        }
    }
    void Geldi(Anahtar a, byte[] d)
    {
        var v = a.Ac(d); if (v == null) return;
        var b = Bilgi.Oku(v); if (b == null || b.t <= 0) return;
        // iki sunucudan da gelir: eski olan yenisinin üstüne yazmaz
        if (ayar.Son is { } s && b.t < s.t) return;
        var ayni = ayar.Son?.t == b.t && !karekod; ayar.Son = b; karekod = false;
        if (!ayni) { ayar.Kaydet(); Ciz(); }
    }

    void ResimYukle()
    {
        try { if (File.Exists(Ayar.Resim)) { using var f = File.OpenRead(Ayar.Resim); araba = Kart.Resim(f, 620); return; } } catch { }
        using var s = Application.GetResourceStream(new Uri("pack://application:,,,/araba.png")).Stream; araba = Kart.Resim(s);
    }
    void Ciz()
    {
        var k = karekod || ayar.Son == null
            ? Kart.Karekod("araclarim://pc?k=" + anahtar.Metin, bagli.Any(x => x) ? "Telefon bekleniyor…" : "İnternete bağlanılıyor…")
            : Kart.Ciz(ayar.Son, ayar, DateTime.Now, araba);
        k.LayoutTransform = new ScaleTransform(ayar.Boyut, ayar.Boyut);
        ic.Child = k;
        ToolTip = !karekod && ayar.Son is { } s ? "Son bilgi: " + s.Zaman.ToString("d MMMM HH:mm", System.Globalization.CultureInfo.GetCultureInfo("tr-TR")) + "\nAyarlar için sağ tıkla" : null;
    }
    /// İlk açılışta sağ üst köşe; ekran değişince pencere dışarıda kalmaz
    void Yerles()
    {
        UpdateLayout();
        var a = SystemParameters.WorkArea;
        double x = ayar.X ?? a.Right - ActualWidth - 6, y = ayar.Y ?? a.Top + 6;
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
        var k = ayar.Ustte || ayar.Son == null || s.ToString() is "WorkerW" or "Progman" ? 1 : 0;
        if (k == katman) return;
        katman = k;
        const uint f = 0x1 | 0x2 | 0x10;
        if (k == 1) SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, f);
        else { SetWindowPos(h, new IntPtr(-2), 0, 0, 0, 0, f); SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, f); }
    }

    ContextMenu Menu_()
    {
        var m = new ContextMenu();
        MenuItem Ekle(ItemsControl ust, string ad, Action? is_, bool? tik = null) { var x = new MenuItem { Header = ad }; if (tik is bool t) x.IsChecked = t; if (is_ != null) x.Click += (_, _) => is_(); ust.Items.Add(x); return x; }
        Ekle(m, "Plakayı yaz…", () => { if (Sor("Plaka", "Örnek: 06 ABC 123. Boş bırakırsan görünmez.", ayar.Plaka) is string s) { ayar.Plaka = s.Trim().ToUpper(System.Globalization.CultureInfo.GetCultureInfo("tr-TR")); Degisti(); } });
        Ekle(m, "Araba resmini değiştir…", ResimSec);
        if (File.Exists(Ayar.Resim)) Ekle(m, "İlk resme dön", () => { try { File.Delete(Ayar.Resim); } catch { } ResimYukle(); Degisti(); });
        var b = Ekle(m, "Boyut", null);
        foreach (var (ad, z) in new[] { ("Küçük", 0.7), ("Orta", 0.85), ("Büyük", 1.05), ("Çok büyük", 1.3) }) Ekle(b, ad, () => { ayar.Boyut = z; Degisti(); Yerles(); }, Math.Abs(ayar.Boyut - z) < 0.01);
        Ekle(m, "Bakım yerine kasko görünsün", () => { ayar.Kasko = !ayar.Kasko; Degisti(); }, ayar.Kasko);
        m.Items.Add(new Separator());
        Ekle(m, "Hep üstte dursun", () => { ayar.Ustte = !ayar.Ustte; katman = -1; ayar.Kaydet(); Katman(); }, ayar.Ustte);
        Ekle(m, "Windows açılınca başlasın", () => Program.Acilista = !Program.Acilista, Program.Acilista);
        Ekle(m, karekod && ayar.Son != null ? "Karekodu gizle" : "Karekodu göster", () => { karekod = ayar.Son == null || !karekod; Ciz(); });
        m.Items.Add(new Separator());
        var y = Ekle(m, "Yönetici: Ali Kıyak", null); y.IsEnabled = false;
        Ekle(m, "Kapat", Close);
        return m;
    }
    void Degisti() { ayar.Kaydet(); Ciz(); }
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
