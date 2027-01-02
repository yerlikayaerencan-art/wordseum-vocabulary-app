#if CHECKS
using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;

namespace DillerCemberi {
    static class Checks {
        static int failed;
        static void Is(bool ok, string name) { if (!ok) { failed++; Console.WriteLine("HATA  " + name); } }
        static bool Throws(Action a) { try { a(); return false; } catch (UserError) { return true; } }

        [STAThread] static int Main(string[] args) {
            Console.OutputEncoding = Encoding.UTF8;
            var data = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Veri");
            var dir = Path.Combine(Path.GetTempPath(), "dc-" + Guid.NewGuid().ToString("N"));
            if (args.Length > 1 && args[0] == "ekran") return Pictures.Draw(args[1], args.Contains("koyu"), Text.Interface.Select(l => l.Key).FirstOrDefault(args.Skip(2).Contains) ?? "tr");
            try {
                Text.Load(data, "tr", "tr");
                Run("listeler", () => Lists(dir + "a", data)); Run("kartlar", () => Cards(dir + "b", data));
                Run("yedek", () => Backup(dir + "c", data)); Run("güncelleme ve Excel", () => Upgrade(dir + "g", data)); Run("okuma", () => Reading(dir + "d", data)); Run("sözlük", () => Dictionary(dir + "e", data, args));
            } finally { foreach (var d in Directory.GetDirectories(Path.GetTempPath(), Path.GetFileName(dir) + "*")) Directory.Delete(d, true); }
            Console.WriteLine(failed == 0 ? "SONUC: hepsi gecti" : "SONUC: " + failed + " hata");
            return failed == 0 ? 0 : 1;
        }
        static void Run(string name, Action a) {
            int before = failed; var clock = System.Diagnostics.Stopwatch.StartNew();
            try { a(); } catch (Exception e) { failed++; Console.WriteLine("HATA  " + name + ": " + e); }
            if (failed == before) Console.WriteLine("GECTI " + name + " " + clock.ElapsedMilliseconds + " ms");
        }

