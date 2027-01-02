using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Text;

namespace DillerCemberi {
    /// Bir dil. Key arşivde ve yedekte saklanan Türkçe addır, Mac sürümüyle aynıdır.
    public sealed class Lang {
        public readonly string Key, Native, Code, Voice, Mark, Color;
        Lang(string key, string native, string code, string voice, string mark, string color) {
            Key = key; Native = native; Code = code; Voice = voice; Mark = mark; Color = color;
        }
        public string Name { get { return Text.T(Key); } }
        public override string ToString() { return Name; }

        public static readonly Lang[] All = {
            new Lang("Çince", "中文", "zh", "zh-CN", "中", "#E5484D"),
            new Lang("İngilizce", "English", "en", "en-GB", "En", "#6E56CF"),
            new Lang("Fransızca", "Français", "fr", "fr-FR", "Fr", "#2F80ED"),
            new Lang("Almanca", "Deutsch", "de", "de-DE", "De", "#E8903A"),
            new Lang("İspanyolca", "Español", "es", "es-ES", "Es", "#D9A300"),
            new Lang("İtalyanca", "Italiano", "it", "it-IT", "It", "#2E9E5B"),
            new Lang("Mısır Arapçası", "مصري", "arz", "ar-EG", "ع", "#0E9AA7"),
            new Lang("Latince", "Latina", "la", "it-IT", "La", "#B23BC4"),
            new Lang("Türkçe", "Türkçe", "tr", "tr-TR", "Tr", "#D6336C")
        };
        public static Lang Of(string codeOrKey) { return All.FirstOrDefault(l => l.Code == codeOrKey || l.Key == codeOrKey); }
        public bool IsChinese { get { return Code == "zh"; } }
        /// Uygulamayla gelen listeler. Çincede yerini HSK alır.
        public string[] BuiltIn { get { return IsChinese ? new string[0] : Levels; } }
        public static readonly string[] Levels = { "A1", "A2", "B1", "B2", "C1", "C2" };
    }

    [DataContract] public sealed class Word {
        [DataMember] public string Lang, List, Term, Grammar = "", Meaning = "", Example = "", Pinyin = "", Notes = "";
        /// Çince kelimenin HSK seviyesi.
        [DataMember] public int Hsk;
        /// Ders kitabındaki yerler ("4A.3"). Seçili HSK sürümüne göre her açılışta yeniden bulunur, saklanmaz.
        public string[] Lessons; public string Lesson;
        public Word Copy(string list, string meaning = null) {
            var w = (Word)MemberwiseClone(); w.List = list; if (meaning != null) w.Meaning = meaning; return w;
        }
        /// "isim, eril / dişil" kelimeler iki artikelle görünür.
        public string Title {
            get {
                var first = (Term ?? "").Split('\n')[0];
                if (Grammar == null || !Grammar.StartsWith("isim, ") || !Grammar.Contains(" / ") || Lang == "zh") return first;
                var kinds = Grammar.Substring(6).Split(new[] { " · " }, StringSplitOptions.None)[0].Split(new[] { " / " }, StringSplitOptions.None);
                var labels = Articles.Of(Lang).Where(a => kinds.Contains(a.Gender)).Select(a => a.Label).ToArray();
                return labels.Length == 0 ? first : string.Join(" / ", labels) + " " + first;
            }
        }
    }

    /// Bir HSK sürümünden ötekine geçince önceki seçim unutulmaz.
    [DataContract] public sealed class HskChoice { [DataMember] public int From = 1, To = 1; [DataMember] public List<string> Units; }

    [DataContract] public sealed class LangSettings {
        public const string Mine = "Kelimelerim", Everything = "*", Hsk = "#HSK";
        /// Kartlarda gösterilen listeler satır satır saklanır. Boş küme hepsi demektir.
        public HashSet<string> Picked { get { return new HashSet<string>(Shown == Everything ? new string[0] : Shown.Split('\n')); } }
        [DataMember] public string Meaning = "system", Intake = Mine, Shown = Everything;
        [DataMember] public List<string> Lists = new List<string> { Mine };
        [DataMember] public bool Dictionary = true;
        [DataMember] public int HskFrom = 1, HskTo = 1;
        /// HSK 3.0 seçiliyse "3.0", değilse boş.
        [DataMember] public string HskVersion;
        /// Kartlara girecek üniteler. Boşsa aralığın tamamı.
        [DataMember] public List<string> HskUnits;
        [DataMember] public HskChoice HskOther;
        public bool IsHsk3 { get { return HskVersion == "3.0"; } }
        public int HskMax { get { return IsHsk3 ? 7 : 6; } }
        /// 7, 8 ve 9 tek sınavdır, listesi de ortaktır.
        public static string HskName(int level) { return level >= 7 ? "HSK 7–9" : "HSK " + level; }
        public static int HskLevel(string lesson) { return lesson[0] - '0'; }
    }
    [DataContract] public sealed class Position { [DataMember] public int Day; [DataMember] public string Term; }
    [DataContract] public sealed class Review { [DataMember] public DateTime Due; [DataMember] public int Interval, Attempts; }

    [DataContract] public sealed class State {
        [DataMember] public int Version = 1;
        /// Arşivi son yazan uygulama sürümü. 3.6’dan önce yoktu.
        [DataMember] public string App;
        [DataMember] public string Ui = "", Watch = "", Seed = Guid.NewGuid().ToString("N");
        [DataMember] public bool Ready, Daily = true;
        [DataMember] public List<string> Langs = new List<string> { "zh", "fr", "en" };
        [DataMember] public Dictionary<string, LangSettings> Settings = new Dictionary<string, LangSettings>();
        [DataMember] public List<Word> Words = new List<Word>();
        /// "de|der Tisch" → important veya known
        [DataMember] public Dictionary<string, string> Marks = new Dictionary<string, string>();
        [DataMember] public Dictionary<string, Position> Cards = new Dictionary<string, Position>();
        [DataMember] public Dictionary<string, Review> Reviews = new Dictionary<string, Review>();
    }

    public sealed class UserError : Exception { public UserError(string message) : base(message) { } }

