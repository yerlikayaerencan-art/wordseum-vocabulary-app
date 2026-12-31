using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

namespace DillerCemberi {
    /// Arayüz dili ve metin işleri. Anahtarlar Mac sürümünün çeviri dosyasıyla ortaktır.
    public static class Text {
        static Dictionary<string, string> table = new Dictionary<string, string>();
        static string folder;
        /// Çeviri dosyasındaki sütunların sırası.
        static readonly string[] Codes = { "tr", "en", "fr", "zh", "de", "es", "it", "ar", "la" };
        public static readonly KeyValuePair<string, string>[] Interface = new[] { "tr|Türkçe", "en|English", "fr|Français", "de|Deutsch", "es|Español", "it|Italiano", "zh|中文", "ar|العربية", "la|Latina" }
            .Select(x => new KeyValuePair<string, string>(x.Split('|')[0], x.Split('|')[1])).ToArray();
        public static string Date(DateTime day) {
            return Ui == "la" ? day.ToString("d. M. yyyy", Culture) : day.ToString(Ui == "tr" ? "d MMMM dddd" : Ui == "en" ? "dddd, d MMMM" : Ui == "zh" ? "M月d日 dddd" : Ui == "de" ? "dddd, d. MMMM" : Ui == "es" ? "dddd, d 'de' MMMM" : "dddd d MMMM", Culture);
        }
        public static string Ui = "tr";
        public static CultureInfo Culture = CultureInfo.InvariantCulture;
        public static string SystemCode = "en";

        public static void Load(string data, string chosen, string system) {
            folder = data;
            SystemCode = system == "ar" ? "arz" : system;
            Ui = Codes.Contains(chosen) ? chosen : Codes.Contains(system) ? system : "en";
            try { Culture = Ui == "la" ? CultureInfo.InvariantCulture : CultureInfo.GetCultureInfo(Ui == "ar" ? "ar-EG" : Ui); } catch (CultureNotFoundException) { }
            table = new Dictionary<string, string>();
            int column = Array.IndexOf(Codes, Ui);
            foreach (var name in new[] { "ceviri.tsv", "ceviri-ek.tsv" })
                foreach (var line in File.ReadLines(Path.Combine(folder, name), Encoding.UTF8)) {
                    var p = line.Split('\t');
                    if (Ui != "tr" && p.Length == Codes.Length) table[p[0]] = p[column];
                }
        }
        /// Arapça arayüzde Latin harfli yazı kendi yönünde kalır.
        public static bool LeftToRight(string text) { return Ui == "ar" && !string.IsNullOrEmpty(text) && !text.Any(c => c >= '\u0590' && c <= '\u08FF' || c >= '\uFB1D' && c <= '\uFEFC'); }
        public static bool Has(string key) { return Ui == "tr" || table.ContainsKey(key); }

        /// %@ ve %lld sırayla doldurulur, %2$@ gibi numaralılar yerine göre.
        public static string T(string key, params object[] values) {
            string text; if (!table.TryGetValue(key, out text)) text = key;
            int next = 0;
            return values.Length == 0 ? text : Regex.Replace(text, @"%(?:(\d)\$)?(?:@|lld)", m => {
                int i = m.Groups[1].Success ? int.Parse(m.Groups[1].Value) - 1 : next++;
                return i < values.Length ? Convert.ToString(values[i], Culture) : "";
            });
        }
        public static string ListName(string list) { return list == LangSettings.Everything ? T("Bütün listeler") : list == LangSettings.Mine ? T("Kelimelerim") : list == LangSettings.Hsk ? T("HSK aralığı") : list; }
        public static string Grammar(string grammar) {
            var words = Regex.Split(grammar ?? "", "[,/·]").Select(w => w.Trim()).ToArray();
            return words.All(Has) ? Regex.Replace(grammar ?? "", @"\p{L}+", m => T(m.Value)) : grammar;
        }

        /// Büyük küçük harf ve aksan farkını siler.
        public static string Fold(string text) {
            var b = new StringBuilder();
            foreach (char c in (text ?? "").Normalize(NormalizationForm.FormD)) if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) b.Append(c);
            return b.ToString().Normalize(NormalizationForm.FormC).ToLowerInvariant().Trim();
        }
    }
}
