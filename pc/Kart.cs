using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using System.Windows.Shapes;
using QRCoder;

namespace AracPanosu;

/// Panonun görünüşü: telefondaki Araç panosu widget'ı gibi. Yönetici: Ali Kıyak
public static class Kart
{
    public const double En = 460;
    static readonly FontFamily Yazi = new("Segoe UI Variable Display, Segoe UI");
    static SolidColorBrush R(byte r, byte g, byte b) { var x = new SolidColorBrush(Color.FromRgb(r, g, b)); x.Freeze(); return x; }
    static readonly Brush Zemin = R(17, 18, 20), Soluk = R(154, 156, 163), Mavi = R(75, 163, 255), Yesil = R(52, 208, 106), Kirmizi = R(255, 69, 58), Koyu = R(44, 46, 50), YesilZ = R(18, 61, 34), KirmiziZ = R(74, 28, 26), Siyah = R(17, 17, 17), TrMavi = R(11, 63, 165);

    static TextBlock Y(string s, double z, FontWeight w, Brush c) => new() { Text = s, FontSize = z, FontWeight = w, Foreground = c, FontFamily = Yazi };

    static readonly Dictionary<string, string[]> Simge = new()
    {
        ["m"] = new[] { "M12,2 L20,5 L20,11 C20,16 16.6,20 12,22 C7.4,20 4,16 4,11 L4,5 Z", "-M8.5,12 L11,14.5 L15.5,9.5" },
        ["e"] = new[] { "M6,2 L14,2 L19,7 L19,22 L6,22 Z", "-M9,12 L16,12 M9,16 L16,16" },
        ["s"] = new[] { "M12,2 L20,5 L20,11 C20,16 16.6,20 12,22 C7.4,20 4,16 4,11 L4,5 Z" },
        ["b"] = new[] { "M21,7 A5.5,5.5 0 0 1 13.7,12.2 L6.5,20.5 A2.1,2.1 0 0 1 3.5,17.5 L11.8,10.3 A5.5,5.5 0 0 1 18,3.2 L14.8,6.4 L17.6,9.2 Z" },
        ["y"] = new[] { "F0 M4,3 L14,3 L14,21 L4,21 Z M6.5,5.5 L11.5,5.5 L11.5,9.5 L6.5,9.5 Z", "+M14.5,12 L16.5,12 L16.5,17.5 A1.4,1.4 0 0 0 19.5,17.5 L19.5,9 L16.5,6" },
        ["a"] = new[] { "M7,2 c2,0 3,2 3,5 s-1,4 -3,4 s-3,-1 -3,-4 s1,-5 3,-5 z M4.5,12.5 h5 c0,3 -1,4.5 -2.5,4.5 s-2.5,-1.5 -2.5,-4.5 z M17,6 c2,0 3,2 3,5 s-1,4 -3,4 s-3,-1 -3,-4 s1,-5 3,-5 z M14.5,16.5 h5 c0,3 -1,4.5 -2.5,4.5 s-2.5,-1.5 -2.5,-4.5 z" },
        ["n"] = new[] { "M12,21 C5,15.5 2.5,12 2.5,8.3 C2.5,5.3 4.8,3.2 7.4,3.2 C9.3,3.2 11,4.3 12,6 C13,4.3 14.7,3.2 16.6,3.2 C19.2,3.2 21.5,5.3 21.5,8.3 C21.5,12 19,15.5 12,21 Z" },
        ["u"] = new[] { "M20,14.5 A8.5,8.5 0 1 1 9.5,4 A7,7 0 0 0 20,14.5 Z" },
        ["p"] = new[] { "+M4.5,7 L16.5,7 A2.5,2.5 0 0 1 19,9.5 L19,14.5 A2.5,2.5 0 0 1 16.5,17 L4.5,17 A2.5,2.5 0 0 1 2,14.5 L2,9.5 A2.5,2.5 0 0 1 4.5,7 Z", "M4.5,9.5 L14,9.5 L14,14.5 L4.5,14.5 Z M20.5,10 L22.5,10 L22.5,14 L20.5,14 Z" },
        ["z"] = new[] { "+M12,5 A7.5,7.5 0 1 1 11.99,5 Z M3.5,6.5 L6.5,3.5 M20.5,6.5 L17.5,3.5 M12,8.5 L12,13 L15,15" },
        ["h"] = new[] { "+M10.5,20.1 A4.6,4.6 0 0 1 3.9,13.5 L13.5,3.9 A4.6,4.6 0 0 1 20.1,10.5 Z M8.7,8.7 L15.3,15.3" },
    };
    static UIElement SimgeCiz(string k, Brush zemin, double z = 21)
    {
        var c = new Canvas { Width = 24, Height = 24 };
        foreach (var d in Simge[k])
        {
            var cizgi = d[0] is '-' or '+';
            var p = new System.Windows.Shapes.Path { Data = Geometry.Parse(cizgi ? d[1..] : d) };
            if (cizgi) { p.Stroke = d[0] == '-' ? zemin : Brushes.White; p.StrokeThickness = 1.9; p.StrokeStartLineCap = p.StrokeEndLineCap = PenLineCap.Round; p.StrokeLineJoin = PenLineJoin.Round; }
            else p.Fill = Brushes.White;
            c.Children.Add(p);
        }
        return new Viewbox { Width = z, Height = z, Child = c };
    }
    static FrameworkElement Nokta(Bilgi.Nokta n)
    {
        var (renk, zemin) = n.Renk switch { Bilgi.Renk.Iyi => (Yesil, YesilZ), Bilgi.Renk.Yakin => (Kirmizi, KirmiziZ), _ => ((Brush)Brushes.White, Koyu) };
        var o = new Grid { Width = 42, Height = 42, Margin = new Thickness(0, 0, 0, 4) };
        o.Children.Add(new Ellipse { Fill = zemin, Stroke = n.Renk == Bilgi.Renk.Duz ? null : renk, StrokeThickness = 2 });
        o.Children.Add(SimgeCiz(n.Simge, zemin));
        var s = new StackPanel();
        s.Children.Add(o);
        foreach (var (t, z, w, c) in new[] { (n.Ad, 13.0, FontWeights.Normal, Soluk), (n.Yazi, 15.5, FontWeights.Bold, renk) }) { var x = Y(t, z, w, c); x.HorizontalAlignment = HorizontalAlignment.Center; s.Children.Add(x); }
        return s;
    }
    static FrameworkElement Plaka(string t)
    {
        var tr = new Border { Background = TrMavi, Width = 19, Child = new TextBlock { Text = "TR", FontSize = 9.5, FontWeight = FontWeights.Bold, Foreground = Brushes.White, FontFamily = Yazi, VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Center, Margin = new Thickness(0, 0, 0, 2) }, CornerRadius = new CornerRadius(3, 0, 0, 3) };
        var y = Y(t, 20, FontWeights.Bold, Siyah); y.Margin = new Thickness(8, 0, 8, 1); y.VerticalAlignment = VerticalAlignment.Center;
        var s = new StackPanel { Orientation = Orientation.Horizontal }; s.Children.Add(tr); s.Children.Add(y);
        return new Border { Background = Brushes.White, CornerRadius = new CornerRadius(6), Padding = new Thickness(1.5), HorizontalAlignment = HorizontalAlignment.Right, Child = new Border { Background = Siyah, CornerRadius = new CornerRadius(5), Padding = new Thickness(1.5), Child = new Border { Background = Brushes.White, CornerRadius = new CornerRadius(3.5), Height = 25, Child = s } } };
    }
    static Border Kutu(UIElement ic) => new() { Background = Zemin, CornerRadius = new CornerRadius(24), Width = En, Padding = new Thickness(24, 18, 24, 20), Child = ic, SnapsToDevicePixels = true };