    public static class Json {
        static readonly DataContractJsonSerializerSettings settings = new DataContractJsonSerializerSettings { UseSimpleDictionaryFormat = true };
        public static T Read<T>(Stream s) { return (T)new DataContractJsonSerializer(typeof(T), settings).ReadObject(s); }
        public static byte[] Write<T>(T value) {
            using (var m = new MemoryStream()) { new DataContractJsonSerializer(typeof(T), settings).WriteObject(m, value); return m.ToArray(); }
        }
        /// Yarım kalan yazma eski dosyayı bozmaz.
        public static void Save(string path, byte[] data) {
            Directory.CreateDirectory(Path.GetDirectoryName(path));
            var temp = path + ".yeni";
            using (var f = new FileStream(temp, FileMode.Create, FileAccess.Write)) { f.Write(data, 0, data.Length); f.Flush(true); }
            if (File.Exists(path)) File.Replace(temp, path, null); else File.Move(temp, path);
        }
    }

    public static class Articles {
        public sealed class Choice { public string Label, Gender; }
        static Choice C(string l, string g) { return new Choice { Label = l, Gender = g }; }
        static readonly Dictionary<string, Choice[]> all = new Dictionary<string, Choice[]> {
            { "de", new[] { C("der", "eril"), C("die", "dişil"), C("das", "nötr") } }, { "fr", new[] { C("le", "eril"), C("la", "dişil") } },
            { "es", new[] { C("el", "eril"), C("la", "dişil") } }, { "it", new[] { C("il", "eril"), C("la", "dişil") } } };
        static readonly Dictionary<string, string[]> others = new Dictionary<string, string[]> {
            { "de", new[] { "ein ", "eine " } }, { "fr", new[] { "un ", "une ", "l'", "l’", "les ", "des " } },
            { "es", new[] { "un ", "una ", "los ", "las " } }, { "it", new[] { "lo ", "un ", "uno ", "una ", "un'", "un’", "l'", "l’", "i ", "gli ", "le " } } };
        static readonly string[] aspirated = ("hach hain hall halt hamac hameau hamster hanche handicap hangar harc haricot harnais harpe hasard hate hauss haut havre heros heurt hibou "
            + "hierarchie hockey homard honte hoquet hors hotte housse hublot huit hurl hutte hernie herisson hetre").Split(' ');
        static readonly HashSet<string> stressedA = new HashSet<string>("agua aguila alma arma ala aula hambre area ama hacha hada habla alba ancla ave haba arca acta asma aspa ansia haya".Split(' '));

        public static Choice[] Of(string code) { Choice[] c; return all.TryGetValue(code ?? "", out c) ? c : new Choice[0]; }

        public static string Title(string noun, string gender, string code) {
            var article = Of(code).FirstOrDefault(a => a.Gender == gender);
            if (article == null) return noun;
            var plain = Text.Fold(noun);
            bool vowel = plain.Length > 0 && "aeiouœæ".IndexOf(plain[0]) >= 0;
            if (code == "fr" && (vowel || plain.StartsWith("h", StringComparison.Ordinal) && !aspirated.Any(h => plain.StartsWith(h, StringComparison.Ordinal)))) return "l’" + noun;
            if (code == "it") {
                if (vowel) return "l’" + noun;
                if (gender == "eril" && System.Text.RegularExpressions.Regex.IsMatch(plain, "^(s[^aeiou]|z|gn|ps|pn|x|y)")) return "lo " + noun;
            }
            if (code == "es" && gender == "dişil" && stressedA.Contains(plain)) return "el " + noun;
            return article.Label + " " + noun;
        }

        /// "die Katze" → Katze
        public static string Noun(string term, string code) {
            var text = (term ?? "").Split('\n')[0].Trim();
            var labels = Of(code);
            if (labels.Length == 0) return text;
            foreach (var a in labels) foreach (var b in labels) {
                var both = a.Label + " / " + b.Label + " ";
                if (a != b && text.StartsWith(both, StringComparison.OrdinalIgnoreCase)) return text.Substring(both.Length).Trim();
            }
            foreach (var p in labels.Select(a => a.Label + " ").Concat(others[code]))
                if (text.Length > p.Length && text.StartsWith(p, StringComparison.OrdinalIgnoreCase)) return text.Substring(p.Length).Trim();
            return text;
        }

        /// Artikelin gösterdiği cinsiyet. Bilinmiyorsa null.
        public static string Gender(string term, string code) {
            var t = (term ?? "").Trim();
            var noun = Noun(t, code);
            if (noun == t) return null;
            if (code == "es" && stressedA.Contains(Text.Fold(noun))) return "dişil";
            var head = t.Substring(0, t.Length - noun.Length).Trim().ToLowerInvariant();
            var direct = Of(code).FirstOrDefault(a => a.Label == head);
            if (direct != null) return direct.Gender;
            if (head == "eine" || head == "une" || head == "una" || head == "un'" || head == "un’") return "dişil";
            if (code != "de" && (head == "un" || head == "uno" || head == "lo")) return "eril";
            return null;
        }
    }

    /// Uygulamanın bütün kuralları. Pencerelerden bağımsızdır.
    public sealed class Store {
        public State State { get; private set; }
        public string Folder { get; private set; }
        public string Problem;
        public event Action Changed;
        /// Kelime, dil kodu, anlam dili → anlam. Boşsa internete çıkılmaz.
        public Func<string, string, string, string> Lookup;
        readonly string data;
        readonly Func<DateTime> now;
        readonly Dictionary<string, List<Word>> bundled = new Dictionary<string, List<Word>>();
        readonly Dictionary<string, List<Word>> shown = new Dictionary<string, List<Word>>();
        readonly HashSet<string> missing = new HashSet<string>();
        Dictionary<string, string> meanings = new Dictionary<string, string>();
        bool readable;

        public Store(string folder, string data, Func<DateTime> now = null) {
            Folder = folder; this.data = data; this.now = now ?? (() => DateTime.Now);
            State = new State();
            try {
                if (File.Exists(Archive)) {
                    var old = File.ReadAllBytes(Archive);
                    try { State = Open(old); if (State.App != AppVersion) KeepCopyBeforeUpgrade(old); } catch (Exception e) { if (!Recover(old)) throw new UserError(e.Message); }
                }
                readable = true;
            } catch (Exception e) { Problem = Text.T("Arşiv açılamadı. %@", e.Message); }
            try { if (File.Exists(MeaningFile)) using (var f = File.OpenRead(MeaningFile)) meanings = Json.Read<Dictionary<string, string>>(f) ?? meanings; } catch (Exception) { }
        }