        static void Lists(string dir, string data) {
            var s = new Store(dir, data);
            Is(Lang.All.Length == 9, "dokuz dil");
            foreach (var l in Lang.All) {
                var all = s.Words(l.Code); Is(all.Select(w => w.Term).Distinct().Count() == all.Count, l.Key + " tekrarsız");
                if (!l.IsChinese) Console.WriteLine("      " + l.Key + ": " + string.Join(" ", Lang.Levels.Select(v => s.Count(l.Code, v))));
            }
            Is(s.Words("zh").Count > 4900, "HSK kelimeleri"); Is(s.Count("la", "A1") == 0 && s.Count("tr", "A1") == 0, "Latince ve Türkçe boş");
            Is(s.Count("en", "A1") > 900 && s.Count("de", "C1") > 500, "seviyeler dolu");
            s.CreateList("de", " Seyahat "); Is(Throws(() => s.CreateList("de", "seyahat")) && Throws(() => s.CreateList("de", "")) && Throws(() => s.CreateList("de", "a1")), "liste adı denetimi");
            var chosen = s.Words("de").Where(w => w.List == "A1").Take(40).Select(w => w.Term).ToList(); int a1 = s.Count("de", "A1"), total = s.Words("de").Count, c1 = s.Count("de", "C1");
            Is(s.Move("de", chosen, "Yok") == 0 && s.Move("de", chosen, "Seyahat") == 40 && s.Move("de", chosen, "Seyahat") == 0, "toplu taşıma");
            Is(s.Count("de", "A1") == a1 - 40 && s.Count("de", "Seyahat") == 40 && s.Words("de").Count == total, "taşıma sayıları");
            Is(s.Words("de").Take(40).Select(w => w.Term).SequenceEqual(chosen), "taşınanlar sıralı");
            s = new Store(dir, data); Is(s.Problem == null && s.Count("de", "Seyahat") == 40, "yeniden açılış");
            s.RenameList("de", "Seyahat", "Gezi"); Is(s.Count("de", "Gezi") == 40, "ad değiştirme");
            s.Change("de", x => { x.Intake = "Gezi"; x.Shown = "Gezi"; });
            Is(s.Move("de", chosen, "C1") == 40 && s.Count("de", "C1") == c1 + 40, "seviyeye taşıma");
            foreach (var t in chosen) s.Delete("de", t); Is(s.Count("de", "A1") == a1 && s.Count("de", "C1") == c1, "hazır haline dönüş");
            s.SetShown("de", new[] { "A1", "B2" }); Is(s.ShownLists("de").SetEquals(new[] { "A1", "B2" }) && s.Pool("de").Count == s.Count("de", "A1") + s.Count("de", "B2"), "iki seviye aynı anda");
            s.Show("de", "A1", false); s.Show("de", "B2", false); Is(s.ShownLists("de").SetEquals(new[] { "B2" }), "son liste kapanmaz");
            s = new Store(dir, data); Is(s.ShownLists("de").SetEquals(new[] { "B2" }), "seçim saklanır"); s.SetShown("de", s.Selectable("de")); Is(s.Settings("de").Shown == "*", "bütün listeler");
            s.SetShown("de", new[] { "A1", "Gezi" }); s.RenameList("de", "Gezi", "Yolculuk"); Is(s.ShownLists("de").SetEquals(new[] { "A1", "Yolculuk" }), "ad değişince seçim kalır"); s.RenameList("de", "Yolculuk", "Gezi"); s.SetShown("de", new[] { "Gezi" });
            s.Move("de", chosen, "Gezi"); s.DeleteList("de", "Gezi", null);
            Is(s.Count("de", "A1") == a1 && s.Settings("de").Shown == "*" && s.Settings("de").Intake == LangSettings.Mine, "liste silme");
            s.DeleteList("de", LangSettings.Mine, null); Is(s.Settings("de").Lists.Count == 1, "en az bir liste kalır");
            Is(s.Add(new Word { Lang = "la", Term = "amor", Meaning = "aşk", List = "Şiir" }) && s.State.Langs.Contains("la") && s.Count("la", "Şiir") == 1, "yeni listeye ekleme");
            Is(!s.Add(new Word { Lang = "la", Term = "Amor", Meaning = "sevgi" }) && s.Words("la").Count == 1 && s.Words("la")[0].Meaning == "aşk", "aynı kelime iki kez girmez");
            s.Add(new Word { Lang = "de", Term = "der Zzee", Meaning = "göl" }); s.Add(new Word { Lang = "de", Term = "die Zzee", Meaning = "deniz" });
            Is(s.Find("de", "der Zzee") != null && s.Find("de", "die Zzee") != null, "der See / die See");
            s.Add(new Word { Lang = "de", Term = "essen", Meaning = "yemek" }); s.Add(new Word { Lang = "de", Term = "das Essen", Meaning = "yemek" });
            Is(s.Own("de", "essen") != null && s.Own("de", "das Essen") != null, "essen / das Essen");
            s.Add(new Word { Lang = "de", Term = "qqen", Meaning = "x" }); s.Add(new Word { Lang = "de", Term = "das Qqen", Meaning = "y" });
            Is(s.Own("de", "qqen") != null && s.Own("de", "das Qqen") != null, "listede olmayan fiil ve isim");
            foreach (var c in s.State.Langs.ToList()) s.RemoveLang(c); Is(s.State.Langs.Count == 1, "son dil kalır");
            // Bozuk arşivin üstüne yazılmaz.
            var file = Path.Combine(dir, "Diller-Cemberi.json"); File.WriteAllText(file, "{bozuk");
            var saved = Path.Combine(dir, "Diller-Cemberi-Yedekler"); int words = s.State.Words.Count;
            s = new Store(dir, data); Is(s.Problem != null && s.State.Words.Count == words, "bozuk arşivde son yedek açılır"); Is(Directory.GetFiles(saved, "bozuk-*.json").Any(f => File.ReadAllText(f) == "{bozuk"), "bozuk arşiv saklanır");
            s.AddLang("it"); s = new Store(dir, data); Is(s.Problem == null && s.State.Words.Count == words && s.State.Langs.Contains("it"), "kurtarılan arşiv yazılır");
            File.WriteAllText(file, "{\"Version\":2}"); s = new Store(dir, data); Is(s.Problem != null, "yeni arşiv sürümü bildirilir"); s.AddLang("es"); Is(File.ReadAllText(file) == "{\"Version\":2}", "yeni arşiv sürümü korunur");
            Directory.Delete(saved, true); File.WriteAllText(file, "{bozuk"); s = new Store(dir, data); s.AddLang("es"); Is(s.Problem != null && File.ReadAllText(file) == "{bozuk", "yedek yoksa bozuk arşive dokunulmaz");
        }