    public static FrameworkElement Ciz(Bilgi b, Ayar a, DateTime simdi, ImageSource? araba)
    {
        var m = b.BuAy(simdi);
        var sol = new StackPanel();
        sol.Children.Add(Y(m.kalan > 0 || m.km < 0 ? "KALAN YOL" : "GİDİLEN YOL", 13, FontWeights.SemiBold, Soluk));
        var n = new TextBlock { FontFamily = Yazi, Foreground = Brushes.White, FontWeight = FontWeights.Bold, FontSize = 50, LineHeight = 58, LineStackingStrategy = LineStackingStrategy.BlockLineHeight };
        n.Inlines.Add(new System.Windows.Documents.Run(m.kalan > 0 ? Bilgi.Sayi(m.kalan) : m.km >= 0 ? Bilgi.Sayi(m.km) : "—"));
        n.Inlines.Add(new System.Windows.Documents.Run(" KM") { FontSize = 24, FontWeight = FontWeights.SemiBold, Foreground = Mavi });
        sol.Children.Add(n);
        var ay = new TextBlock { FontFamily = Yazi, FontSize = 15, Foreground = Soluk, TextTrimming = TextTrimming.CharacterEllipsis };
        ay.Inlines.Add(new System.Windows.Documents.Run("Bu ay "));
        void Kalin(string t) => ay.Inlines.Add(new System.Windows.Documents.Run(t) { FontWeight = FontWeights.Bold, Foreground = Brushes.White });
        if (m.km < 0) Kalin("—"); else { Kalin(Bilgi.Sayi(m.tl) + " ₺"); ay.Inlines.Add(new System.Windows.Documents.Run(" · ")); Kalin(Bilgi.Sayi(m.km) + " km"); }
        sol.Children.Add(ay);

        var sag = new StackPanel { Width = 205 };
        if (a.Plaka.Length > 0) sag.Children.Add(Plaka(a.Plaka));
        if (araba != null) { var im = new Image { Source = araba, Stretch = Stretch.Uniform, Height = a.Plaka.Length > 0 ? 92 : 112, HorizontalAlignment = HorizontalAlignment.Right, Margin = new Thickness(0, 8, 0, 0) }; RenderOptions.SetBitmapScalingMode(im, BitmapScalingMode.HighQuality); sag.Children.Add(im); }
        var ust = new Grid(); ust.ColumnDefinitions.Add(new ColumnDefinition()); ust.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetColumn(sag, 1); ust.Children.Add(sol); ust.Children.Add(sag);

        var dort = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Margin = new Thickness(0, 14, 0, 0) };
        foreach (var x in m.Noktalar(simdi, a.Kasko)) dort.Children.Add(Nokta(x));