        string Archive { get { return Path.Combine(Folder, "Diller-Cemberi.json"); } }
        string MeaningFile { get { return Path.Combine(Folder, "Anlamlar.json"); } }

        string Backups { get { return Path.Combine(Folder, "Diller-Cemberi-Yedekler"); } }
        public static string AppVersion = typeof(Store).Assembly.GetName().Version.ToString(2);
        static State Open(byte[] data) { using (var m = new MemoryStream(data)) return Repair(Json.Read<State>(m)); }

        /// Yeni sürüm ilk kez yazmadan önce eski arşivi olduğu gibi saklar. Günlük yedeklerle birlikte silinmez.
        void KeepCopyBeforeUpgrade(byte[] data) {
            var copy = Path.Combine(Backups, "surum-oncesi-" + AppVersion + ".json");
            try { if (!File.Exists(copy)) Json.Save(copy, data); } catch (Exception e) { Problem = Text.T("Kaydedilemedi: %@", e.Message); }
        }
        [DataContract] sealed class Header { [DataMember] public int Version; }
        /// Arşiv okunamıyorsa en yeni sağlam yedek açılır. Okunamayan dosya da saklanır.
        bool Recover(byte[] broken) {
            // Daha yeni bir uygulamanın arşivi bozuk değildir, ona dokunulmaz.
            try { using (var m = new MemoryStream(broken)) if (Json.Read<Header>(m).Version > 1) return false; } catch (Exception) { }
            if (!Directory.Exists(Backups)) return false;
            foreach (var file in Directory.GetFiles(Backups, "*.json").Where(f => !Path.GetFileName(f).StartsWith("bozuk-", StringComparison.Ordinal)).OrderByDescending(File.GetLastWriteTimeUtc)) {
                State found; try { found = Open(File.ReadAllBytes(file)); } catch (Exception) { continue; }
                Json.Save(Path.Combine(Backups, "bozuk-" + now().ToString("yyyy-MM-dd-HHmmss", CultureInfo.InvariantCulture) + ".json"), broken);
                State = found; Problem = Text.T("Arşiv okunamadı, son sağlam yedek açıldı: %@", Path.GetFileName(file)); return true;
            }
            return false;
        }

        /// Eksik alanlı veya elle değiştirilmiş arşiv de açılır.
        static State Repair(State s) {
            if (s == null || s.Version != 1) throw new UserError(Text.T("Desteklenmeyen arşiv sürümü."));
            s.Langs = (s.Langs ?? new List<string>()).Where(c => Lang.Of(c) != null).Distinct().ToList();
            if (s.Langs.Count == 0) s.Langs = new List<string> { "zh", "fr", "en" };
            s.Settings = s.Settings ?? new Dictionary<string, LangSettings>();
            foreach (var x in s.Settings.Values) {
                x.Lists = (x.Lists ?? new List<string>()).Where(l => !string.IsNullOrWhiteSpace(l)).Distinct().ToList();
                if (x.Lists.Count == 0) x.Lists.Add(LangSettings.Mine);
                x.Meaning = x.Meaning ?? "system"; x.Shown = x.Shown ?? LangSettings.Everything;
                x.HskFrom = Math.Max(1, Math.Min(x.HskMax, x.HskFrom)); x.HskTo = Math.Max(x.HskFrom, Math.Min(x.HskMax, x.HskTo));
                if (x.HskUnits != null) x.HskUnits = x.HskUnits.Where(u => u != null && System.Text.RegularExpressions.Regex.IsMatch(u, @"^[1-6][AB]?\.\d{1,3}$")).ToList();
            }
            s.Words = (s.Words ?? new List<Word>()).Where(w => w != null && Lang.Of(w.Lang) != null && !string.IsNullOrWhiteSpace(w.Term)).ToList();
            foreach (var w in s.Words) { w.Meaning = w.Meaning ?? ""; w.Grammar = w.Grammar ?? ""; w.Example = w.Example ?? ""; w.Pinyin = w.Pinyin ?? ""; w.Notes = w.Notes ?? ""; }
            // Kelimesi olan her liste görünür kalır. Yeni sürümde adı kalkmış bir liste de kullanıcının listesi olur.
            foreach (var w in s.Words) {
                LangSettings x; if (!s.Settings.TryGetValue(w.Lang, out x) || x == null) s.Settings[w.Lang] = x = new LangSettings();
                if (string.IsNullOrWhiteSpace(w.List)) w.List = x.Lists[0];
                if (!Lang.Of(w.Lang).BuiltIn.Contains(w.List) && !x.Lists.Contains(w.List)) x.Lists.Add(w.List);
            }
            s.Marks = s.Marks ?? new Dictionary<string, string>(); s.Cards = s.Cards ?? new Dictionary<string, Position>();
            s.Reviews = s.Reviews ?? new Dictionary<string, Review>(); s.Seed = s.Seed ?? "1"; s.Ui = s.Ui ?? ""; s.Watch = s.Watch ?? "";
            return s;
        }

        /// Değişikliği kaydeder. Okunamayan arşivin üstüne yazılmaz.
        void Save(bool notify = true) {
            shown.Clear();
            if (readable) try {
                State.App = AppVersion; var bytes = Json.Write(State);
                Json.Save(Archive, bytes);
                var backups = Backups;
                Json.Save(Path.Combine(backups, now().ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) + ".json"), bytes);
                foreach (var old in Directory.GetFiles(backups, "????-??-??.json").OrderByDescending(f => f, StringComparer.Ordinal).Skip(14)) File.Delete(old);
                Problem = null;
            } catch (Exception e) { Problem = Text.T("Kaydedilemedi: %@", e.Message); }
            if (notify) Notify();
        }
        void Notify() { var c = Changed; if (c != null) c(); }

        // Diller ve ayarları