        static void Cards(string dir, string data) {
            var day = new DateTime(2026, 12, 30, 9, 0, 0); var s = new Store(dir, data, () => day);
            s.CreateList("de", "Küçük"); foreach (var t in "eins zwei drei vier fünf".Split(' ')) s.Add(new Word { Lang = "de", Term = t, Meaning = "x", List = "Küçük" });
            s.Change("de", x => x.Shown = "Küçük"); s.ChangeState(x => x.Langs = new List<string> { "de", "zh", "en" });
            var seen = new List<string>();
            for (int i = 0; i < 5; i++) { var c = s.Card("de").Term; Is(s.Card("de").Term == c, "gün içinde kart sabit"); seen.Add(c); day = day.AddDays(1); }
            Is(seen.Distinct().Count() == 5, "beş günde beş kelime"); Is(s.Card("de").Term == seen[0], "tur başa döner");
            var now = s.Card("de").Term; s = new Store(dir, data, () => day); Is(s.Card("de").Term == now, "yeniden açılışta aynı kart");
            s.Next("de"); Is(s.Card("de").Term != now, "sıradaki"); now = s.Card("de").Term; s.Toggle("de", now, "known"); Is(s.Card("de").Term != now && s.Pool("de").Count == 4, "bilinen çıkar");
            s.Toggle("de", now, "known"); Is(s.Pool("de").Count == 5, "bilinenden çıkarma");
            s.Toggle("de", "drei", "important"); var hits = 0; string last = null;
            for (int i = 0; i < 50; i++) { s.Next("de"); var c = s.Card("de").Term; if (c == "drei") hits++; Is(c != last, "aynı kart art arda gelmez"); last = c; }
            Is(hits >= 10, "önemli daha sık gelir (" + hits + ")");
            s.ChangeState(x => x.Daily = false); now = s.Card("de").Term; day = day.AddDays(9); Is(s.Card("de").Term == now, "günlük kapalıyken durur");
            s.Change("zh", x => { x.HskFrom = 2; x.HskTo = 3; }); Is(s.Card("zh").Hsk >= 2 && s.Pool("zh").All(w => w.Hsk == 2 || w.Hsk == 3), "HSK aralığı");
            if (File.Exists(Path.Combine(data, "textbook-lessons.json"))) {
            Is(s.Units(4, 4).First() == "4A.1" && s.Units(1, 1).Count == 15, "HSK 2.0 üniteleri"); s.PickUnit("3.4", true); s.PickUnit("2.1", true);
            Is(s.Pool("zh").Count > 0 && s.Pool("zh").All(w => w.Lesson == "3.4" || w.Lesson == "2.1") && Parts.Level(s.Card("zh")).Contains("Ünite"), "ünite seçimi");
            var only2 = s.Bundled("zh").Select(w => w.Term).ToList(); s.SetHskVersion(true); Is(s.Words("zh").Count > 10000 && s.Settings("zh").HskFrom == 2 && s.Settings("zh").HskUnits == null, "HSK 3.0");
            var missing3 = only2.First(t => !s.IsBundled("zh", t)); s.Toggle("zh", missing3, "important"); Is(s.Marked("zh", "important").Any(w => w.Term == missing3), "öteki sürümün yıldızlısı"); s.Toggle("zh", missing3, "important");
            s.SetHskRange(1, 7); s.PickUnit("4B.11", true); Is(s.Pool("zh").Count > 0 && s.Pool("zh").All(w => w.Lesson == "4B.11"), "3.0 ünitesi");
            s.SetHskRange(7, 7); Is(s.Settings("zh").HskUnits.Count == 0 && s.Pool("zh").All(w => w.Hsk == 7) && Parts.Level(s.Card("zh")) == "HSK 7–9", "7–9");
            var again = new Store(s.Folder, data, () => day); Is(again.Settings("zh").IsHsk3 && again.Settings("zh").HskFrom == 7, "sürüm saklanır");
            s.SetHskVersion(false); Is(s.Settings("zh").HskFrom == 2 && s.Settings("zh").HskUnits.Count == 2, "2.0 seçimi geri gelir"); s.Change("zh", x => x.HskUnits = null);
            } else {
                s.SetHskVersion(true); Is(s.Words("zh").Count > 10000 && s.Units(1, 7).Count == 0 && s.Settings("zh").HskFrom == 2, "HSK 3.0, ünite dizini yok");
                s.SetHskRange(7, 7); Is(s.Pool("zh").Count > 0 && s.Pool("zh").All(w => w.Hsk == 7) && Parts.Level(s.Card("zh")) == "HSK 7–9", "7–9"); s.SetHskVersion(false); Is(s.Settings("zh").HskFrom == 2, "2.0 seçimi geri gelir");
            }
            var gloss = s.Settings("en").Meaning; s.Change("en", x => x.Meaning = "tr"); Is(s.Words("en").First(w => w.Term == "invidious").Meaning.Length > 0, "Türkçe açıklama");
            s.Change("en", x => x.Meaning = "fr"); Is(s.Words("en").First(w => w.Term == "invidious").Meaning == "", "Türkçe açıklama başka dilde görünmez"); s.Change("en", x => x.Meaning = gloss);
            foreach (var t in "eins zwei drei vier fünf".Split(' ')) if (s.Mark("de", t) != "known") s.Toggle("de", t, "known");
            Is(s.Card("de") == null, "boş havuz"); s.NextAll();
            var r = s.NextReview("en"); s.Grade(r, true); Is(s.NextReview("en").Term != r.Term && s.Due("en") == 0, "tekrar ertelenir");
            day = day.AddDays(1).AddMinutes(1); Is(s.NextReview("en").Term == r.Term && s.Due("en") == 1, "ertesi gün döner"); s.Grade(r, true); Is(s.State.Reviews["en|" + r.Term].Interval == 2, "aralık büyür");
            s.Grade(r, false); day = day.AddMinutes(11); Is(s.NextReview("en").Term == r.Term, "hatırlanmayan on dakikada döner");
            var clock = System.Diagnostics.Stopwatch.StartNew(); for (int i = 0; i < 20; i++) s.Next("en"); Console.WriteLine("      siradaki kart " + clock.ElapsedMilliseconds / 20 + " ms");
        }