        var hepsi = new StackPanel(); hepsi.Children.Add(ust); hepsi.Children.Add(dort);
        if (b.yz is int yuzde)
        {
            yuzde = Math.Clamp(yuzde, 0, 100);
            hepsi.Children.Add(Cubuk("Depo", yuzde, yuzde <= 15 ? Color.FromRgb(255, 120, 108) : Color.FromRgb(108, 184, 255), yuzde <= 15 ? Color.FromRgb(240, 62, 50) : Color.FromRgb(42, 144, 245)));
        }
        // uzun süredir bilgi gelmediyse rakamların eski olduğu belli olsun
        if (b.t > 0 && (simdi - b.Zaman).TotalDays >= 3)
        {
            var e = Y("Son bilgi " + b.Zaman.ToString("d MMMM", System.Globalization.CultureInfo.GetCultureInfo("tr-TR")), 12.5, FontWeights.Normal, Soluk); e.HorizontalAlignment = HorizontalAlignment.Center; e.Margin = new Thickness(0, 10, 0, -4); hepsi.Children.Add(e);
        }
        return Kutu(hepsi);
    }

    /// Saatin gövdesi: içinde telefondan gelen kadran resmi
    static FrameworkElement SaatCiz(ImageSource? yuz)
    {
        const double g = 108, y = 132;
        var cam = new Border { Width = g, Height = y, CornerRadius = new CornerRadius(24), Background = yuz == null ? Koyu : new ImageBrush(yuz) { Stretch = Stretch.UniformToFill } };
        if (cam.Background is ImageBrush b) RenderOptions.SetBitmapScalingMode(b, BitmapScalingMode.HighQuality);
        var govde = new Border { Background = Brushes.Black, BorderBrush = R(59, 62, 68), BorderThickness = new Thickness(4), CornerRadius = new CornerRadius(32), Padding = new Thickness(4), Child = cam };
        var s = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
        Border Kayis(CornerRadius k) => new() { Width = 70, Height = 12, Background = R(38, 40, 44), CornerRadius = k };
        s.Children.Add(Kayis(new CornerRadius(4, 4, 0, 0))); s.Children.Add(govde); s.Children.Add(Kayis(new CornerRadius(0, 0, 4, 4)));
        return s;
    }
    static TextBlock Yuzde(SaatBilgi b) { var x = Y(b.pil is int p ? "%" + p : "—", 50, FontWeights.Bold, Brushes.White); x.LineHeight = 58; x.LineStackingStrategy = LineStackingStrategy.BlockLineHeight; x.Margin = new Thickness(-2, 0, 0, 0); return x; }
    static FrameworkElement Dortlu(SaatBilgi b, DateTime simdi, Thickness m)
    {
        var d = new System.Windows.Controls.Primitives.UniformGrid { Rows = 1, Margin = m };
        foreach (var x in b.Noktalar(simdi)) d.Children.Add(Nokta(x));
        return d;
    }
    public static FrameworkElement Saat(SaatBilgi b, bool kucuk, DateTime simdi)
    {
        var saat = SaatCiz(b.Yuz());
        var bas = Y("SAATİN PİLİ", 13, FontWeights.SemiBold, Soluk);
        if (kucuk)
        {
            var s = new StackPanel { Margin = new Thickness(18, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
            s.Children.Add(bas); s.Children.Add(Yuzde(b)); s.Children.Add(Dortlu(b, simdi, new Thickness(-8, 8, -8, 0)));
            var k = new Grid(); k.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); k.ColumnDefinitions.Add(new ColumnDefinition()); Grid.SetColumn(s, 1);
            k.Children.Add(saat); k.Children.Add(s);
            return Kutu(k);
        }
        var sol = new StackPanel { VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 14, 0) };
        sol.Children.Add(bas); sol.Children.Add(Yuzde(b));
        var ad = Y((b.kadran.Length > 21 ? b.kadran[..20].TrimEnd() + "… · " : b.kadran.Length > 0 ? b.kadran + " · " : "") + (b.Zaman.Date == simdi.Date ? b.Zaman.ToString("HH:mm") : b.Zaman.ToString("d MMM HH:mm", System.Globalization.CultureInfo.GetCultureInfo("tr-TR"))), 15, FontWeights.Normal, Soluk);
        ad.TextTrimming = TextTrimming.CharacterEllipsis; sol.Children.Add(ad);
        foreach (var (i, x) in b.Siradaki(simdi).Select((x, i) => (i, x)))
        {
            var r = new Grid { Margin = new Thickness(0, i == 0 ? 12 : 5, 0, 0) };
            r.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(26) }); r.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); r.ColumnDefinitions.Add(new ColumnDefinition());
            var s = (FrameworkElement)SimgeCiz(x.Simge, Zemin, 18); s.HorizontalAlignment = HorizontalAlignment.Left; r.Children.Add(s);
            var a = Y(x.Ad, 15, FontWeights.Normal, Soluk); a.TextTrimming = TextTrimming.CharacterEllipsis; a.MinWidth = 64; a.MaxWidth = 124; Grid.SetColumn(a, 1); r.Children.Add(a);
            var v = Y(x.Vakit, 15, FontWeights.Bold, Brushes.White); v.Margin = new Thickness(12, 0, 0, 0); Grid.SetColumn(v, 2); r.Children.Add(v);
            sol.Children.Add(r);
        }
        var ust = new Grid(); ust.ColumnDefinitions.Add(new ColumnDefinition()); ust.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        Grid.SetColumn(saat, 1); ust.Children.Add(sol); ust.Children.Add(saat);
        var hepsi = new StackPanel(); hepsi.Children.Add(ust); hepsi.Children.Add(Dortlu(b, simdi, new Thickness(0, 14, 0, 0)));
        if (b.pil is int yuzde)
        {
            yuzde = Math.Clamp(yuzde, 0, 100); var az = yuzde <= 15;
            hepsi.Children.Add(Cubuk("Pil", yuzde, az ? Color.FromRgb(255, 120, 108) : Color.FromRgb(95, 224, 140), az ? Color.FromRgb(240, 62, 50) : Color.FromRgb(43, 191, 98)));
        }
        return Kutu(hepsi);
    }
    static FrameworkElement Cubuk(string ad, int yuzde, Color ust, Color alt)
    {
        var s = new StackPanel(); var sat = new Grid { Margin = new Thickness(0, 12, 0, 6) };
        var y2 = Y("%" + yuzde, 14, FontWeights.Bold, Brushes.White); y2.HorizontalAlignment = HorizontalAlignment.Right;
        sat.Children.Add(Y(ad, 14, FontWeights.Normal, Soluk)); sat.Children.Add(y2); s.Children.Add(sat);
        var cub = new Grid { Height = 12 }; cub.Children.Add(new Border { Background = Koyu, CornerRadius = new CornerRadius(6) });
        if (yuzde > 0) cub.Children.Add(new Border { Background = new LinearGradientBrush(ust, alt, 90), CornerRadius = new CornerRadius(6), HorizontalAlignment = HorizontalAlignment.Left, Width = Math.Max(12, (En - 48) * yuzde / 100.0) });
        s.Children.Add(cub); return s;
    }

    public static FrameworkElement Karekod(string url, string durum, string baslik = "Telefona bağla", string uygulama = "Araçlarım")
    {
        using var g = new QRCodeGenerator(); using var d = g.CreateQrCode(url, QRCodeGenerator.ECCLevel.M); using var q = new PngByteQRCode(d);
        var im = new Image { Source = Resim(new MemoryStream(q.GetGraphic(10))), Width = 170, Height = 170 }; RenderOptions.SetBitmapScalingMode(im, BitmapScalingMode.NearestNeighbor);
        var kod = new Border { Background = Brushes.White, CornerRadius = new CornerRadius(12), Padding = new Thickness(5), Child = im, VerticalAlignment = VerticalAlignment.Center };
        var s = new StackPanel { Margin = new Thickness(20, 0, 0, 0), VerticalAlignment = VerticalAlignment.Center };
        s.Children.Add(Y(baslik, 22, FontWeights.Bold, Brushes.White));
        foreach (var t in new[] { "1. iPhone'un kamerasını karekoda tut.", $"2. Çıkan {uygulama} yazısına bas.", "3. Sorunca Bağla'ya bas." }) { var x = Y(t, 15, FontWeights.Normal, Brushes.White); x.TextWrapping = TextWrapping.Wrap; x.Margin = new Thickness(0, 8, 0, 0); s.Children.Add(x); }
        var y = Y(durum, 13, FontWeights.Normal, Soluk); y.Margin = new Thickness(0, 12, 0, 0); y.TextWrapping = TextWrapping.Wrap; s.Children.Add(y);
        var k = new Grid(); k.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto }); k.ColumnDefinitions.Add(new ColumnDefinition()); Grid.SetColumn(s, 1); k.Children.Add(kod); k.Children.Add(s);
        return Kutu(k);
    }
    public static BitmapSource Resim(Stream s, int en = 0)
    {
        var b = new BitmapImage(); b.BeginInit(); b.CacheOption = BitmapCacheOption.OnLoad; b.CreateOptions = BitmapCreateOptions.IgnoreColorProfile; if (en > 0) b.DecodePixelWidth = en; b.StreamSource = s; b.EndInit(); b.Freeze(); return b;
    }
    public static void Kaydet(FrameworkElement k, string dosya)
    {
        k.Margin = new Thickness(20);
        k.Measure(new Size(double.PositiveInfinity, double.PositiveInfinity)); k.Arrange(new Rect(k.DesiredSize)); k.UpdateLayout();
        var r = new RenderTargetBitmap((int)(k.DesiredSize.Width * 2), (int)(k.DesiredSize.Height * 2), 192, 192, PixelFormats.Pbgra32); r.Render(k);
        var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(r)); using var f = File.Create(dosya); e.Save(f);
    }
}