        public IEnumerable<Lang> Langs { get { return State.Langs.Select(Lang.Of); } }
        public LangSettings Settings(string code) {
            LangSettings s;
            if (!State.Settings.TryGetValue(code, out s)) State.Settings[code] = s = new LangSettings();
            return s;
        }
        public void Change(string code, Action<LangSettings> change) { change(Settings(code)); Save(); }
        public void ChangeState(Action<State> change) { change(State); Save(); }
        public string MeaningCode(string code) {
            var m = Settings(code).Meaning;
            return m == "system" ? Text.SystemCode : m == "own" ? code : m;
        }
        public void AddLang(string code) { if (Lang.Of(code) != null && !State.Langs.Contains(code)) { State.Langs.Add(code); Save(); } }
        /// Dilin kelimeleri silinmez, yeniden ekleyince geri gelir.
        public void RemoveLang(string code) { if (State.Langs.Count > 1 && State.Langs.Remove(code)) Save(); }
        public void MoveLang(string code, int step) {
            int i = State.Langs.IndexOf(code), j = i + step;
            if (i < 0 || j < 0 || j >= State.Langs.Count) return;
            State.Langs.RemoveAt(i); State.Langs.Insert(j, code); Save();
        }

        // Listeler

        public List<string> Lists(string code) { return Lang.Of(code).BuiltIn.Concat(Settings(code).Lists).ToList(); }
        string ValidName(string name, string code, string except) {
            name = (name ?? "").Trim();
            if (name.Length == 0 || name == LangSettings.Everything || name == LangSettings.Hsk || name.IndexOfAny(new[] { '\n', '\r' }) >= 0) throw new UserError(Text.T("Listeye bir ad ver."));
            if (name.Length > 60) throw new UserError(Text.T("Geçersiz liste adı: %@", name));
            if (Lists(code).Any(l => l != except && string.Equals(l, name, StringComparison.CurrentCultureIgnoreCase))) throw new UserError(Text.T("Bu dilde aynı adlı bir liste var."));
            return name;
        }
        public void CreateList(string code, string name) { name = ValidName(name, code, null); Settings(code).Lists.Add(name); Save(); }
        public void RenameList(string code, string old, string name) {
            name = ValidName(name, code, old);
            var s = Settings(code); int i = s.Lists.IndexOf(old);
            if (i < 0 || name == old) return;
            s.Lists[i] = name; Relocate(code, old, name);
        }
        /// target boşsa kelimeler de silinir.
        public void DeleteList(string code, string name, string target) {
            var s = Settings(code);
            if (!s.Lists.Remove(name)) return;
            if (s.Lists.Count == 0) s.Lists.Add(LangSettings.Mine);
            Relocate(code, name, target);
        }
        void Relocate(string code, string old, string target) {
            var s = Settings(code);
            if (s.Intake == old) s.Intake = target ?? s.Lists[0];
            var shown = s.Shown.Split('\n').ToList(); int at = shown.IndexOf(old);
            if (at >= 0) { if (target != null && !shown.Contains(target)) shown[at] = target; else shown.RemoveAt(at); s.Shown = shown.Count == 0 ? LangSettings.Everything : string.Join("\n", shown); }
            foreach (var w in State.Words.Where(w => w.Lang == code && w.List == old).ToList()) {
                if (target != null) { w.List = target; continue; }
                State.Words.Remove(w); Forget(code, w.Term);
            }
            Save();
        }
        /// Kartlar için işaretlenebilen listeler.
        public List<string> Selectable(string code) { return (code == "zh" ? new[] { LangSettings.Hsk } : Lang.Of(code).BuiltIn).Concat(Settings(code).Lists).ToList(); }
        public HashSet<string> ShownLists(string code) { var all = Selectable(code); var p = Settings(code).Picked; p.IntersectWith(all); return p.Count == 0 ? new HashSet<string>(all) : p; }
        public void SetShown(string code, IEnumerable<string> lists) {
            var all = Selectable(code); var p = all.Where(new HashSet<string>(lists).Contains).ToList();
            if (p.Count > 0) Change(code, x => x.Shown = p.Count == all.Count ? LangSettings.Everything : string.Join("\n", p));
        }
        /// Son liste kapatılamaz.
        public void Show(string code, string list, bool on) { var p = ShownLists(code); if (on) p.Add(list); else p.Remove(list); SetShown(code, p); }
        public List<Word> Marked(string code, string mark) { 
            var all = Words(code).Where(w => Mark(code, w.Term) == mark).ToList();
            // Yalnız öteki HSK sürümünde bulunan veya yeni sürümün listelerinden çıkmış işaretli kelimeler de görünür.
            { var found = new HashSet<string>(all.Select(w => w.Term)); foreach (var t in State.Marks.Where(m => m.Value == mark && m.Key.StartsWith(code + "|", StringComparison.Ordinal)).Select(m => m.Key.Substring(code.Length + 1)).Where(t => !found.Contains(t))) all.Add((code == "zh" ? Other(t) : null) ?? new Word { Lang = code, Term = t, List = "" }); }
            return all.OrderBy(w => w.Title, StringComparer.CurrentCulture).ToList(); }
        Word Other(string term) {
            List<Word> words; var s = Settings("zh"); var key = s.IsHsk3 ? "zh" : "zh3";
            if (!bundled.TryGetValue(key, out words)) { var now = s.HskVersion; s.HskVersion = s.IsHsk3 ? null : "3.0"; try { words = Bundled("zh"); } finally { s.HskVersion = now; } }
            var w = words.FirstOrDefault(x => x.Term == term); if (w == null) return null;
            w = w.Copy(null); w.Hsk = 0; w.Lesson = null; return w;
        }
        void Forget(string code, string term) { State.Marks.Remove(code + "|" + term); State.Reviews.Remove(code + "|" + term); }

        // Kelimeler

        [DataContract] sealed class HskReading { [DataMember(Name = "pinyin")] public string Pinyin; [DataMember(Name = "meanings")] public string[] Meanings; }
        [DataContract] sealed class HskWord { [DataMember(Name = "hanzi")] public string Hanzi; [DataMember(Name = "level")] public int Level; [DataMember(Name = "readings")] public HskReading[] Readings; }
        [DataContract] sealed class Curated {
            [DataMember(Name = "deck")] public string Deck; [DataMember(Name = "level")] public string Level; [DataMember(Name = "term")] public string Term;
            [DataMember(Name = "grammar")] public string Grammar; [DataMember(Name = "meaning")] public string Meaning; [DataMember(Name = "example")] public string Example; [DataMember(Name = "notes")] public string Notes;
        }