        static void Backup(string dir, string data) {
            var s = new Store(dir, data); s.CreateList("fr", "Kitap"); var moved = s.Words("fr").Where(w => w.List == "B1").Take(20).Select(w => w.Term).ToList(); s.Move("fr", moved, "Kitap");
            s.Add(new Word { Lang = "arz", Term = "بيت", Meaning = "ev, \"yuva\"", Example = "satır\nikinci" });
            var csv = s.ExportCsv(); var t = new Store(dir + "2", data); Is(t.ImportCsv("\uFEFF" + csv) == 21, "yedekten dönüş"); Is(t.Count("fr", "Kitap") == 20 && t.Find("arz", "بيت").Meaning == "ev, \"yuva\"", "alanlar korunur");
            Is(t.ImportCsv(csv) == 0, "ikinci alım boş"); int count = t.State.Words.Count;
            Is(Throws(() => t.ImportCsv("a,b")) && Throws(() => t.ImportCsv(csv + "\"Klingonca\",\"A1\",\"x\",\"\",\"\",\"y\",\"\",\"\"\r\n")) && Throws(() => t.ImportCsv(csv + "\"açık")) && t.State.Words.Count == count, "bozuk dosya hiçbir şey eklemez");
        }

        /// Eski sürümün listeleri, işaretleri ve kelimeleri dokuz dilde de kalır.
        static void Upgrade(string dir, string data) {
            var day = new DateTime(2027, 1, 2, 9, 0, 0); var s = new Store(dir, data, () => day);
            foreach (var l in Lang.All) { s.CreateList(l.Code, "Gezi"); s.Add(new Word { Lang = l.Code, Term = l.IsChinese ? "测试旅" : "Zzword", Pinyin = l.IsChinese ? "cè" : "", Meaning = "a<b & \"c\"", Notes = "satır\nikinci", List = "Gezi" }); s.State.Marks[l.Code + "|eskikelime"] = "important"; }
            s.ChangeState(x => x.Daily = false); var file = Path.Combine(dir, "Diller-Cemberi.json");
            // 3.5 arşivi: sürüm alanı yok, bir liste adı da ayarlardan düşmüş.
            var old = File.ReadAllText(file).Replace("\"App\":\"" + Store.AppVersion + "\",", "").Replace("\"Kelimelerim\",\"Gezi\"", "\"Kelimelerim\""); File.WriteAllText(file, old); Is(!old.Contains("\"App\""), "eski arşiv");
            s = new Store(dir, data, () => day); var copy = Path.Combine(dir, "Diller-Cemberi-Yedekler", "surum-oncesi-" + Store.AppVersion + ".json");
            Is(s.Problem == null && File.ReadAllText(copy) == old, "güncelleme öncesi kopya");
            foreach (var l in Lang.All) Is(s.Settings(l.Code).Lists.Contains("Gezi") && s.Count(l.Code, "Gezi") == 1 && s.Marked(l.Code, "important").Any(w => w.Term == "eskikelime"), l.Key + " listeleri güncellemede kalır");
            for (int i = 0; i < 20; i++) { day = day.AddDays(1); s.ChangeState(x => x.Daily = !x.Daily); } Is(File.Exists(copy) && File.ReadAllText(copy) == old, "kopya silinmez");

            var bytes = Excel.Everything(s); using (var zip = new System.IO.Compression.ZipArchive(new MemoryStream(bytes))) {
                var sheets = zip.Entries.Where(x => x.FullName.StartsWith("xl/worksheets/")).ToList(); Is(sheets.Count == 9, "her dil ayrı sayfada");
                System.Xml.Linq.XNamespace n = "http://schemas.openxmlformats.org/spreadsheetml/2006/main";
                foreach (var x in zip.Entries) using (var f = x.Open()) { var d = System.Xml.Linq.XDocument.Load(f); if (!sheets.Contains(x)) continue;
                    var cells = d.Descendants(n + "t").Select(t => t.Value).ToList(); Is(cells.Contains("a<b & \"c\"") && cells.Contains("satır\nikinci") && cells.Contains("Gezi") && cells.Contains("eskikelime"), x.FullName + " içeriği"); }
            }
            var names = Excel.Names(new[] { "a/b", "A b", new string('x', 40), new string('x', 40), "" }); Is(names.Distinct().Count() == 5 && names.All(x => x.Length > 0 && x.Length <= 31), "sayfa adları");
        }

