using System;
using System.Collections.Generic;
using System.Linq;
using System.Text.RegularExpressions;

namespace DillerCemberi {
    public sealed class Draft {
        public string Lang, Term = "", Meaning = "", Example = "", Source = "", Gender;
        /// Artikel bulunamadıysa kullanıcıya sorulur.
        public bool NeedsArticle;
        public string Title { get { return Gender == null ? Term : Articles.Title(Term, Gender, Lang); } }
    }

    /// Görüntüden okunan veya yapıştırılan yazıda dili, kelimeyi, anlamı ve örneği ayırır.
    public static class Reader {
        static readonly Dictionary<string, HashSet<string>> common = new Dictionary<string, string> {
            { "en", "the and is of to in that it was for with he she they have not are this but his her had from you a an be were my" },
            { "fr", "le la les des du un une est et dans pour que qui il elle nous vous je pas ne sur au aux avec son sa ses ce cette sont était a" },
            { "de", "der die das und ist nicht ein eine einen den dem des mit zu auf für im von er sie es wir ich sich war hat auch nach in" },
            { "es", "el la los las de que y en un una es por con para no se su del al lo como más pero fue está son yo mi" },
            { "it", "il lo la gli le di che e è un una in per non con sono del della nel si da al ha come più ma questo i" },
            { "la", "et est non sunt quod cum ad in sed qui quae ut ab ex per nec atque esse erat hoc enim autem etiam nihil omnia quam si aut vel ego ergo nos iacta" },
            { "tr", "ve bir bu da de için ile çok ama gibi daha ne var yok o ben sen biz olarak kadar sonra olan mi mı değil her" }
        }.ToDictionary(p => p.Key, p => new HashSet<string>(p.Value.Split(' ')));

        public static bool IsSentence(string text) {
            if (text.Any(IsHan)) return text.Count(IsHan) > 6 || text.IndexOfAny("。！？，".ToCharArray()) >= 0;
            int words = text.Split((char[])null, StringSplitOptions.RemoveEmptyEntries).Length;
            return words > 4 || words > 2 && ".!?…".IndexOf(text[text.Length - 1]) >= 0;
        }
        public static bool IsHan(char c) { return c >= 0x3400 && c <= 0x9FFF; }
        static bool IsArabic(char c) { return c >= 0x0600 && c <= 0x06FF; }

        /// Her dil için puan. Yazı sistemi kesindir, Latin harflilerde sık kelimelere bakılır.
        static Dictionary<string, double> Scores(string text) {
            var s = new Dictionary<string, double>();
            if (text.Any(IsHan)) { s["zh"] = 10; return s; }
            if (text.Count(IsArabic) > 1) { s["arz"] = 10; return s; }
            var lower = text.ToLowerInvariant();
            var words = Regex.Matches(lower, @"\p{L}+").Cast<Match>().Select(m => m.Value).ToList();
            foreach (var l in common) s[l.Key] = words.Count(l.Value.Contains);
            if (Regex.IsMatch(lower, "[ğış]")) s["tr"] += 2; if (lower.Contains("ß")) s["de"] += 2; if (Regex.IsMatch(lower, "[ñ¿¡]")) s["es"] += 2;
            if (Regex.IsMatch(lower, "[êœçàù]")) s["fr"] += 0.5; if (Regex.IsMatch(lower, "[äöü]")) { s["de"] += 0.5; s["tr"] += 0.4; }
            if (s["la"] > 0) s["la"] += 0.6 * words.Count(w => w.Length > 3 && Regex.IsMatch(w, "(orum|arum|ibus|ntur|unt|isse|um|us|am|ae)$"));
            return s;
        }
        static string Best(string text, IEnumerable<string> allowed) {
            var s = Scores(text); var top = s.Where(p => p.Value > 0 && allowed.Contains(p.Key)).OrderByDescending(p => p.Value).ToList();
            return top.Count == 0 || top.Count > 1 && top[0].Value - top[1].Value < 0.4 ? null : top[0].Key;
        }

        public static string Headword(string line) {
            var text = Regex.Replace(line, @"[\[/(（【].*$", "");
            if (text.Any(IsHan)) return new string(text.SkipWhile(c => !IsHan(c)).TakeWhile(IsHan).ToArray());
            text = Regex.Split(text, "[,;:·]")[0];
            var labels = new HashSet<string>("noun verb adjective adverb adj. adj n. v. adv. nom verbe adjectif adverbe masculin féminin substantiv adjektiv sustantivo adjetivo verbo isim fiil sıfat zarf".Split(' '));
            var words = text.Split((char[])null, StringSplitOptions.RemoveEmptyEntries).ToList();
            while (words.Count > 1 && labels.Contains(words[words.Count - 1].ToLowerInvariant())) words.RemoveAt(words.Count - 1);
            return string.Join(" ", words).Trim(' ', '.', '!', '?', '"', '“', '”', '«', '»', '-');
        }
        static string Stem(string term) { var t = Text.Fold(term).Split(' ').Last(); return t.Length > 5 ? t.Substring(0, t.Length - 2) : t; }