        /// Uygulamayla gelen kelimeler. Dil ilk kez açılınca okunur.
        public List<Word> Bundled(string code) {
            List<Word> words; bool third = code == "zh" && Settings(code).IsHsk3; var turkish = MeaningCode(code) == "tr"; var key = third ? "zh3" : code == "zh" || turkish ? code : code + "|";
            if (bundled.TryGetValue(key, out words)) return words;
            words = new List<Word>();
            if (code == "zh") {
                using (var f = File.OpenRead(Path.Combine(data, third ? "hsk3.json" : "hsk2.json")))
                    foreach (var w in Json.Read<HskWord[]>(f)) words.Add(new Word { Lang = code, Hsk = w.Level, Term = w.Hanzi,
                        Pinyin = string.Join(" / ", w.Readings.Select(r => r.Pinyin).Distinct()), Meaning = string.Join(" · ", w.Readings[0].Meanings.Take(2)) });
            } else {
                using (var f = File.OpenRead(Path.Combine(data, "advanced.json")))
                    foreach (var w in Json.Read<Curated[]>(f)) if (Lang.Of(w.Deck).Code == code)
                        words.Add(new Word { Lang = code, List = w.Level, Term = w.Term, // Hazır açıklamalar Türkçedir. Başka anlam dilinde sözlüğe bırakılır.
                            Grammar = turkish ? w.Grammar ?? "" : (w.Grammar ?? "").Split('·')[0].Trim(), Meaning = turkish ? w.Meaning ?? "" : "", Example = w.Example ?? "", Notes = turkish ? w.Notes ?? "" : "" });
                var known = new HashSet<string>(words.Select(w => Text.Fold(Articles.Noun(w.Term, code))));
                var path = Path.Combine(data, "levels-" + code + ".tsv");
                if (File.Exists(path)) foreach (var line in File.ReadLines(path, Encoding.UTF8)) {
                    var p = line.Split('\t');
                    if (p.Length == 3 && Lang.Levels.Contains(p[0]) && !known.Contains(Text.Fold(Articles.Noun(p[1], code))))
                        words.Add(new Word { Lang = code, List = p[0], Term = p[1], Grammar = p[2] });
                }
                var order = Text.Culture.CompareInfo;
                var keys = words.ToDictionary(w => w, w => Articles.Noun(w.Term, code));
                words.Sort((a, b) => order.Compare(keys[a], keys[b], CompareOptions.IgnoreCase));
            }
            return bundled[key] = words;
        }

        [DataContract] sealed class Place { [DataMember(Name = "book")] public string Book; [DataMember(Name = "unit")] public int Unit; }
        readonly Dictionary<bool, Dictionary<string, string[]>> places = new Dictionary<bool, Dictionary<string, string[]>>();
        /// Kelimelerin ders kitabındaki yerleri. Dizin her dağıtımda bulunmaz.
        Dictionary<string, string[]> Places() {
            Dictionary<string, string[]> all; bool third = Settings("zh").IsHsk3;
            if (places.TryGetValue(third, out all)) return all;
            var path = Path.Combine(data, third ? "textbook-lessons-3.json" : "textbook-lessons.json"); all = new Dictionary<string, string[]>();
            if (File.Exists(path)) using (var f = File.OpenRead(path)) foreach (var p in Json.Read<Dictionary<string, Place[]>>(f)) all[p.Key] = p.Value.Select(x => x.Book + "." + x.Unit).ToArray();
            return places[third] = all;
        }
        /// Seviye aralığındaki üniteler, kitap sırasıyla.
        public List<string> Units(int from, int to) {
            return Places().Values.SelectMany(x => x).Distinct().Where(u => LangSettings.HskLevel(u) >= from && LangSettings.HskLevel(u) <= to)
                .OrderBy(u => u.Split('.')[0], StringComparer.Ordinal).ThenBy(u => int.Parse(u.Split('.')[1])).ToList();
        }
        public void SetHskRange(int from, int to) { Change("zh", x => { x.HskFrom = from; x.HskTo = to; if (x.HskUnits != null) x.HskUnits = x.HskUnits.Where(u => LangSettings.HskLevel(u) >= from && LangSettings.HskLevel(u) <= to).ToList(); }); }
        public void PickUnit(string unit, bool on) { Change("zh", x => { var u = (x.HskUnits ?? new List<string>()).Where(v => v != unit).ToList(); if (on) u.Add(unit); x.HskUnits = u; }); }
        /// Her sürümün aralığı ve üniteleri ayrı hatırlanır.
        public void SetHskVersion(bool third) {
            if (Settings("zh").IsHsk3 == third) return;
            Change("zh", x => {
                var saved = x.HskOther; x.HskOther = new HskChoice { From = x.HskFrom, To = x.HskTo, Units = x.HskUnits }; x.HskVersion = third ? "3.0" : null;
                x.HskFrom = Math.Max(1, Math.Min(x.HskMax, saved == null ? x.HskFrom : saved.From)); x.HskTo = Math.Max(x.HskFrom, Math.Min(x.HskMax, saved == null ? x.HskTo : saved.To)); x.HskUnits = saved == null ? null : saved.Units;
            });
        }

        /// Dilin bütün kelimeleri. Kullanıcının ekledikleri üstte, en yeni önce.
        public List<Word> Words(string code) {
            List<Word> all;
            if (shown.TryGetValue(code, out all)) return all;
            all = Enumerable.Reverse(State.Words).Where(w => w.Lang == code).ToList();
            var own = new HashSet<string>(all.Select(w => w.Term));
            all.AddRange(Bundled(code).Where(w => !own.Contains(w.Term)));
            if (code == "zh") {
                var where = Places(); var units = Settings(code).HskUnits ?? new List<string>();
                foreach (var w in all) { string[] at; w.Lessons = where.TryGetValue(w.Term, out at) ? at : null; w.Lesson = at == null ? null : at.FirstOrDefault(units.Contains) ?? at.FirstOrDefault(u => LangSettings.HskLevel(u) == w.Hsk) ?? at[0]; }
            }
            return shown[code] = all;
        }
        public Word Find(string code, string term) { return Words(code).FirstOrDefault(w => w.Term == term); }
        public Word Own(string code, string term) { return State.Words.FirstOrDefault(w => w.Lang == code && w.Term == term); }
        public bool IsBundled(string code, string term) { return Bundled(code).Any(w => w.Term == term); }
        public int Count(string code, string list) { return Words(code).Count(w => w.List == list); }