        static void Reading(string dir, string data) {
            var s = new Store(dir, data); foreach (var l in Lang.All) { s.AddLang(l.Code); s.Change(l.Code, x => x.Meaning = "tr"); }
            Action<string, string, string, string> read = (text, lang, term, meaning) => {
                var d = Reader.Read(text, s); Is(d.Lang == lang && d.Term == term && d.Meaning == meaning, "okuma: " + text.Replace("\n", " / ") + " → " + d.Lang + ", " + d.Term + ", " + d.Meaning);
            };
            read("odeur\nkoku\nIl y avait une odeur étrange dans toute la maison.", "fr", "odeur", "koku");
            read("Tisch\nmasa\nDas ist ein Tisch und kein Stuhl, mein Freund.", "de", "Tisch", "masa");
            read("thought\ndüşünce\nShe was lost in thought for a long time.", "en", "thought", "düşünce");
            read("ventana\npencere\nPor favor, cierra la ventana porque hace frío.", "es", "ventana", "pencere");
            read("finestra\npencere\nLa finestra della cucina è sempre aperta.", "it", "finestra", "pencere");
            read("学习 xuéxí\nöğrenmek\n我每天都在学习中文。", "zh", "学习", "öğrenmek");
            read("بيت\nev\nانا رايح البيت دلوقتي يا صاحبي", "arz", "بيت", "ev");
            read("amor\naşk, sevgi ve tutku duygusu\nOmnia vincit amor et nos cedamus amori.", "la", "amor", "aşk, sevgi ve tutku duygusu");
            var draft = Reader.Read("Katze\nkedi\nDie Katze schläft auf dem Sofa und träumt.", s); Is(draft.Gender == "dişil" && draft.Title == "die Katze", "artikel cümleden: " + draft.Title);
            Is(Articles.Title("albero", "eril", "it") == "l’albero" && Articles.Title("studente", "eril", "it") == "lo studente" && Articles.Title("agua", "dişil", "es") == "el agua" && Articles.Title("homme", "eril", "fr") == "l’homme" && Articles.Title("haricot", "eril", "fr") == "le haricot", "artikel kuralları");
            Is(Reader.Read("", s).Term == "" && Reader.Read("12:45 %50\nhttps://a.b/c", s).Term == "", "boş yazı");
        }