        public static Draft Read(string text, Store store) {
            var lines = (text ?? "").Split('\n').Select(l => l.Trim().Trim('•', '·', '|', '*', '–', '—', '<', '>', '›', '‹').Trim())
                .Where(l => l.Count(char.IsLetter) > 1 || l.Any(IsHan)).Where(l => l.Count(char.IsLetter) > l.Length * 0.5 && !l.Contains("://") && !l.Contains("www.")).ToList();
            var draft = new Draft { Source = string.Join("\n", lines) };
            var active = store.State.Langs; var meaningCodes = new HashSet<string>(active.Select(store.MeaningCode));
            var everyone = Lang.All.Select(l => l.Code).ToArray();
            var totals = new Dictionary<string, double>();
            foreach (var line in lines) {
                var best = Best(line, everyone);
                if (best != null) { double v; totals.TryGetValue(best, out v); totals[best] = v + line.Length * (active.Contains(best) ? 1.5 : 1); }
            }
            foreach (var c in active) { var m = store.MeaningCode(c); if (m != c && totals.ContainsKey(c) && !(active.Contains(m) && store.MeaningCode(m) == c)) totals.Remove(m); }
            foreach (var m in meaningCodes) if (totals.Count > 1 && !active.Contains(m)) totals.Remove(m);
            if (totals.Count == 0) { if (lines.Count > 0 && !IsSentence(lines[0])) draft.Term = Headword(lines[0]); return draft; }
            var code = draft.Lang = totals.OrderByDescending(p => p.Value).First().Key;
            var meaning = store.MeaningCode(code); bool own = meaning == code;
            var sentences = lines.Where(l => IsSentence(l) && (own || Best(l, new[] { code, meaning }) == code)).ToList();
            var heads = lines.Where(l => !IsSentence(l) && Headword(l).Length > 0 && (code != "zh" || l.Any(IsHan))).ToList();
            var head = heads.FirstOrDefault(h => sentences.Any(s => Text.Fold(s).Contains(Stem(Headword(h))))) ?? heads.FirstOrDefault();
            if (head == null) { draft.Example = sentences.FirstOrDefault() ?? ""; return draft; }
            draft.Term = Headword(head);
            draft.Example = sentences.FirstOrDefault(s => Text.Fold(s).Contains(Stem(draft.Term))) ?? "";
            int at = lines.IndexOf(head);
            draft.Meaning = lines.Skip(at + 1).FirstOrDefault(l => l != draft.Example && (own
                ? l.Split(' ').Length > 2 && !Text.Fold(l).Contains(Stem(draft.Term)) : Best(l, new[] { code, meaning }) != code && (code != "zh" || !l.Any(IsHan)))) ?? "";
            FillArticle(draft, store);
            return draft;
        }

        /// Artikel önce kelimenin kendisinde, sonra hazır listelerde, sonra cümlede aranır.
        public static void FillArticle(Draft d, Store store) {
            d.Gender = null; d.NeedsArticle = false;
            if (Articles.Of(d.Lang).Length == 0 || d.Term.Length == 0) return;
            d.Gender = Articles.Gender(d.Term, d.Lang);
            var noun = Articles.Noun(d.Term, d.Lang); bool had = noun != d.Term;
            if (d.Gender != null) { d.Term = noun; return; }
            var fold = Text.Fold(noun);
            var same = store.Words(d.Lang).Where(w => Text.Fold(Articles.Noun(w.Term, d.Lang)) == fold).ToList();
            foreach (var w in same) {
                var kinds = Regex.Matches(w.Grammar ?? "", "eril|dişil|nötr").Cast<Match>().Select(m => m.Value).Distinct().ToList();
                if (kinds.Count == 1) { d.Term = noun; d.Gender = kinds[0]; return; }
                if (kinds.Count > 1) { d.Term = noun; d.NeedsArticle = true; return; }
            }
            if (same.Count > 0 && !had && same.All(w => !(w.Grammar ?? "").StartsWith("isim", StringComparison.Ordinal) && !string.IsNullOrEmpty(w.Grammar))) return;
            var found = new HashSet<string>(); var word = Regex.Escape(noun);
            var rules = d.Lang == "de" ? new[] { "eril:(?:^|[.!?] )Der ", "eril:\\b[Ee]inen ", "dişil:\\b[Dd]ie ", "dişil:\\b[Ee]iner? ", "nötr:\\b[Dd]as " }
                : d.Lang == "fr" ? new[] { "eril:\\b(?:[Ll]e|[Uu]n|[Dd]u|[Aa]u) ", "dişil:\\b(?:[Ll]a|[Uu]ne|[Cc]ette) " }
                : d.Lang == "es" ? new[] { "eril:\\b(?:[Ee]l|[Uu]n|[Dd]el|[Aa]l) ", "dişil:\\b(?:[Ll]a|[Uu]na) " }
                : new[] { "eril:\\b(?:[Ii]l|[Ll]o|[Uu]n|[Uu]no|[Dd]el|[Nn]el) ", "dişil:\\b(?:[Ll]a|[Uu]na|[Dd]ella|[Nn]ella) " };
            foreach (var r in rules) { int i = r.IndexOf(':'); if (Regex.IsMatch(d.Example, r.Substring(i + 1) + word + "(?!\\p{L})")) found.Add(r.Substring(0, i)); }
            if (found.Count == 1) { d.Term = noun; d.Gender = found.First(); return; }
            d.NeedsArticle = had || found.Count > 1 || d.Lang == "de" && noun.Length > 0 && char.IsUpper(noun[0]) && !noun.Contains(" ");
            if (had) d.Term = noun;
        }
    }
}