        /// Kelimeleri listeye taşır. Hazır kelimenin kopyası alınır, hazır liste bozulmaz.
        public int Move(string code, IEnumerable<string> terms, string list) {
            if (!Lists(code).Contains(list)) return 0;
            var wanted = new HashSet<string>(terms); int count = 0;
            foreach (var w in State.Words.Where(w => w.Lang == code && wanted.Contains(w.Term))) { wanted.Remove(w.Term); if (w.List != list) { w.List = list; count++; } }
            foreach (var w in Enumerable.Reverse(Bundled(code)).Where(w => wanted.Contains(w.Term) && w.List != list)) { State.Words.Add(w.Copy(list)); count++; }
            if (count > 0) Save();
            return count;
        }

        /// Kullanıcının kelimesini siler. Hazır kelime eski haline döner.
        public void Delete(string code, string term) {
            if (State.Words.RemoveAll(w => w.Lang == code && w.Term == term) == 0) return;
            Forget(code, term); Save();
        }

        /// Yeni kelime ekler. Aynı kelime varsa listesi değişir. Eklendiyse true döner.
        public bool Add(Word word) {
            var code = word.Lang;
            word.Term = (word.Term ?? "").Trim(); word.Meaning = (word.Meaning ?? "").Trim(); word.Example = (word.Example ?? "").Trim();
            if (Lang.Of(code) == null || word.Term.Length == 0 || word.Meaning.Length == 0) throw new UserError(Text.T("Dil, kelime ve anlam gerekli."));
            var list = string.IsNullOrWhiteSpace(word.List) ? Settings(code).Intake : word.List.Trim();
            if (!Lists(code).Contains(list)) { list = ValidName(list, code, null); Settings(code).Lists.Add(list); }
            if (!State.Langs.Contains(code)) State.Langs.Add(code);
            var old = Existing(word); bool added = old == null || Own(code, old.Term) == null;
            var copy = (old ?? word).Copy(list);
            if (old == null || copy.Meaning.Length == 0) { copy.Meaning = word.Meaning; if (word.Example.Length > 0) copy.Example = word.Example; }
            State.Words.RemoveAll(w => w.Lang == code && w.Term == copy.Term);
            State.Words.Add(copy); Save();
            return added;
        }
        /// "der See" ile "die See" ayrı kelimedir, artikelsiz "See" ikisine de uyar.
        Word Existing(Word word) {
            var code = word.Lang; var noun = Text.Fold(Articles.Noun(word.Term, code)); var gender = Articles.Gender(word.Term, code);
            var same = Words(code).Where(w => {
                if (Text.Fold(Articles.Noun(w.Term, code)) != noun) return false;
                var g = Articles.Gender(w.Term, code);
                if (g == gender) return true;
                if (g != null && gender != null) return false;
                // Almancada isim büyük harfle başlar: "essen" fiildir, "das Essen" isimdir.
                return code != "de" || char.IsUpper(Articles.Noun(w.Term, code).FirstOrDefault()) == char.IsUpper(Articles.Noun(word.Term, code).FirstOrDefault());
            }).ToList();
            // "essen" ile "das Essen" karışmasın: önce aynı yazım, sonra aynı harf büyüklüğü aranır.
            var plain = Articles.Noun(word.Term, code);
            return same.FirstOrDefault(w => w.Term == word.Term) ?? same.FirstOrDefault(w => Articles.Noun(w.Term, code) == plain) ?? same.FirstOrDefault();
        }
        public void SetMeaning(Word word, string meaning) {
            var own = Own(word.Lang, word.Term);
            if (own != null) own.Meaning = meaning; else State.Words.Add(word.Copy(word.List ?? Settings(word.Lang).Intake, meaning));
            Save();
        }

        // Önemli ve bilinen

        public string Mark(string code, string term) { string m; return State.Marks.TryGetValue(code + "|" + term, out m) ? m : null; }
        public void Toggle(string code, string term, string mark) {
            var key = code + "|" + term;
            if (Mark(code, term) == mark) State.Marks.Remove(key); else State.Marks[key] = mark;
            Save();
        }

        // Günün kartı

        /// Kartlara giren kelimeler. Bilinenler çıkar.
        public List<Word> Pool(string code) {
            var s = Settings(code); var p = s.Picked;
            return Words(code).Where(w => Mark(code, w.Term) != "known" && (code != "zh" || w.List != null ? p.Count == 0 || p.Contains(w.List)
                : (p.Count == 0 || p.Contains(LangSettings.Hsk)) && (s.HskUnits != null && s.HskUnits.Count > 0 ? w.Lessons != null && w.Lessons.Any(s.HskUnits.Contains) : w.Hsk >= s.HskFrom && w.Hsk <= s.HskTo))).ToList();
        }
        ulong Rank(string code, string term) {
            ulong h = 14695981039346656037UL;
            foreach (var b in Encoding.UTF8.GetBytes(State.Seed + code + term)) h = unchecked((h ^ b) * 1099511628211UL);
            h ^= h >> 32; return unchecked(h * 0x9E3779B97F4A7C15UL);
        }
        int Today { get { return (int)(now().Date - new DateTime(2000, 1, 1)).TotalDays; } }

        /// Karışık ama sabit sıra. Liste değişse de kart yerini kaybetmez. Önemliler beşte bir sıklıkla araya girer.
        public Word Card(string code) {
            var pool = Pool(code);
            Position p; State.Cards.TryGetValue(code, out p);
            if (pool.Count == 0) return null;
            if (p != null && pool.Any(w => w.Term == p.Term)) {
                if (!State.Daily || p.Day >= Today) return pool.First(w => w.Term == p.Term);
                return Advance(code, pool, p.Term);
            }
            return Advance(code, pool, p == null ? null : p.Term);
        }
        public void Next(string code) { var pool = Pool(code); var c = Card(code); if (pool.Count > 0) { Advance(code, pool, c == null ? null : c.Term); Notify(); } }
        public void NextAll() { foreach (var c in State.Langs.ToList()) { var pool = Pool(c); if (pool.Count > 0) { var card = Card(c); Advance(c, pool, card == null ? null : card.Term); } } Notify(); }

