using System.Globalization;
using System.IO;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace AracPanosu;

/// Telefondan gelen araç bilgisi (Araçlarım: PcPano.swift). Günler 1 Ocak 2020'den beri sayılır, 0: yok
public sealed class Bilgi
{
    public long t { get; set; }
    public int mu { get; set; }
    public int si { get; set; }
    public int ks { get; set; }
    public int bg { get; set; }
    public int? bk { get; set; }
    public int? lt { get; set; }
    public int? yz { get; set; }
    public int kalan { get; set; }
    public int km { get; set; } = -1;
    public int tl { get; set; }
    public int dolum { get; set; }
    public int gun { get; set; }

    static readonly DateTime Bas = new(2020, 1, 1);
    static readonly CultureInfo Tr = CultureInfo.GetCultureInfo("tr-TR");
    public static string Sayi(int n) => n.ToString("N0", Tr);
    public DateTime Zaman => DateTimeOffset.FromUnixTimeMilliseconds(t).LocalDateTime;

    /// Yeni ayda ilk kayda kadar aylık rakamlar sıfırdır
    public Bilgi BuAy(DateTime simdi)
    {
        var s = (Bilgi)MemberwiseClone();
        if (gun > 0) { var d = Bas.AddDays(gun); if (d.Year != simdi.Year || d.Month != simdi.Month) { s.km = 0; s.tl = 0; s.dolum = 0; } }
        return s;
    }
    public enum Renk { Duz, Iyi, Yakin }
    public readonly record struct Nokta(string Ad, string Simge, string Yazi, Renk Renk);
    static int? Kalan(int g, DateTime simdi) => g > 0 ? (int)(Bas.AddDays(g) - simdi.Date).TotalDays : null;
    static Nokta Gun(string ad, string simge, int? n) => n is not int x ? new(ad, simge, "—", Renk.Duz)
        : new(ad, simge, x < 0 ? "Geçti" : x == 0 ? "Bugün" : x + " gün", x <= 15 ? Renk.Yakin : x > 120 ? Renk.Iyi : Renk.Duz);
    /// Telefondaki widget ile aynı kurallar
    public Nokta[] Noktalar(DateTime simdi, bool kasko)
    {
        Nokta u;
        if (kasko) u = Gun("Kasko", "s", Kalan(ks, simdi));
        else
        {
            var d = Kalan(bg, simdi);
            if (bk is int k && (d is null || k / 33.0 < d))
            {
                var r = k < 100 ? k / 10 * 10 : k / 100 * 100;
                u = new("Bakım", "b", k < 0 ? "Geçti" : Sayi(r) + " km", k <= 1000 ? Renk.Yakin : k > 4000 ? Renk.Iyi : Renk.Duz);
            }
            else u = Gun("Bakım", "b", d);
        }
        var y = lt is int l ? new Nokta("Yakıt", "y", l + " L", l == 0 || (kalan > 0 && kalan <= 30) ? Renk.Yakin : Renk.Duz)
            : new Nokta("Dolum", "y", km < 0 ? "—" : dolum + " kez", Renk.Duz);
        return new[] { Gun("Muayene", "m", Kalan(mu, simdi)), Gun("Sigorta", "e", Kalan(si, simdi)), u, y };
    }
    public static Bilgi? Oku(byte[] d)
    {
        try { return JsonSerializer.Deserialize<Bilgi>(d); } catch { return null; }
    }
    public static int GunNo(DateTime d) => (int)(d.Date - Bas).TotalDays;
}

/// Karekoddaki 32 rastgele bayt. Konu adı ve şifre bundan türetilir (telefondaki PanoAnahtar ile aynı); sunucu içeriği göremez
public sealed class Anahtar
{
    public readonly byte[] Ham;
    public readonly string Konu;
    readonly byte[] sifre;
    public const string Ek = "/w", SaatEk = "/s", KadranEk = "/k", AyrintiEk = "/g", IsEk = "/c", GecmisEk = "/h", EkranEk = "/e", GirisEk = "/f";
    public Anahtar(byte[] h)
    {
        Ham = h;
        Konu = "arck/" + Convert.ToHexString(SHA256.HashData(h.Concat(Encoding.UTF8.GetBytes("konu")).ToArray()), 0, 16).ToLowerInvariant();
        sifre = SHA256.HashData(h.Concat(Encoding.UTF8.GetBytes("sifre")).ToArray());
    }
    public static Anahtar Yeni() => new(RandomNumberGenerator.GetBytes(32));
    public string Metin => Convert.ToBase64String(Ham).Replace('+', '-').Replace('/', '_').TrimEnd('=');
    public static Anahtar? Coz(string? s)
    {
        if (string.IsNullOrEmpty(s)) return null;
        try { var t = s.Replace('-', '+').Replace('_', '/'); while (t.Length % 4 != 0) t += "="; var d = Convert.FromBase64String(t); return d.Length == 32 ? new(d) : null; } catch { return null; }
    }
    /// 12 bayt sayı + şifreli metin + 16 bayt etiket
    public byte[]? Ac(byte[] d, string ek = Ek)
    {
        if (d.Length < 29) return null;
        try
        {
            var o = new byte[d.Length - 28];
            using var a = new AesGcm(sifre, 16);
            a.Decrypt(d.AsSpan(0, 12), d.AsSpan(12, o.Length), d.AsSpan(12 + o.Length, 16), o, Encoding.UTF8.GetBytes(ek));
            return o;
        }
        catch (CryptographicException) { return null; }
    }
    public byte[] Kapat(byte[] d, string ek = Ek)
    {
        var n = RandomNumberGenerator.GetBytes(12); var c = new byte[d.Length]; var t = new byte[16];
        using var a = new AesGcm(sifre, 16);
        a.Encrypt(n, d, c, t, Encoding.UTF8.GetBytes(ek));
        return n.Concat(c).Concat(t).ToArray();
    }
}

public sealed class Ayar
{
    public string? Anahtar { get; set; }
    public string Plaka { get; set; } = "";
    public double? X { get; set; }
    public double? Y { get; set; }
    public double Boyut { get; set; } = 0.85;
    public bool Ustte { get; set; }
    public bool Kasko { get; set; }
    public bool Kuruldu { get; set; }
    public Bilgi? Son { get; set; }
    public bool AracGizli { get; set; }
    public bool SaatGizli { get; set; }
    public bool SaatKucuk { get; set; }
    public bool SaatUstte { get; set; }
    public double? SaatX { get; set; }
    public double? SaatY { get; set; }
    public double SaatBoyut { get; set; } = 0.85;
    public SaatBilgi? SaatSon { get; set; }

    public static readonly string Klasor = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AracPanosu");
    static string Dosya => Path.Combine(Klasor, "ayar.json");
    public static string Resim => Path.Combine(Klasor, "araba-resmi.png");
    public static Ayar Yukle()
    {
        try { return JsonSerializer.Deserialize<Ayar>(File.ReadAllText(Dosya)) ?? new(); } catch { return new(); }
    }
    public void Kaydet()
    {
        try
        {
            Directory.CreateDirectory(Klasor);
            File.WriteAllText(Dosya + ".yeni", JsonSerializer.Serialize(this));
            File.Move(Dosya + ".yeni", Dosya, true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