        static void Dictionary(string dir, string data, string[] args) {
            var wiki = new Wiki(data);
            Is(wiki.Parse("<h2>Türkçe</h2><ol><li>yok</li></ol><h2 id=x>Almanca</h2><p>x<ol><li>[1] <b>masa</b> <ul><li>örnek</li></ul></li><li>sofra&nbsp;takımı <span style=\"display: none\">gizli</span>.</li></ol><h2>İngilizce</h2><ol><li>yok</li></ol>", "de", "tr").SequenceEqual(new[] { "[1] masa", "sofra takımı." }), "madde ayırma");
            Is(wiki.Parse("<h2>Sehnsucht (<a>Deutsch</a>)</h2><p>Bedeutungen:</p><dl><dd>[1] inniges Verlangen</dd></dl><p>Herkunft:</p><dl><dd>[1] yok</dd></dl>", "de", "de").SequenceEqual(new[] { "inniges Verlangen" }), "Almanca sürüm");
            var asked = new List<string>(); wiki.Page = (t, h) => { asked.Add(h + ":" + t); return h == "en" && t == "house" ? "<h2>English</h2><ol><li>building</li></ol>" : null; };
            var a = wiki.Find("House", "en", "tr"); Is(a.Items[0] == "building" && a.Language == "en" && asked.Count == 4 && wiki.Find("House", "en", "tr") == a, "İngilizceye düşer, saklar");
            var s = new Store(dir, data) { UsesBundledMeanings = false }; s.Change("de", x => x.Meaning = "tr"); int calls = 0; bool offline = true;
            s.Lookup = (t, c, m) => { calls++; if (offline) throw new System.Net.WebException("yok"); return t == "Tisch" ? "masa" : null; };
            var word = s.Words("de").FirstOrDefault(w => Articles.Noun(w.Term, "de") == "Tisch");
            if (word != null) {
                try { s.FindMeaning(word); } catch (System.Net.WebException) { } Is(s.MeaningState(word) == "loading", "bağlantı yokken kaybolmaz");
                offline = false; s.FindMeaning(word); s.FindMeaning(word); Is(s.Meaning(word) == "masa" && calls == 2, "anlam bir kez sorulur"); Is(new Store(dir, data).Lookup == null && new Store(dir, data) { UsesBundledMeanings = false }.Meaning(word) == "masa", "anlam saklanır");
                s.Change("de", x => x.Meaning = "fr"); Is(s.Meaning(word) == "" && s.MeaningState(word) == "loading", "anlam dili değişince yeniden sorulur");
            }
            // Yerleşik sözlük: dokuz anlam dilinde, internete çıkmadan.
            var offlineStore = new Store(dir + "9", data) { Lookup = (t, c, m) => { throw new System.Net.WebException("internete çıkılmamalı"); } };
            foreach (var l in new[] { "en", "fr", "de", "es", "it", "arz", "zh" }) foreach (var target in Lang.All.Where(x => x.Code != l)) {
                offlineStore.Change(l, x => x.Meaning = target.Code); var all = offlineStore.Words(l); int shown = all.Count(w => offlineStore.Meaning(w).Length > 0);
                Is(shown >= all.Count * 9 / 10, l + " → " + target.Code + " anlam: " + shown + "/" + all.Count);
            }
            foreach (var p in MeaningPairs) {
                var q = p.Split('|'); offlineStore.Change(q[0], x => x.Meaning = q[2]); var w = offlineStore.Words(q[0]).First(x => Articles.Noun(x.Term, q[0]) == q[1]);
                Is(offlineStore.Meaning(w).Contains(q[3]) && offlineStore.Question(w) == null, p + " → " + offlineStore.Meaning(w));
            }
            if (args.Contains("ag")) foreach (var p in new[] { "Tisch|de|tr", "house|en|en", "maison|fr|de", "学习|zh|en" }) {
                var q = p.Split('|'); var r = new Wiki(data).Find(q[0], q[1], q[2]); Console.WriteLine("      " + p + " → " + (r == null ? "yok" : r.Language + ": " + r.Items[0])); Is(r != null, p); System.Threading.Thread.Sleep(2500);
            }
        }