        Word Advance(string code, List<Word> pool, string after) {
            var order = pool.OrderBy(w => Rank(code, w.Term)).ToList();
            Position old; int turn = State.Cards.TryGetValue(code + "#", out old) ? old.Day : 0;
            var important = order.Where(w => Mark(code, w.Term) == "important" && w.Term != after).ToList();
            bool waits = false;   // önemli kelime az önce göründüyse sırası bir sonraki karta kalır
            Word next = null;
            string normal = old == null ? after : old.Term;   // önemli araya girince asıl sıra kaldığı yerden sürer
            if (important.Count > 0 && order.Count > 1 && turn % 5 == 4) next = important[turn / 5 % important.Count];
            else {
                waits = turn % 5 == 4 && order.Count > 1 && order.Any(w => w.Term == after && Mark(code, w.Term) == "important");
                ulong last = normal == null ? 0 : Rank(code, normal);
                next = normal == null ? order[0] : order.FirstOrDefault(w => Rank(code, w.Term) > last) ?? order[0];
                if (next.Term == after && order.Count > 1) next = order[(order.IndexOf(next) + 1) % order.Count];
                normal = next.Term;
            }
            State.Cards[code] = new Position { Day = Today, Term = next.Term };
            State.Cards[code + "#"] = new Position { Day = waits ? turn : turn + 1, Term = normal };
            Save(false);   // çizim sırasında çağrılır, pencereyi yeniden uyandırmaz
            return next;
        }

        // Tekrar

        public int Due(string code) { return State.Reviews.Count(r => r.Key.StartsWith(code + "|", StringComparison.Ordinal) && r.Value.Due <= now().ToUniversalTime()); }
        public Word NextReview(string code) {
            var t = now().ToUniversalTime(); var prefix = code + "|";
            foreach (var r in State.Reviews.Where(r => r.Key.StartsWith(prefix, StringComparison.Ordinal) && r.Value.Due <= t).OrderBy(r => r.Value.Due).ThenBy(r => r.Key, StringComparer.Ordinal)) {
                var w = Find(code, r.Key.Substring(prefix.Length)); if (w != null) return w;
            }
            var card = Card(code);
            if (card != null && !State.Reviews.ContainsKey(prefix + card.Term)) return card;
            return Pool(code).Where(w => !State.Reviews.ContainsKey(prefix + w.Term)).OrderBy(w => Rank(code, w.Term)).FirstOrDefault();
        }
        public void Grade(Word w, bool remembered) {
            var key = w.Lang + "|" + w.Term; Review r;
            if (!State.Reviews.TryGetValue(key, out r)) r = new Review();
            int days = remembered ? Math.Min(90, Math.Max(1, r.Interval * 2)) : 0; var t = now().ToUniversalTime();
            State.Reviews[key] = new Review { Due = days == 0 ? t.AddMinutes(10) : t.AddDays(days), Interval = days, Attempts = r.Attempts + 1 };
            Save();
        }

        // Sözlükten anlam

        string MeaningKey(string code, string term) { return code + "|" + MeaningCode(code) + "|" + term; }
        /// meanings-<dil>.tsv dosyasındaki sütunlar, bkz. mac/Tools/make-meanings.py
        static readonly string[] meaningColumns = { "tr", "en", "fr", "de", "es", "it", "zh", "arz", "la" };
        /// Bu dillerin Vikisözlük sürümü bütünüyle tarandı. Burada yoksa internette de yoktur.
        static readonly string[] complete = { "tr", "en", "fr" };
        readonly Dictionary<string, Dictionary<string, string>> ready = new Dictionary<string, Dictionary<string, string>>();
        /// Denetimler internet yolunu sınarken kapatır.
        public bool UsesBundledMeanings = true;
        /// Hazır listelerdeki kelimelerin uygulamayla gelen anlamı. Yoksa boş döner.
        public string BundledMeaning(string code, string term, string language) {
            int column = Array.IndexOf(meaningColumns, language == "ar" ? "arz" : language); string line; if (!UsesBundledMeanings || column < 0) return "";
            Dictionary<string, string> lines;
            lock (ready) if (!ready.TryGetValue(code, out lines)) {
                lines = ready[code] = new Dictionary<string, string>(); var path = Path.Combine(data, "meanings-" + code + ".tsv");
                if (File.Exists(path)) foreach (var l in File.ReadLines(path, Encoding.UTF8)) { int tab = l.IndexOf('\t'); if (tab > 0) lines[l.Substring(0, tab)] = l.Substring(tab + 1); }
            }
            if (!lines.TryGetValue(term ?? "", out line)) return "";
            var cells = line.Split('\t'); return column < cells.Length ? cells[column] : "";
        }
        /// Anlam dilindeki karşılık: önce uygulamayla gelen, sonra internetten alınıp saklanan.
        string Exact(Word w) {
            var found = BundledMeaning(w.Lang, w.Term, MeaningCode(w.Lang)); if (found.Length > 0) return found;
            lock (meanings) return meanings.TryGetValue(MeaningKey(w.Lang, w.Term), out found) ? found : "";
        }
        public string Meaning(Word w) {
            if (w.Lang == "zh") {
                // Katalogda yalnız İngilizcesi vardır. Kullanıcının kendi yazdığı anlam değişmez.
                bool mine = State.Words.Contains(w) && !string.IsNullOrEmpty(w.Meaning) && !Bundled("zh").Any(b => b.Term == w.Term && b.Meaning == w.Meaning);
                var found = mine ? "" : BundledMeaning("zh", w.Term, MeaningCode("zh")); return found.Length > 0 ? found : w.Meaning ?? "";
            }
            if (!string.IsNullOrEmpty(w.Meaning)) return w.Meaning;
            // Anlam dilinde karşılık yoksa İngilizcesi gösterilir.
            var exact = Exact(w); return exact.Length > 0 ? exact : BundledMeaning(w.Lang, w.Term, "en");
        }
        /// ready, off, missing veya loading
        public string MeaningState(Word w) {
            if (Meaning(w).Length > 0) return "ready";
            if (!Settings(w.Lang).Dictionary) return "off";
            lock (meanings) return missing.Contains(MeaningKey(w.Lang, w.Term)) ? "missing" : "loading";
        }
        /// Sözlüğe sorulması gerekiyorsa anahtarı verir. Pencere iş parçacığında çağrılır.
        public string Question(Word w) { 
            if (w.Lang == "zh" || !string.IsNullOrEmpty(w.Meaning) || !Settings(w.Lang).Dictionary || Exact(w).Length > 0) return null;
            if (complete.Contains(MeaningCode(w.Lang)) && BundledMeaning(w.Lang, w.Term, "en").Length > 0) return null;
            var key = MeaningKey(w.Lang, w.Term); lock (meanings) return missing.Contains(key) ? null : key;
        }
        /// Cevabı saklar. Boş cevap "bulunamadı" sayılır ve bir daha sorulmaz.
        public void Remember(string key, string found) {
            lock (meanings) {
                if (string.IsNullOrEmpty(found)) { missing.Add(key); return; }
                meanings[key] = Short(found);
                try { Json.Save(MeaningFile, Json.Write(meanings)); } catch (IOException) { } catch (UnauthorizedAccessException) { }
            }
        }
        public static string Short(string text) { return text.Length > 160 ? text.Substring(0, 157) + "…" : text; }
        /// Bağlantı hatası yukarı bildirilir, kelime yeniden sorulabilir kalır.
        public void FindMeaning(Word w) {
            var key = Question(w);
            if (Lookup != null && key != null) Remember(key, Lookup(Articles.Noun(w.Term, w.Lang), w.Lang, MeaningCode(w.Lang)));
        }

