using System.IO;
using System.Text.Json;
using System.Windows.Media;

namespace AracPanosu;

/// Telefondan gelen saat bilgisi (Kadran Atölyesi: PcSaat.swift). Anlar 1970'ten beri milisaniye, yoksa 0. Yönetici: Ali Kıyak
public sealed class SaatBilgi
{
    public sealed class Alarm { public int m { get; set; } public string n { get; set; } = ""; }
    public long t { get; set; }
    public long gun { get; set; }
    public int? pil { get; set; }
    public long pilAn { get; set; }
    public bool sarj { get; set; }
    public long biter { get; set; }
    public int adim { get; set; }
    public int? nabiz { get; set; }
    public int? uyku { get; set; }
    public List<Alarm> alarm { get; set; } = new();
    public List<long> ilac { get; set; } = new();
    public string kadran { get; set; } = "";
    public string? resim { get; set; }
    public sealed class Emir { public long t { get; set; } public string h { get; set; } = ""; }
    public Emir? emir { get; set; }
    public List<int> fav { get; set; } = new();
    public List<int> gizli { get; set; } = new();

    static DateTime An(long ms) => DateTimeOffset.FromUnixTimeMilliseconds(ms).LocalDateTime;
    public DateTime Zaman => An(t);
    static readonly System.Globalization.CultureInfo Tr = System.Globalization.CultureInfo.GetCultureInfo("tr-TR");
    public static SaatBilgi? Oku(byte[] d) { try { return JsonSerializer.Deserialize<SaatBilgi>(d); } catch { return null; } }

    bool BugunMu(DateTime simdi) => gun > 0 && An(gun).Date == simdi.Date;
    public bool Sarjda(DateTime simdi) => sarj && pilAn > 0 && (simdi - An(pilAn)).TotalMinutes < 20;
    public string Kalan(DateTime simdi)
    {
        if (Sarjda(simdi)) return "Şarjda";
        if (biter <= 0) return "—";
        var s = (An(biter) - simdi).TotalHours;
        if (s <= 0) return "Bitti";
        if (s < 1) return "1 saatten az";
        if (s < 36) return Math.Round(s) + " saat";
        return (Math.Round(s / 12) / 2).ToString("0.#", Tr) + " gün";
    }
    public Bilgi.Nokta[] Noktalar(DateTime simdi)
    {
        var b = BugunMu(simdi); var k = Kalan(simdi);
        var az = !Sarjda(simdi) && (pil is int p && p <= 15 || biter > 0 && (An(biter) - simdi).TotalHours < 6);
        return new Bilgi.Nokta[]
        {
            new("Adım", "a", b ? Bilgi.Sayi(adim) : "—", Bilgi.Renk.Duz),
            new("Nabız", "n", nabiz is int n && (simdi - Zaman).TotalHours < 12 ? n.ToString() : "—", Bilgi.Renk.Duz),
            new("Uyku", "u", b && uyku is int u ? $"{u / 60}:{u % 60:00}" : "—", Bilgi.Renk.Duz),
            new("Kalan", "p", k, k == "—" ? Bilgi.Renk.Duz : az ? Bilgi.Renk.Yakin : Bilgi.Renk.Iyi),
        };
    }
    static string Vakit(DateTime d, DateTime simdi) => d.Date == simdi.Date ? d.ToString("HH:mm") : d.Date == simdi.Date.AddDays(1) ? "Yarın " + d.ToString("HH:mm") : d.ToString("d MMM HH:mm", Tr);
    /// Sıradaki alarm ve ilaç: simge, ad, vakit
    public List<(string Simge, string Ad, string Vakit)> Siradaki(DateTime simdi)
    {
        var l = new List<(string, string, string)>();
        var a = alarm.Where(x => x.m is >= 0 and < 1440).Select(x => { var d = simdi.Date.AddMinutes(x.m); return (An: d <= simdi ? d.AddDays(1) : d, x.n); }).OrderBy(x => x.An).ToList();
        if (a.Count > 0) l.Add(("z", string.IsNullOrWhiteSpace(a[0].n) ? "Alarm" : a[0].n, Vakit(a[0].An, simdi)));
        var i = ilac.Select(An).Where(x => x > simdi).OrderBy(x => x).ToList();
        if (i.Count > 0) l.Add(("h", "İlaç", Vakit(i[0], simdi)));
        return l;
    }
    ImageSource? cizili;
    public ImageSource? Yuz()
    {
        if (cizili != null || string.IsNullOrEmpty(resim)) return cizili;
        try { return cizili = Kart.Resim(new MemoryStream(Convert.FromBase64String(resim))); } catch { return null; }
    }
}