        /// Kaynak dil | kelime | anlam dili | anlamda geçmesi gereken. Aynı liste Mac denemesinde de var.
        static readonly string[] MeaningPairs = {
            "en|house|tr|ev",
            "en|house|fr|maison",
            "en|house|de|Haus",
            "en|house|es|casa",
            "en|house|it|casa",
            "en|house|zh|房子",
            "en|house|arz|بَيْت",
            "en|house|la|domus",
            "en|induction|tr|tümevarım",
            "en|edifice|tr|bina",
            "en|truck|tr|kamyon",
            "fr|déterminer|tr|belirlemek",
            "fr|déterminer|en|determine",
            "fr|table|tr|masa",
            "fr|table|en|table",
            "fr|table|de|Tisch",
            "fr|table|es|mesa",
            "fr|table|it|tavolo",
            "fr|table|zh|桌子",
            "fr|table|arz|طَاوِلَة",
            "fr|table|la|mensa",
            "fr|être|tr|olmak",
            "de|Haus|tr|ev",
            "de|Haus|en|house",
            "de|Haus|fr|Maison",
            "de|Haus|es|casa",
            "de|Haus|it|casa",
            "de|Haus|zh|房子",
            "de|Haus|arz|بَيْت",
            "de|Haus|la|domus",
            "es|perro|tr|köpek",
            "es|perro|en|dog",
            "es|perro|fr|Chien",
            "es|perro|de|Hund",
            "es|perro|it|cane",
            "es|perro|zh|狗",
            "es|perro|arz|كَلْب",
            "es|perro|la|canis",
            "it|libro|tr|kitap",
            "it|libro|en|book",
            "it|libro|fr|Livre",
            "it|libro|de|Buch",
            "it|libro|es|libro",
            "it|libro|zh|书",
            "it|libro|arz|كِتَاب",
            "it|libro|la|liber",
            "zh|桌子|tr|masa",
            "zh|桌子|en|table",
            "zh|桌子|fr|Table",
            "zh|桌子|de|Tisch",
            "zh|桌子|es|mesa",
            "zh|桌子|it|tavola",
            "zh|桌子|arz|طَاوِلَة",
            "zh|桌子|la|mensa",
            "zh|发展|tr|gelişme",
            "arz|سلاح|tr|silah",
            "arz|سلاح|en|weapon",
            "arz|سلاح|fr|Arme",
            "arz|سلاح|de|Waffe",
            "arz|سلاح|es|arma",
            "arz|سلاح|it|arma",
            "arz|سلاح|zh|武器",
            "arz|سلاح|la|arma",
        };
    }