        // Yedek: Mac sürümüyle aynı CSV

        static readonly string[] columns = { "deck", "level", "term", "pinyin", "grammar", "meaning", "example", "notes" };
        public string ExportCsv() {
            var b = new StringBuilder(string.Join(",", columns)).Append("\r\n");
            foreach (var w in State.Words) {
                var fields = new[] { Lang.Of(w.Lang).Key, w.Lang == "zh" ? Math.Max(1, Math.Min(6, w.Hsk)).ToString(CultureInfo.InvariantCulture) : w.List, w.Term, w.Pinyin, w.Grammar, w.Meaning, w.Example, w.Notes };
                b.Append(string.Join(",", fields.Select(f => "\"" + (f ?? "").Replace("\"", "\"\"") + "\""))).Append("\r\n");
            }
            return b.ToString();
        }
        /// Bir satır bile bozuksa hiçbir şey eklenmez.
        public int ImportCsv(string text) {
            var rows = Csv.Parse(text.TrimStart('\uFEFF'));
            if (rows.Count == 0 || !rows[0].SequenceEqual(columns)) throw new UserError(Text.T("CSV başlıkları: %@", string.Join(",", columns)));
            var ready = new List<Word>(); var lists = new List<KeyValuePair<string, string>>(); var seen = new HashSet<string>();
            foreach (var r in rows.Skip(1).Where(r => r.Any(f => f.Length > 0))) {
                var lang = r.Count == columns.Length ? Lang.Of(r[0]) : null;
                if (lang == null) throw new UserError(Text.T("CSV kaydında sekiz sütun ve geçerli bir dil olmalı."));
                var w = new Word { Lang = lang.Code, Term = r[2].Trim(), Pinyin = r[3].Trim(), Grammar = r[4], Meaning = r[5].Trim(), Example = r[6], Notes = r[7] };
                if (lang.IsChinese) {
                    int hsk; if (!int.TryParse(r[1], out hsk) || hsk < 1 || hsk > 6 || w.Pinyin.Length == 0) throw new UserError(Text.T("Yeni Çince kelimede Pinyin ve 1–6 arası seviye gerekir."));
                    w.Hsk = hsk; w.List = Settings(w.Lang).Lists[0];
                } else w.List = r[1].Trim().Length == 0 ? Settings(w.Lang).Intake : r[1].Trim();
                var ready0 = Find(w.Lang, w.Term);
                if (w.Term.Length == 0 || w.Meaning.Length == 0 && !IsBundled(w.Lang, w.Term)) throw new UserError(Text.T("Kelime ve anlam zorunlu."));
                if (w.List == LangSettings.Everything || w.List.Length > 60) throw new UserError(Text.T("Geçersiz liste adı: %@", w.List));
                // Mac yedeğinde hazır kelimeler de vardır; değişmemiş olanlar atlanır.
                if (Own(w.Lang, w.Term) != null || !seen.Add(w.Lang + "|" + w.Term) || ready0 != null && (lang.IsChinese || ready0.List == w.List)) continue;
                if (!Lists(w.Lang).Contains(w.List)) lists.Add(new KeyValuePair<string, string>(w.Lang, w.List));
                ready.Add(w);
            }
            foreach (var l in lists.Distinct()) Settings(l.Key).Lists.Add(l.Value);
            State.Words.AddRange(ready);
            foreach (var c in ready.Select(w => w.Lang).Distinct()) if (!State.Langs.Contains(c)) State.Langs.Add(c);
            if (ready.Count > 0) Save();
            return ready.Count;
        }
    }

    public static class Csv {
        public static List<List<string>> Parse(string text) {
            var rows = new List<List<string>>(); var row = new List<string>(); var field = new StringBuilder(); bool quoted = false, any = false;
            for (int i = 0; i < text.Length; i++) {
                char c = text[i];
                if (quoted) {
                    if (c != '"') field.Append(c); else if (i + 1 < text.Length && text[i + 1] == '"') { field.Append('"'); i++; } else quoted = false;
                } else if (c == '"' && field.Length == 0) { quoted = true; any = true; }
                else if (c == ',') { row.Add(field.ToString()); field.Clear(); any = true; }
                else if (c == '\n' || c == '\r') {
                    if (c == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                    row.Add(field.ToString()); field.Clear(); rows.Add(row); row = new List<string>(); any = false;
                } else { field.Append(c); any = true; }
            }
            if (quoted) throw new UserError(Text.T("CSV kaydı %lld kapanmamış tırnak içeriyor.", rows.Count + 1));
            if (any) { row.Add(field.ToString()); rows.Add(row); }
            return rows;
        }
    }
}