    /// Pencereleri çizip PNG olarak kaydeder. Sözlük cevapları uydurmadır, internete çıkılmaz.
    static class Pictures {
        static void Pump(int ms) {
            var frame = new System.Windows.Threading.DispatcherFrame(); var t = new System.Windows.Threading.DispatcherTimer { Interval = TimeSpan.FromMilliseconds(ms) };
            t.Tick += (s, e) => { t.Stop(); frame.Continue = false; }; t.Start(); System.Windows.Threading.Dispatcher.PushFrame(frame);
        }
        static void Shoot(System.Windows.Window w, string file) {
            w.WindowStartupLocation = System.Windows.WindowStartupLocation.Manual; w.Left = -6000; w.Top = 0; w.ShowActivated = false; w.Show(); w.Left = -6000; Pump(700); w.UpdateLayout(); var c = (System.Windows.FrameworkElement)System.Windows.Media.VisualTreeHelper.GetChild(w, 0); int a = (int)Math.Ceiling(w.ActualWidth), b = (int)Math.Ceiling(w.ActualHeight);
            var v = new System.Windows.Media.DrawingVisual(); using (var d = v.RenderOpen()) { d.DrawRectangle(w.Background, null, new System.Windows.Rect(0, 0, a, b)); d.DrawRectangle(new System.Windows.Media.VisualBrush(c) { Stretch = System.Windows.Media.Stretch.None, AlignmentX = System.Windows.Media.AlignmentX.Left, AlignmentY = System.Windows.Media.AlignmentY.Top }, null, new System.Windows.Rect(0, 0, c.ActualWidth, c.ActualHeight)); }
            var r = new System.Windows.Media.Imaging.RenderTargetBitmap(a, b, 96, 96, System.Windows.Media.PixelFormats.Pbgra32); r.Render(v); var p = new System.Windows.Media.Imaging.PngBitmapEncoder(); p.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(r)); using (var f = File.Create(file)) p.Save(f);
            Console.WriteLine("cizildi " + Path.GetFileName(file) + " " + a + "x" + b);
        }
        public static int Draw(string to, bool dark, string ui) {
            Directory.CreateDirectory(to); var dir = Path.Combine(Path.GetTempPath(), "dc-ekran-" + Guid.NewGuid().ToString("N")); Directory.CreateDirectory(dir);
            try {
                var app = new Shell(dir, null, true, null);
                app.Wiki.Page = (t, h) => h == "en" ? "<h2>German</h2><ol><li>example meaning, first sense</li><li>second sense</li></ol><h2>English</h2><ol><li>an example meaning</li></ol><h2>French</h2><ol><li>example</li></ol>" : null;
                app.Language(ui); Ui.Load(app.Resources, dark); var s = app.Store;
                foreach (var l in Lang.All) s.AddLang(l.Code); s.CreateList("de", "Seyahat"); s.Add(new Word { Lang = "la", Term = "amor", Meaning = "aşk, sevgi", Example = "Omnia vincit amor." }); s.Add(new Word { Lang = "arz", Term = "بيت", Meaning = "ev" }); s.Toggle("de", s.Words("de")[3].Term, "important"); s.SetShown("de", new[] { "A1", "B2" });
                Func<string, string> at = n => Path.Combine(to, n + ".png"); var w = new MainWindow(app); Shoot(w, at("bugun")); w.Go("tekrar"); Shoot(w, at("tekrar")); s.Toggle("de", s.Words("de")[5].Term, "known"); s.Toggle("fr", s.Words("fr")[5].Term, "known"); w.Go("known"); Shoot(w, at("kara"));
                var clock = System.Diagnostics.Stopwatch.StartNew(); w.Go("en"); w.UpdateLayout(); Console.WriteLine("liste acilisi " + clock.ElapsedMilliseconds + " ms"); w.Go("de"); Pump(300); var box = Find(w); box.SelectedIndex = 3; Shoot(w, at("liste")); w.Go("tr"); Shoot(w, at("bos"));
                Shoot(new LangSettingsDialog(app, null, Lang.Of("de")), at("dil")); Shoot(new LangSettingsDialog(app, null, Lang.Of("zh")), at("cince")); s.SetHskVersion(true); s.SetHskRange(3, 7); s.PickUnit("3.4", true); s.PickUnit("3.5", true); Shoot(new LangSettingsDialog(app, null, Lang.Of("zh")), at("cince3")); w.Go("zh"); Shoot(w, at("liste3")); Shoot(new AppSettings(app, null), at("ayarlar"));
                Shoot(new CaptureDialog(app, null, Reader.Read("Katze\nkedi\nDie Katze schläft auf dem Sofa und träumt.", s)), at("ekle")); Shoot(new CaptureDialog(app, null, new Draft { Lang = "de" }), at("bosekle")); var card = new CardWindow(app); card.Draw(); Shoot(card, at("kart"));
                return 0;
            } catch (Exception e) { Console.WriteLine("HATA " + e); return 1; } finally { Directory.Delete(dir, true); }
        }
        static System.Windows.Controls.ListBox Find(System.Windows.DependencyObject o) { for (int i = 0; i < System.Windows.Media.VisualTreeHelper.GetChildrenCount(o); i++) { var c = System.Windows.Media.VisualTreeHelper.GetChild(o, i); var s = c as System.Windows.Controls.ListBox ?? Find(c); if (s != null) return s; } return null; }
    }
}
#endif
