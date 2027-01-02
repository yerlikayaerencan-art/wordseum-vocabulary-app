using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace DillerCemberi {
    /// Kelimenin kart ve ayrıntıda ortak görünen parçaları.
    static class Parts {
        public static UIElement Meaning(Shell app, Word w, double size) {
            var s = app.Store; var state = s.MeaningState(w); app.Meaning(w);
            return state == "ready" ? Ui.Label(s.Meaning(w), size) : Ui.Label(Text.T(state == "off" ? "Anlam için dil ayarlarından sözlüğü aç." : state == "missing" ? "Bu kelime sözlükte bulunamadı." : app.Waiting ? "Sözlüğe ulaşılamadı." : "Anlamı sözlükten alınıyor…"), 13, "Faint");
        }
        public static TextBlock Term(Word w, double size) {
            var t = Ui.Label(w.Title, w.Lang == "zh" ? size * 1.25 : size, "Ink", true, w.Lang == "arz" ? new FontFamily("Segoe UI, Arial") : w.Lang == "zh" ? new FontFamily("Microsoft YaHei UI, SimSun, Arial Unicode MS") : Ui.Serif); return t;
        }
        public static StackPanel Buttons(Shell app, Word w) {
            var s = app.Store; string mark = s.Mark(w.Lang, w.Term);
            return Ui.Row(Ui.Icon("ses", Text.T("Kelimeyi dinle"), () => Say(w.Title, w.Lang)),
                Ui.Icon("yildiz", MarkName("important", mark == "important"), () => s.Toggle(w.Lang, w.Term, "important"), mark == "important" ? "Warn" : "Soft", mark == "important"),
                Ui.Icon("carpi", MarkName("known", mark == "known"), () => s.Toggle(w.Lang, w.Term, "known"), mark == "known" ? "Bad" : "Soft"));
        }
        public static string MarkName(string mark, bool on) { return Text.T(mark == "important" ? on ? "Yıldızı Kaldır" : "Yıldızla" : on ? "Kara Listeden Çıkar" : "Kara Listeye Al"); }
        public static string MarkTitle(string mark) { return Text.T(mark == "important" ? "Yıldızlılar" : "Kara Liste"); }
        public static string MarkHint(string mark) { return Text.T(mark == "important" ? "Yıldızlı kelimeler kartlarda daha sık çıkar." : "Kara listedeki kelimeler kartlarda çıkmaz."); }
        public static UIElement MarkGlyph(string mark) { return mark == "important" ? Ui.Glyph("yildiz", "Warn", true) : Ui.Glyph("carpi", "Bad"); }
        public static void Say(string text, string code) {
            var lang = Lang.Of(code); bool ok = false; try { ok = Pc.Say(text, lang); } catch (Exception) { }
            if (!ok) Ui.Ask(Application.Current == null ? null : Application.Current.MainWindow, Text.T("%@ sesi bu bilgisayarda yok. Windows Ayarları → Saat ve dil → Konuşma bölümünden ekleyebilirsin.", lang.Name), Text.T("Tamam"));
        }
        /// Excel dosyasının nereye kaydedileceğini sorar.
        public static void SaveExcel(Window owner, string name, Func<byte[]> data) {
            foreach (var c in Path.GetInvalidFileNameChars()) name = name.Replace(c, '-');
            var d = new Microsoft.Win32.SaveFileDialog { FileName = name + ".xlsx", Filter = "Excel|*.xlsx" }; if (d.ShowDialog(owner) != true) return;
            try { File.WriteAllBytes(d.FileName, data()); Ui.Ask(owner, Text.T("Excel dosyası kaydedildi."), Text.T("Tamam")); } catch (Exception e) { Ui.Ask(owner, Text.T("Kaydedilemedi: %@", e.Message), Text.T("Tamam")); }
        }
        public static string Level(Word w) { 
            if (w.Lang != "zh") return Text.ListName(w.List ?? "");
            var at = w.Lesson == null ? null : Unit(w.Lesson);
            return w.List == null ? at ?? (w.Hsk == 0 ? "" : LangSettings.HskName(w.Hsk)) : Text.ListName(w.List) + (at == null ? "" : " · " + at);
        }
        /// "4A.3" → "HSK 4A · Ünite 3"
        public static string Unit(string lesson) { var p = lesson.Split('.'); return Text.T("HSK %@ · Ünite %lld", p[0], p[1]); }
        /// Kelimenin seviyesi veya listesi, küçük etiket olarak.
        public static Border Badge(Word w) {
            var t = Ui.Label(Level(w), 11, "Soft", true); t.TextWrapping = TextWrapping.NoWrap; t.TextTrimming = TextTrimming.CharacterEllipsis; t.MaxWidth = 190;
            var b = new Border { Child = t, CornerRadius = new CornerRadius(8), Padding = new Thickness(7, 2, 7, 2), HorizontalAlignment = HorizontalAlignment.Left, VerticalAlignment = VerticalAlignment.Center }; b.SetResourceReference(Border.BackgroundProperty, "Pick"); return b;
        }
        public static IEnumerable<KeyValuePair<string, string>> Lists(Store s, string code) { return s.Settings(code).Lists.Concat(Lang.Of(code).BuiltIn).Select(l => Ui.Item(l, Text.ListName(l))); }
        public static ContextMenu MoveMenu(Store s, string code, Func<List<string>> terms, string current = null) {
            var m = new ContextMenu(); foreach (var l in Lists(s, code)) { if (l.Key == "A1") m.Items.Add(new Separator()); var i = new MenuItem { Header = l.Value.Replace("_", "__"), IsChecked = l.Key == current, IsEnabled = l.Key != current }; i.Click += (o, e) => s.Move(code, terms(), l.Key); m.Items.Add(i); } return m;
        }
        public static void Open(ContextMenu m, UIElement at) { m.PlacementTarget = at; m.IsOpen = true; }
    }

    public sealed class MainWindow : Window {
        readonly Shell app; readonly Store store; readonly StackPanel side = new StackPanel(); readonly ContentControl page = new ContentControl { Focusable = false }; readonly StackPanel notice = new StackPanel();
        string place = "bugun", review; bool reveal, queued; DeckPage deck;

        public MainWindow(Shell app) {
            this.app = app; store = app.Store; Title = "Wordseum"; Width = 1020; Height = 680; MinWidth = 720; MinHeight = 460; WindowStartupLocation = WindowStartupLocation.CenterScreen; Ui.Style(this);
            var foot = Ui.Column(Entry("arti", Text.T("Dil Ekle…"), false, () => LangMenu()), Entry("ayar", Text.T("Ayarlar"), false, () => { new AppSettings(app, this).ShowDialog(); Draw(); }));
            sideFoot = new Border { Child = foot }; var sideDock = new DockPanel { Margin = new Thickness(10, 12, 10, 10) }; sideDock.Children.Add(sideFoot.Dock(Dock.Bottom)); sideDock.Children.Add(Ui.Scroll(side));
            var left = new Border { Width = 220, Child = sideDock }; left.SetResourceReference(Border.BackgroundProperty, "Side");
            var right = new DockPanel(); right.Children.Add(notice.Dock(Dock.Top)); right.Children.Add(page); var all = new DockPanel(); all.Children.Add(left.Dock(Dock.Left)); all.Children.Add(right); Content = all;
            app.Refreshed += Later; Closed += (s, e) => app.Refreshed -= Later; AllowDrop = true;
            Drop += (s, e) => { if (e.Data.GetDataPresent(DataFormats.FileDrop)) foreach (var f in ((string[])e.Data.GetData(DataFormats.FileDrop)).Where(Shell.IsImage).Take(5)) Import(f); else if (e.Data.GetDataPresent(DataFormats.UnicodeText)) Capture(Reader.Read((string)e.Data.GetData(DataFormats.UnicodeText), store)); };
            PreviewKeyDown += (s, e) => { if (e.Key == Key.V && Keyboard.Modifiers == ModifierKeys.Control && !(Keyboard.FocusedElement is TextBox)) { e.Handled = true; Paste(); } };
            Draw();
        }
        readonly Border sideFoot;
        void Later() { if (queued) return; queued = true; Dispatcher.BeginInvoke(DispatcherPriority.Background, (Action)(() => { queued = false; Draw(); })); }
        public void Go(string where) { place = where; reveal = false; deck = null; Draw(); }

        Button Entry(string icon, string name, bool chosen, Action act, UIElement mark = null) {
            var b = Ui.Push(null, act); b.Content = Ui.Row(mark ?? Ui.Glyph(icon), Ui.Label(name).At(10)); b.HorizontalContentAlignment = HorizontalAlignment.Left; b.BorderThickness = new Thickness(0); b.Padding = new Thickness(10, 7, 6, 7); b.Margin = new Thickness(0, 1, 0, 1);
            System.Windows.Automation.AutomationProperties.SetName(b, name); if (chosen) b.SetResourceReference(BackgroundProperty, "Pick"); else b.Background = Brushes.Transparent; return b;
        }
        void Draw() {
            var langs = store.Langs.ToList(); if (Lang.Of(place) != null && !store.State.Langs.Contains(place)) { place = "bugun"; deck = null; }
            side.Children.Clear(); side.Children.Add(Entry("gunes", Text.T("Bugün"), place == "bugun", () => Go("bugun"))); side.Children.Add(Entry("yenile", Text.T("Tekrar"), place == "tekrar", () => Go("tekrar")));
            side.Children.Add(Ui.Label(Text.T("İşaretlediklerim"), 12, "Faint", true).At(10, 14, 0, 4)); foreach (var m in new[] { "important", "known" }) { var mark = m; var row = new DockPanel(); row.Children.Add(Ui.Label(langs.Sum(l => store.Marked(l.Code, mark).Count).ToString("N0", Text.Culture), 12, "Faint").At(6, 0, 10).Dock(Dock.Right)); row.Children.Add(Entry(null, Parts.MarkTitle(mark), place == mark, () => Go(mark), Parts.MarkGlyph(mark))); side.Children.Add(row); }
            side.Children.Add(Ui.Label(Text.T("Diller"), 12, "Faint", true).At(10, 14, 0, 4));
            foreach (var l in langs) {
                var row = new DockPanel(); row.Children.Add(Ui.Icon("ayar", Text.T("%@ ayarları", l.Name), () => { new LangSettingsDialog(app, this, l).ShowDialog(); Draw(); }).Dock(Dock.Right)); row.Children.Add(Entry(null, l.Name, place == l.Code, () => Go(l.Code), Ui.Mark(l, 22))); side.Children.Add(row);
            }
            var foot = (StackPanel)sideFoot.Child; ((TextBlock)((StackPanel)((Button)foot.Children[0]).Content).Children[1]).Text = Text.T("Dil Ekle…"); ((TextBlock)((StackPanel)((Button)foot.Children[1]).Content).Children[1]).Text = Text.T("Ayarlar");
            if (store.Problem != null) Tell(store.Problem, null, null);
            if (place == "bugun") page.Content = Today(langs); else if (place == "tekrar") page.Content = ReviewPage(langs); else if (place == "important" || place == "known") page.Content = MarkedPage(langs, place); else { if (deck == null) page.Content = deck = new DeckPage(app, this, Lang.Of(place)); deck.Refill(); }
        }
        /// Bütün dillerdeki yıldızlı veya kara listedeki kelimeler.
        UIElement MarkedPage(List<Lang> langs, string mark) {
            var body = new StackPanel { Margin = new Thickness(28, 0, 24, 20) };
            foreach (var l in langs) {
                var words = store.Marked(l.Code, mark); if (words.Count == 0) continue; var code = l.Code; var rows = new StackPanel();
                foreach (var x in words) { var w = x; var p = new DockPanel { Margin = new Thickness(0, 4, 0, 4) }; var off = Ui.Icon(mark == "important" ? "yildiz" : "carpi", Parts.MarkName(mark, true), () => store.Toggle(code, w.Term, mark), mark == "important" ? "Warn" : "Bad", mark == "important"); p.Children.Add(off.Dock(Dock.Left)); p.Children.Add(Parts.Badge(w).Dock(Dock.Right)); p.Children.Add(Ui.Column(Parts.Term(w, 15), Ui.Label(store.Meaning(w), 13, "Soft")).At(8)); rows.Children.Add(p); }
                body.Children.Add(Ui.Row(Ui.Mark(l, 22), Ui.Label(l.Name, 14, "Ink", true).At(10), Ui.Label(words.Count.ToString("N0", Text.Culture), 13, "Faint").At(10)).At(0, 10, 0, 6)); body.Children.Add(Ui.Box(rows, 12));
            }
            if (body.Children.Count == 0) body.Children.Add(Ui.Label(Text.T("Henüz kelime yok"), 15, "Soft").At(0, 20));
            var all = new DockPanel(); all.Children.Add(Header(Parts.MarkTitle(mark), Parts.MarkHint(mark), AddButton()).Dock(Dock.Top)); all.Children.Add(Ui.Scroll(body)); return all;
        }
        public DockPanel Header(string title, string sub, params UIElement[] tools) {
            var p = new DockPanel { Margin = new Thickness(28, 20, 24, 12) }; p.Children.Add(Ui.Row(tools).Dock(Dock.Right)); p.Children.Add(Ui.Column(Ui.Label(title, 22, "Ink", true), sub == null ? null : Ui.Label(sub, 13, "Soft"))); return p;
        }
        public Button AddButton() {
            Button b = null; b = Ui.Icon("arti", Text.T("Kelime Ekle"), () => {
                var m = new ContextMenu(); Action<string, Action> add = (t, a) => { var i = new MenuItem { Header = Text.T(t) }; i.Click += (s, e) => a(); m.Items.Add(i); };
                add("Elle Yaz…", () => Capture(new Draft { Lang = Lang.Of(place) != null ? place : store.State.Langs[0] })); add("Panodan Al", Paste); add("Görüntü Seç…", () => { var d = new Microsoft.Win32.OpenFileDialog { Filter = "PNG, JPG, BMP|*.png;*.jpg;*.jpeg;*.bmp" }; if (d.ShowDialog(this) == true) Import(d.FileName); }); Parts.Open(m, b);
            }); return b;
        }

        UIElement Today(List<Lang> langs) {
            var cards = new WrapPanel { Margin = new Thickness(20, 0, 4, 20) };
            foreach (var l in langs) {
                var lang = l; var w = store.Card(l.Code); var body = new DockPanel(); var head = new DockPanel { Margin = new Thickness(0, 0, 0, 12) }; if (w != null) head.Children.Add(Parts.Badge(w).Dock(Dock.Right)); head.Children.Add(Ui.Row(Ui.Mark(l), Ui.Label(l.Name, 14, "Ink", true).At(10))); body.Children.Add(head.Dock(Dock.Top));
                if (w != null) {
                    var foot = new DockPanel { Margin = new Thickness(-7, 8, -7, -7) }; foot.Children.Add(Ui.Icon("ileri", Text.T("Sıradaki %@ kelimesi", l.Name), () => store.Next(lang.Code)).Dock(Dock.Right)); foot.Children.Add(Parts.Buttons(app, w)); body.Children.Add(foot.Dock(Dock.Bottom));
                    body.Children.Add(Ui.Scroll(Ui.Column(Parts.Term(w, 28), w.Pinyin.Length > 0 ? Ui.Label(w.Pinyin, 15, "Accent").At(0, 2) : null, w.Grammar.Length > 0 ? Ui.Label(Text.Grammar(w.Grammar), 12, "Faint").At(0, 3) : null, Parts.Meaning(app, w, 14).At2(0, 10), w.Example.Length > 0 ? Italic(w.Example).At(0, 10) : null)));
                } else body.Children.Add(Ui.Label(Text.T("Bu listede henüz kelime yok."), 13, "Faint"));
                cards.Children.Add(Ui.Box(body).Sized(346, 270).At(8, 8, 8, 8));
            }
            var all = new DockPanel(); all.Children.Add(Header(Text.T("Bugün"), Text.Date(DateTime.Today), AddButton(), Ui.Icon("yenile", Text.T("Bütün dillerde sıradaki kelimeye geç"), store.NextAll)).Dock(Dock.Top)); all.Children.Add(Ui.Scroll(cards)); return all;
        }
        static TextBlock Italic(string text) { var t = Ui.Label(text, 13, "Soft", false, Ui.Serif); t.FontStyle = FontStyles.Italic; return t; }

        UIElement ReviewPage(List<Lang> langs) {
            if (review == null || !store.State.Langs.Contains(review)) review = langs[0].Code;
            var w = store.NextReview(review); var all = new DockPanel(); all.Children.Add(Header(Text.T("Tekrar"), null, Ui.Pick(langs.Select(l => Ui.Item(l.Code, l.Name)), review, c => { review = c; reveal = false; Later(); })).Dock(Dock.Top));
            if (w == null) { all.Children.Add(Ui.Column(Ui.Label(Text.T("Bugünlük bu kadar"), 20, "Ink", true), Ui.Label(Text.T("%@ için bekleyen kelime yok.", Lang.Of(review).Name), 13, "Soft").At(0, 6)).Middle()); return all; }
            var word = Parts.Term(w, 40); word.TextAlignment = TextAlignment.Center; var listen = Ui.Icon("ses", Text.T("Kelimeyi dinle"), () => Parts.Say(w.Title, w.Lang)); listen.HorizontalAlignment = HorizontalAlignment.Center; var badge = Parts.Badge(w); badge.HorizontalAlignment = HorizontalAlignment.Center; var inside = Ui.Column(badge, word, listen);
            if (reveal) { if (w.Pinyin.Length > 0) inside.Children.Add(Center(Ui.Label(w.Pinyin, 17, "Accent"))); inside.Children.Add(Center((TextBlock)Parts.Meaning(app, w, 17)).At(0, 8)); if (w.Example.Length > 0) inside.Children.Add(Center(Italic(w.Example)).At(0, 10)); }
            inside.VerticalAlignment = VerticalAlignment.Center;
            var buttons = reveal ? Ui.Row(Ui.Push(Text.T("Tekrar göster"), () => { reveal = false; store.Grade(w, false); }), Ui.Push(Text.T("Hatırladım"), () => { reveal = false; store.Grade(w, true); }, true).At(12)) : Ui.Row(Ui.Push(Text.T("Anlamını göster"), () => { reveal = true; Draw(); }, true)); buttons.HorizontalAlignment = HorizontalAlignment.Center;
            int due = store.Due(review); all.Children.Add(Ui.Column(Ui.Box(inside, 28).Sized(500, 280), buttons.At(0, 20, 0, 14), Center(Ui.Label(due == 0 ? Text.T("Yeni kelime") : Text.T("%lld kelimenin tekrar zamanı geldi", due), 13, "Soft"))).Middle()); return all;
        }
        static TextBlock Center(TextBlock t) { t.TextAlignment = TextAlignment.Center; return t; }

        void LangMenu() {
            var m = new ContextMenu(); foreach (var l in Lang.All.Where(l => !store.State.Langs.Contains(l.Code))) { var code = l.Code; var i = new MenuItem { Header = l.Name + "  ·  " + l.Native }; i.Click += (s, e) => { store.AddLang(code); Go(code); }; m.Items.Add(i); }
            if (m.Items.Count == 0) m.Items.Add(new MenuItem { Header = Text.T("Bütün diller ekli."), IsEnabled = false }); Parts.Open(m, sideFoot);
        }

        // Kelime alma

        void Tell(string text, string action, Action act) {
            notice.Children.Clear(); var row = new DockPanel(); row.Children.Add(Ui.Icon("carpi", Text.T("Kapat"), notice.Children.Clear).Dock(Dock.Right)); if (action != null) row.Children.Add(Ui.Push(action, () => { notice.Children.Clear(); act(); }).At(8, 0, 4).Dock(Dock.Right)); row.Children.Add(Ui.Label(text)); notice.Children.Add(Ui.Box(row, 10).At(24, 14, 24, 0));
        }
        public void Paste() {
            try {
                if (Clipboard.ContainsFileDropList()) { foreach (var f in Clipboard.GetFileDropList().Cast<string>().Where(Shell.IsImage).Take(5)) Import(f); return; }
                if (Clipboard.ContainsText()) { Capture(Reader.Read(Clipboard.GetText(), store)); return; }
                if (Clipboard.ContainsImage()) {
                    var file = Path.Combine(Path.GetTempPath(), "dc-" + Guid.NewGuid().ToString("N") + ".png"); var png = new System.Windows.Media.Imaging.PngBitmapEncoder(); png.Frames.Add(System.Windows.Media.Imaging.BitmapFrame.Create(Clipboard.GetImage()));
                    using (var f = File.Create(file)) png.Save(f); Import(file, true); return;
                }
            } catch (System.Runtime.InteropServices.COMException) { }
            Tell(Text.T("Panoda görüntü veya yazı yok."), null, null);
        }
        public void Import(string path, bool temporary = false) {
            Tell(Text.T("Görüntü okunuyor…"), null, null); var langs = store.Langs.ToList();
            ThreadPool.QueueUserWorkItem(_ => {
                string text = null, problem = null; try { text = Pc.ReadImage(path, langs); if (text.Trim().Length == 0) problem = Text.T("Görüntüde okunabilir yazı yok."); } catch (UserError e) { problem = e.Message; }
                if (temporary) try { File.Delete(path); } catch (IOException) { }
                Dispatcher.BeginInvoke((Action)(() => { notice.Children.Clear(); if (problem != null) Tell(problem, Text.T("Elle Yaz…"), () => Capture(new Draft { Lang = store.State.Langs[0] })); else Capture(Reader.Read(text, store)); }));
            });
        }
        public void Capture(Draft draft) {
            var form = new CaptureDialog(app, this, draft); form.ShowDialog(); var w = form.Saved; if (w == null) return; var list = store.Own(w.Lang, w.Term);
            Tell(Text.T(form.Added ? "“%@” eklendi: %@ · %@" : "“%@” zaten vardı: %@ · %@", w.Term, Lang.Of(w.Lang).Name, Text.ListName(list == null ? form.List : list.List)), form.Added && list != null ? Text.T("Geri Al") : null, () => store.Delete(w.Lang, w.Term));
        }
    }

    static class More {
        public static UIElement At2(this UIElement e, double left, double top) { ((FrameworkElement)e).Margin = new Thickness(left, top, 0, 0); return e; }
        public static Border Sized(this Border b, double w, double h) { b.Width = w; b.Height = h; return b; }
        public static T Middle<T>(this T e) where T : FrameworkElement { e.HorizontalAlignment = HorizontalAlignment.Center; e.VerticalAlignment = VerticalAlignment.Center; return e; }
    }

    /// Bir dilin kelime listesi. Yalnız görünen satırlar çizilir.
    sealed class DeckPage : DockPanel {
        public sealed class Line { public Word Word; public string Title { get; set; } public string Pinyin { get; set; } public string Meaning { get; set; } public string Level { get; set; } public string Mark { get; set; } static FlowDirection Flow(string t) { return Text.Ui != "ar" || Text.LeftToRight(t) ? FlowDirection.LeftToRight : FlowDirection.RightToLeft; } public FlowDirection TitleFlow { get { return Flow(Title); } } public FlowDirection MeaningFlow { get { return Flow(Meaning); } } public FlowDirection LevelFlow { get { return Flow(Level); } } public FlowDirection PinyinFlow { get { return Flow(Pinyin); } } public override string ToString() { return Title; } }
        readonly Shell app; readonly Store store; readonly Lang lang; readonly ListBox list; readonly TextBox search = new TextBox { Width = 210 }; readonly ContentControl lists = new ContentControl { Focusable = false }, detail = new ContentControl { Focusable = false, Width = 280, Visibility = Visibility.Collapsed };
        readonly TextBlock count = Ui.Label("", 13, "Soft"), none; readonly Button move; readonly DispatcherTimer typing = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(180) }; string shown = "*", filter = "all", drawn; bool filling;

        public DeckPage(Shell app, MainWindow window, Lang lang) {
            this.app = app; store = app.Store; this.lang = lang; none = Ui.Label("", 14, "Faint").Middle();
            move = Ui.Icon("klasor", Text.T("Listeye Taşı"), () => Parts.Open(Parts.MoveMenu(store, lang.Code, Chosen, Chosen().Count == 1 ? store.Find(lang.Code, Chosen()[0]).List : null), move), "Soft", false, false);
            var head = window.Header(lang.Name, null, window.AddButton(), move, Ui.Icon("aktar", Text.T("Görünen kelimeleri Excel’e aktar"), Export), Ui.Icon("ayar", Text.T("Dil Ayarları"), () => { new LangSettingsDialog(app, window, lang).ShowDialog(); Refill(); })); ((StackPanel)head.Children[1]).Children.Add(count); Children.Add(head.Dock(Dock.Top));
            System.Windows.Automation.AutomationProperties.SetName(search, Text.T("%@ kelimelerinde ara", lang.Name)); var hint = Ui.Label(Text.T("%@ kelimelerinde ara", lang.Name), 13, "Faint").At(10); hint.IsHitTestVisible = false; hint.TextWrapping = TextWrapping.NoWrap; var box = new Grid { Children = { search, hint } };
            search.TextChanged += (s, e) => { hint.Visibility = search.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed; typing.Stop(); typing.Start(); }; typing.Tick += (s, e) => { typing.Stop(); Refill(); };
            var filters = Ui.Pick(new[] { Ui.Item("all", Text.T("Tümü")), Ui.Item("mine", Text.T("Eklediklerim")), Ui.Item("important", Text.T("★ Yıldızlılar")), Ui.Item("known", Text.T("✕ Kara Liste")) }, "all", v => { filter = v; Refill(); }); Children.Add(new WrapPanel { Margin = new Thickness(28, 0, 24, 8), Children = { lists, filters.At(8, 0, 8), box } }.Dock(Dock.Top)); Children.Add(detail.Dock(Dock.Right));
            list = new ListBox { SelectionMode = SelectionMode.Extended, Margin = new Thickness(18, 0, 14, 8), ItemTemplate = Template() }; ScrollViewer.SetHorizontalScrollBarVisibility(list, ScrollBarVisibility.Disabled); VirtualizingStackPanel.SetIsVirtualizing(list, true); VirtualizingStackPanel.SetVirtualizationMode(list, VirtualizationMode.Recycling);
            list.SelectionChanged += (s, e) => { if (!filling) Detail(); }; list.ContextMenuOpening += (s, e) => { var terms = Chosen(); if (terms.Count == 0) { e.Handled = true; return; } list.ContextMenu = Parts.MoveMenu(store, lang.Code, () => terms); }; list.ContextMenu = new ContextMenu(); Children.Add(new Grid { Children = { list, none } });
        }
        static DataTemplate Template() {
            return (DataTemplate)System.Windows.Markup.XamlReader.Parse(@"<DataTemplate xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation'><DockPanel><TextBlock DockPanel.Dock='Right' Text='{Binding Level}' FlowDirection='{Binding LevelFlow}' FontSize='12' Foreground='{DynamicResource Faint}' VerticalAlignment='Center' Margin='12,0,0,0'/><TextBlock DockPanel.Dock='Right' Text='{Binding Mark}' FontFamily='Segoe UI Symbol, Arial Unicode MS' Foreground='{DynamicResource Warn}' VerticalAlignment='Center'/><StackPanel><StackPanel Orientation='Horizontal'><TextBlock Text='{Binding Title}' FlowDirection='{Binding TitleFlow}' FontSize='16' FontWeight='SemiBold' FontFamily='Cambria, Georgia, Microsoft YaHei UI, Segoe UI'/><TextBlock Text='{Binding Pinyin}' FlowDirection='{Binding PinyinFlow}' Margin='10,0,0,0' Foreground='{DynamicResource Soft}' VerticalAlignment='Center'/></StackPanel><TextBlock Text='{Binding Meaning}' FlowDirection='{Binding MeaningFlow}' TextTrimming='CharacterEllipsis' HorizontalAlignment='Left'><TextBlock.Style><Style TargetType='TextBlock'><Setter Property='Foreground' Value='{DynamicResource Soft}'/><Style.Triggers><Trigger Property='Text' Value=''><Setter Property='Visibility' Value='Collapsed'/></Trigger></Style.Triggers></Style></TextBlock.Style></TextBlock></StackPanel></DockPanel></DataTemplate>");
        }
        void Export() {
            var name = shown == "*" ? lang.Name : lang.Name + " - " + (shown.Contains("|") ? shown.Split('|')[0] + " " + Parts.Unit(shown.Split('|')[1]) : Text.ListName(shown));
            Parts.SaveExcel(Window.GetWindow(this), name, () => Excel.Data(new[] { Excel.Of(store, lang.Code, list.Items.Cast<Line>().Select(l => l.Word), shown == "*" ? lang.Name : name.Substring(lang.Name.Length + 3)) }));
        }
        List<string> Chosen() { return list.SelectedItems.Cast<Line>().Select(l => l.Word.Term).ToList(); }

        public void Refill() {
            var names = new List<KeyValuePair<string, string>> { Ui.Item("*", Text.ListName("*")) }; if (lang.IsChinese) names.AddRange(Enumerable.Range(1, store.Settings("zh").HskMax).Select(i => Ui.Item(LangSettings.HskName(i), LangSettings.HskName(i)))); if (lang.IsChinese && shown.StartsWith("HSK ", StringComparison.Ordinal)) { int spot = names.FindIndex(n => n.Key == (shown.Contains("|") ? shown.Split('|')[0] : shown)); var level = spot < 0 ? "" : names[spot].Key; if (spot > 0) names.InsertRange(spot + 1, store.Units(spot, spot).Select(u => Ui.Item(level + "|" + u, Parts.Unit(u)))); } names.AddRange(Parts.Lists(store, lang.Code)); if (names.All(n => n.Key != shown)) shown = "*";
            var stamp = string.Join("\n", names.Select(n => n.Key)); if (stamp != drawn) { drawn = stamp; lists.Content = Ui.Pick(names, shown, v => { shown = v; Refill(); }); }
            var q = search.Text.Trim(); var fold = Text.Fold(q); var picked = new HashSet<string>(Chosen()); var rows = new List<Line>(); var own = new HashSet<string>(store.State.Words.Where(w => w.Lang == lang.Code).Select(w => w.Term));
            foreach (var w in store.Words(lang.Code)) {
                if (shown != "*" && (lang.IsChinese && shown.Contains("|") ? w.Lessons == null || !w.Lessons.Contains(shown.Split('|')[1]) : (lang.IsChinese && shown.StartsWith("HSK ", StringComparison.Ordinal) ? LangSettings.HskName(w.Hsk) : w.List) != shown)) continue; var mark = store.Mark(lang.Code, w.Term); if (filter == "mine" && !own.Contains(w.Term) || (filter == "important" || filter == "known") && mark != filter) continue;
                var meaning = store.Meaning(w); if (q.Length > 0 && !Text.Fold(w.Title).Contains(fold) && !Text.Fold(meaning).Contains(fold) && !Text.Fold(w.Pinyin).Contains(fold)) continue;
                rows.Add(new Line { Word = w, Title = w.Title, Pinyin = w.Pinyin, Meaning = meaning, Level = Parts.Level(w), Mark = mark == "important" ? "★" : mark == "known" ? "✕" : "" });
            }
            filling = true; var bar = Find(list); double at = bar == null ? 0 : bar.VerticalOffset; list.ItemsSource = rows; foreach (var r in rows.Where(r => picked.Contains(r.Word.Term)).Take(picked.Count)) list.SelectedItems.Add(r); filling = false; if (bar != null) bar.ScrollToVerticalOffset(at);
            count.Text = Text.T("%@ kelime", rows.Count.ToString("N0", Text.Culture)); none.Text = rows.Count > 0 ? "" : Text.T(q.Length > 0 || filter != "all" ? "Sonuç yok" : "Henüz kelime yok"); Detail();
        }
        static ScrollViewer Find(DependencyObject o) { for (int i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) { var c = VisualTreeHelper.GetChild(o, i); var s = c as ScrollViewer ?? Find(c); if (s != null) return s; } return null; }

        void Detail() {
            var terms = Chosen(); move.IsEnabled = terms.Count > 0; if (terms.Count > 1) count.Text = Text.T("%@ kelime seçili", terms.Count.ToString("N0", Text.Culture)); var w = terms.Count == 1 ? store.Find(lang.Code, terms[0]) : null; detail.Visibility = w == null ? Visibility.Collapsed : Visibility.Visible; if (w == null) { detail.Content = null; return; }
            var body = Ui.Column(Parts.Badge(w).At(0, 0, 0, 6), Parts.Term(w, 28), w.Pinyin.Length > 0 ? Ui.Label(w.Pinyin, 15, "Accent") : null, w.Grammar.Length > 0 ? Ui.Label(Text.Grammar(w.Grammar), 13, "Soft").At(0, 3) : null, Parts.Buttons(app, w).At(-7, 6, 0, 8), Parts.Meaning(app, w, 16)); if (w.Example.Length > 0) { var t = Ui.Label(w.Example, 14, "Soft", false, Ui.Serif).At(0, 12); t.FontStyle = FontStyles.Italic; body.Children.Add(t); } if (w.Notes.Length > 0) body.Children.Add(Ui.Label(w.Notes, 13, "Soft").At(0, 10));
            if (store.Settings(lang.Code).Dictionary) body.Children.Add(new DictionaryBox(app, Articles.Noun(w.Term, w.Lang), lang.Code, m => store.SetMeaning(w, Store.Short(m)), null).At(0, 16));
            Button mv = null; mv = Ui.Push(Text.T("Listeye Taşı"), () => Parts.Open(Parts.MoveMenu(store, lang.Code, () => new List<string> { w.Term }, w.List), mv)); mv.HorizontalAlignment = HorizontalAlignment.Left; body.Children.Add(mv.At(0, 16));
            if (store.Own(lang.Code, w.Term) != null) { bool ready = store.IsBundled(lang.Code, w.Term); var b = Ui.Push(Text.T(ready ? "Hazır Haline Döndür" : "Kelimeyi Sil…"), () => { if (ready || Ui.Ask(Window.GetWindow(this), Text.T("“%@” silinsin mi?", w.Term), Text.T("Vazgeç"), Text.T("Sil")) == 1) store.Delete(lang.Code, w.Term); }); b.HorizontalAlignment = HorizontalAlignment.Left; body.Children.Add(b.At(0, 8)); }
            var frame = Ui.Box(Ui.Scroll(body), 16).At(0, 0, 18, 18); detail.Content = frame;
        }
    }

    /// Vikisözlük'teki anlamlar. Birine basınca kelimenin anlamı olur.
    sealed class DictionaryBox : StackPanel {
        public DictionaryBox(Shell app, string term, string code, Action<string> use, Action<Wiki.Answer> found) {
            var meaning = app.Store.MeaningCode(code); var title = Ui.Label(Text.T("Vikisözlük"), 12, "Faint", true); Children.Add(title); var wait = Ui.Label("…", 13, "Faint"); Children.Add(wait);
            ThreadPool.QueueUserWorkItem(_ => {
                Wiki.Answer a = null; bool failed = false; try { a = app.Wiki.Find(term, code, meaning); } catch (Exception) { failed = true; }
                Dispatcher.BeginInvoke((Action)(() => {
                    if (a == null) { wait.Text = Text.T(failed ? "Sözlüğe ulaşılamadı." : "Bu kelime sözlükte bulunamadı."); return; } Children.Remove(wait);
                    foreach (var item in a.Items.Take(4)) { var m = item; var b = Ui.Push(null, () => use(m)); b.Content = Ui.Label(m); b.HorizontalContentAlignment = HorizontalAlignment.Left; b.Padding = new Thickness(8, 5, 8, 5); b.ToolTip = Text.T("Kelimenin anlamı yap"); System.Windows.Automation.AutomationProperties.SetName(b, m); Children.Add(b.At(0, 4)); }
                    Children.Add(Ui.Label("CC BY-SA 4.0", 11, "Faint").At(0, 4)); if (found != null) found(a);
                }));
            });
        }
    }

    /// Kelime ekleme penceresi. Dil, liste ve artikel burada seçilir.
    sealed class CaptureDialog : Window {
        readonly Shell app; readonly Store store; readonly Draft draft; readonly StackPanel body = new StackPanel(), article = new StackPanel(), dictionary = new StackPanel(); readonly TextBox term, meaning, example; readonly TextBlock problem = Ui.Label("", 13, "Bad"); readonly ContentControl lists = new ContentControl { Focusable = false }; readonly DispatcherTimer typing = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(600) }; string gender; bool chose;
        public Word Saved; public bool Added; public string List;
        const string fresh = "\u0001";

        public CaptureDialog(Shell app, Window owner, Draft draft) {
            this.app = app; store = app.Store; this.draft = draft; Title = Text.T("Kelime Ekle"); Width = 460; SizeToContent = SizeToContent.Height; MaxHeight = 720; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Ui.Style(this); if (owner != null && owner.IsLoaded) { Owner = owner; WindowStartupLocation = WindowStartupLocation.CenterOwner; } else WindowStartupLocation = WindowStartupLocation.CenterScreen;
            if (draft.Lang != null) Reader.FillArticle(draft, store); gender = draft.Gender; term = new TextBox { Text = draft.Term, Width = 260, FontSize = 17, FontFamily = Ui.Serif }; meaning = Field(draft.Meaning); example = Field(draft.Example);
            var order = store.Langs.Concat(Lang.All.Where(l => !store.State.Langs.Contains(l.Code))).Select(l => Ui.Item(l.Code, l.Name)); body.Children.Add(Ui.Line(Text.T("Dil"), Ui.Pick(order, draft.Lang, c => { draft.Lang = c; List = null; chose = false; Article(true); Lists(); Look(); })));
            body.Children.Add(lists); body.Children.Add(Ui.Line(Text.T("Kelime"), term)); body.Children.Add(article); body.Children.Add(Ui.Line(Text.T("Anlam"), meaning)); body.Children.Add(Ui.Line(Text.T("Örnek"), example)); body.Children.Add(dictionary);
            if (draft.Term.Length == 0 && draft.Source.Length > 0) { var words = new WrapPanel(); foreach (var x in System.Text.RegularExpressions.Regex.Matches(draft.Source, @"[\p{L}\p{M}’'-]+").Cast<System.Text.RegularExpressions.Match>().Select(m => m.Value).Distinct().Take(40)) { var v = x; words.Children.Add(Ui.Push(v, () => { term.Text = v; draft.Example = example.Text = draft.Source.Split('\n').FirstOrDefault(l => l.Contains(v) && Reader.IsSentence(l)) ?? example.Text; }).At(0, 4, 6)); } body.Children.Add(Ui.Column(Ui.Label(Text.T("Hangi kelime?"), 13, "Soft", true), words).At(0, 8)); }
            body.Children.Add(problem); var foot = Ui.Row(Ui.Push(Text.T("Vazgeç"), Close), Ui.Push(Text.T("Ekle"), Save, true).At(8)); foot.HorizontalAlignment = HorizontalAlignment.Right; var all = new DockPanel { Margin = new Thickness(22, 16, 22, 18) }; all.Children.Add(foot.At(0, 14).Dock(Dock.Bottom)); all.Children.Add(Ui.Scroll(body)); Content = all;
            term.TextChanged += (s, e) => { typing.Stop(); typing.Start(); if (!chose) Article(true); }; typing.Tick += (s, e) => { typing.Stop(); Look(); }; Closed += (s, e) => typing.Stop(); PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) Close(); }; Loaded += (s, e) => (term.Text.Length == 0 ? term : meaning).Focus(); Article(false); Lists(); Look();
        }
        static TextBox Field(string text) { return new TextBox { Text = text, Width = 260, TextWrapping = TextWrapping.Wrap, MaxHeight = 110, VerticalScrollBarVisibility = ScrollBarVisibility.Auto }; }
        void Lists() {
            if (draft.Lang == null) { lists.Content = null; return; } if (List == null || !store.Lists(draft.Lang).Contains(List)) List = store.Settings(draft.Lang).Intake;
            lists.Content = Ui.Line(Text.T("Liste"), Ui.Pick(Parts.Lists(store, draft.Lang).Concat(new[] { Ui.Item(fresh, Text.T("Yeni liste…")) }), List, v => { if (v == fresh) { var name = Ui.AskText(this, Text.T("Liste adı"), ""); if (name != null) try { store.CreateList(draft.Lang, name); List = name.Trim(); } catch (UserError e) { problem.Text = e.Message; } Dispatcher.BeginInvoke((Action)Lists); } else List = v; }));
        }
        void Article(bool again) {
            if (again) { var d = new Draft { Lang = draft.Lang, Term = term.Text.Trim(), Example = example.Text }; if (d.Lang != null) Reader.FillArticle(d, store); gender = d.Gender; draft.NeedsArticle = d.NeedsArticle; }
            article.Children.Clear(); var choices = Articles.Of(draft.Lang); if (choices.Length == 0 || term.Text.Trim().Length == 0) return; var row = new StackPanel { Orientation = Orientation.Horizontal };
            foreach (var c in choices.Select(c => Ui.Item(c.Gender, c.Label)).Concat(new[] { Ui.Item("", Text.T("İsim değil")) })) { var v = c.Key; bool on = v == gender || v == "" && gender == null && !draft.NeedsArticle; var b = Ui.Push(c.Value, () => { gender = v == "" ? null : v; draft.NeedsArticle = false; chose = true; Article(false); }); if (on) { b.SetResourceReference(BackgroundProperty, "Accent"); b.SetResourceReference(ForegroundProperty, "OnAccent"); } row.Children.Add(b.At(4)); }
            article.Children.Add(Ui.Line(Text.T("Artikel"), row)); article.Children.Add(draft.NeedsArticle ? Ui.Label(Text.T("Artikeli bulamadım, sen seç."), 13, "Warn") : gender == null ? null : (UIElement)Ui.Label(Text.T("“%@” olarak eklenecek.", Final()), 13, "Soft"));
        }
        string Final() { var t = term.Text.Trim(); return gender == null ? t : Articles.Title(Articles.Noun(t, draft.Lang), gender, draft.Lang); }
        void Look() {
            dictionary.Children.Clear(); var noun = draft.Lang == null ? "" : Articles.Noun(term.Text, draft.Lang); if (noun.Length == 0 || !store.Settings(draft.Lang).Dictionary) return; var wanted = store.MeaningCode(draft.Lang);
            dictionary.Children.Add(new DictionaryBox(app, noun, draft.Lang, m => meaning.Text = Store.Short(m), a => { if (meaning.Text.Length == 0 && a.Language == wanted && Articles.Noun(term.Text, draft.Lang) == noun) meaning.Text = Store.Short(a.Items[0]); }).At(0, 8));
        }
        void Save() {
            if (draft.NeedsArticle) { problem.Text = Text.T("Artikeli bulamadım, sen seç."); return; }
            var w = new Word { Lang = draft.Lang ?? "", Term = Final(), Meaning = meaning.Text, Example = example.Text, List = List, Grammar = gender == null ? "" : "isim, " + gender };
            try { Added = store.Add(w); Saved = w; Close(); } catch (UserError e) { problem.Text = e.Message; }
        }
    }

    /// Bir dilin bütün ayarları ve listeleri.
    sealed class LangSettingsDialog : Window {
        readonly Store store; readonly Lang lang; readonly ScrollViewer view = Ui.Scroll(null);
        public LangSettingsDialog(Shell app, Window owner, Lang lang) {
            store = app.Store; this.lang = lang; Title = lang.Name; Width = 480; Height = 640; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Ui.Style(this); if (owner != null && owner.IsLoaded) { Owner = owner; WindowStartupLocation = WindowStartupLocation.CenterOwner; } PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) Close(); };
            var foot = new DockPanel { Margin = new Thickness(22, 12, 22, 18) }; foot.Children.Add(Ui.Push(Text.T("Bitti"), Close, true).Dock(Dock.Right)); var remove = Ui.Push(Text.T("Dili Çıkar"), () => { store.RemoveLang(lang.Code); Close(); }, false, store.State.Langs.Count > 1); remove.ToolTip = Text.T("Kelimelerin silinmez, dili yeniden ekleyince geri gelir."); remove.HorizontalAlignment = HorizontalAlignment.Left; foot.Children.Add(remove);
            var all = new DockPanel(); all.Children.Add(foot.Dock(Dock.Bottom)); all.Children.Add(view); Content = all; Draw();
        }
        static TextBlock Head(string t) { return Ui.Label(Text.T(t), 13, "Ink", true).At(0, 18, 0, 6); }
        void Draw() {
            var s = store.Settings(lang.Code); var c = lang.Code; var top = new DockPanel(); top.Children.Add(Ui.Label(lang.Native, 13, "Soft").Dock(Dock.Right)); top.Children.Add(Ui.Row(Ui.Mark(lang, 28), Ui.Label(lang.Name, 19, "Ink", true).At(10)));
            var system = Lang.Of(Text.SystemCode); var languages = new[] { Ui.Item("system", Text.T("Sistem dili (%@)", system == null ? Text.SystemCode : system.Name)), Ui.Item("own", Text.T("Kendi dilinde (%@)", lang.Name)) }.Concat(Lang.All.Where(l => l != lang).OrderBy(l => l.Name, StringComparer.CurrentCulture).Select(l => Ui.Item(l.Code, l.Name)));
            var body = Ui.Column(top, Ui.Box(Ui.Column(Ui.Line(Text.T("Anlam dili"), Ui.Pick(languages, s.Meaning, v => store.Change(c, x => x.Meaning = v))), Ui.Check(Text.T("Sözlük"), s.Dictionary, on => store.Change(c, x => x.Dictionary = on)), Ui.Label(Text.T("Sözlük açıkken aranan kelime internetten Vikisözlük’e sorulur. Görüntüler bilgisayarından çıkmaz."), 12, "Soft")), 14).At(0, 14), Head("Kartlar"));
            var all = store.Selectable(c); var picked = store.ShownLists(c); var cards = Ui.Column(Ui.Check(Text.T("Bütün listeler"), picked.Count == all.Count, on => { store.SetShown(c, on ? all : new List<string> { all.FirstOrDefault(l => store.Count(c, l) > 0) ?? all[0] }); Later(); }), lang.IsChinese ? Tick(LangSettings.Hsk) : null);
            if (picked.Contains(LangSettings.Hsk)) { var levels = Enumerable.Range(1, s.HskMax).Select(i => Ui.Item(i.ToString(), LangSettings.HskName(i))).ToList(); cards.Children.Add(Ui.Line(Text.T("HSK sürümü"), Ui.Pick(new[] { Ui.Item("2.0", "HSK 2.0"), Ui.Item("3.0", "HSK 3.0") }, s.IsHsk3 ? "3.0" : "2.0", v => { store.SetHskVersion(v == "3.0"); Later(); }))); cards.Children.Add(Ui.Line(Text.T("Başlangıç"), Ui.Pick(levels, s.HskFrom.ToString(), v => { store.SetHskRange(int.Parse(v), Math.Max(int.Parse(v), s.HskTo)); Later(); }))); cards.Children.Add(Ui.Line(Text.T("Bitiş"), Ui.Pick(levels, s.HskTo.ToString(), v => { store.SetHskRange(Math.Min(int.Parse(v), s.HskFrom), int.Parse(v)); Later(); }))); Units(cards, s); }
            cards.Children.Add(Ui.Label(Text.T("Kartlarda gösterilecek listeleri işaretle. Birden çok seçebilirsin."), 12, "Soft").At(0, 4)); body.Children.Add(Ui.Box(cards, 14));
            if (lang.BuiltIn.Length > 0) { body.Children.Add(Head("Seviye listeleri")); var levels = new StackPanel(); foreach (var l in lang.BuiltIn) levels.Children.Add(Row(l, false)); if (lang.BuiltIn.All(l => store.Count(c, l) == 0)) levels.Children.Add(Ui.Label(Text.T("Bu dil için serbestçe kullanılabilen hazır liste yok. Seviyeleri kendi kelimelerinle doldurabilirsin."), 12, "Soft")); body.Children.Add(Ui.Box(levels, 14)); }
            body.Children.Add(Head("Listelerim")); var mine = new StackPanel(); foreach (var l in s.Lists) mine.Children.Add(Row(l, true)); mine.Children.Add(Ui.Push(Text.T("Yeni liste"), () => Try(() => { var n = Ui.AskText(this, Text.T("Yeni liste adı"), ""); if (n != null) store.CreateList(c, n); })).At(0, 8)); body.Children.Add(Ui.Box(mine, 14));
            var marks = new StackPanel(); foreach (var m in new[] { "important", "known" }) { var p = new DockPanel { Margin = new Thickness(0, 4, 0, 4) }; p.Children.Add(Ui.Label(store.Marked(c, m).Count.ToString("N0", Text.Culture), 13, "Soft").Dock(Dock.Right)); p.Children.Add(Parts.MarkGlyph(m).Dock(Dock.Left)); p.Children.Add(Ui.Column(Ui.Label(Parts.MarkTitle(m)), Ui.Label(Parts.MarkHint(m), 12, "Soft")).At(10)); marks.Children.Add(p); }
            body.Children.Add(Head("İşaretlediklerim")); body.Children.Add(Ui.Box(marks, 14));
            body.Children.Add(Ui.Box(Ui.Column(Ui.Line(Text.T("Görüntüden gelen kelimeler"), Ui.Pick(Parts.Lists(store, c), s.Intake, v => store.Change(c, x => x.Intake = v))), Ui.Label(Text.T("Eklerken her kelime için başka bir liste seçebilirsin."), 12, "Soft")), 14).At(0, 18)); view.Content = body.At(22, 20, 22, 8);
        }
        /// Aralıktaki kitapların üniteleri. Hiçbiri seçilmezse hepsi gelir.
        void Units(StackPanel into, LangSettings s) {
            var units = store.Units(s.HskFrom, s.HskTo); if (units.Count == 0) return; var picked = s.HskUnits ?? new List<string>(); var rows = new StackPanel();
            foreach (var book in units.GroupBy(u => u.Split('.')[0])) {
                var row = new DockPanel { Margin = new Thickness(0, 4, 0, 4) }; var name = Ui.Label("HSK " + book.Key, 13, "Soft"); name.Width = 60; row.Children.Add(name.Dock(Dock.Left)); var many = new WrapPanel();
                foreach (var unit in book) {
                    var u = unit; bool on = picked.Contains(u); var n = Ui.Label(u.Split('.')[1], 12, on ? "Back" : "Ink", on); n.HorizontalAlignment = HorizontalAlignment.Center; n.TextWrapping = TextWrapping.NoWrap;
                    var b = new System.Windows.Controls.Primitives.ToggleButton { IsChecked = on, Width = 34, Height = 26, Margin = new Thickness(0, 0, 5, 5), Focusable = true, Cursor = System.Windows.Input.Cursors.Hand }; System.Windows.Automation.AutomationProperties.SetName(b, Parts.Unit(u));
                    var face = new FrameworkElementFactory(typeof(Border)); face.SetValue(Border.CornerRadiusProperty, new CornerRadius(6)); face.SetResourceReference(Border.BackgroundProperty, on ? "Accent" : "Pick"); var inside = new FrameworkElementFactory(typeof(ContentPresenter)); inside.SetValue(FrameworkElement.HorizontalAlignmentProperty, HorizontalAlignment.Center); inside.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center); face.AppendChild(inside);
                    b.Template = new ControlTemplate(typeof(System.Windows.Controls.Primitives.ToggleButton)) { VisualTree = face }; b.Content = n; b.Click += (o, e) => { store.PickUnit(u, !on); Later(); }; many.Children.Add(b);
                }
                row.Children.Add(many); rows.Children.Add(row);
            }
            rows.Children.Add(Ui.Label(Text.T("Seçmezsen aralıktaki bütün üniteler gelir."), 12, "Soft")); if (s.IsHsk3 && s.HskTo > 4) rows.Children.Add(Ui.Label(Text.T("HSK 5–9 için ünite bilgisi yok."), 12, "Soft"));
            var all = Ui.Push(Text.T("Bütün üniteler"), () => { store.Change("zh", x => x.HskUnits = null); Later(); }); all.IsEnabled = picked.Count > 0;
            into.Children.Add(Ui.Line(Text.T("Üniteler"), Ui.Label(picked.Count == 0 ? Text.T("Bütün üniteler") : Text.T("%lld ünite seçili", picked.Count), 13, "Soft"))); rows.Children.Add(all.At(0, 6));
            into.Children.Add(rows);
        }
        void Later() { Dispatcher.BeginInvoke((Action)Draw); }
        void Try(Action a) { try { a(); } catch (UserError e) { Ui.Ask(this, e.Message, Text.T("Tamam")); } Later(); }
        /// Listeyi kartlara ekleyen kutu.
        UIElement Tick(string list) {
            var picked = store.ShownLists(lang.Code); bool on = picked.Contains(list); var box = Ui.Check(Text.ListName(list), on, v => { store.Show(lang.Code, list, v); Later(); }); box.IsEnabled = !on || picked.Count > 1; return box;
        }
        UIElement Row(string name, bool mine) {
            var c = lang.Code; int count = store.Count(c, name); Button folder = null; folder = Ui.Icon("klasor", Text.T("Kelimeleri başka listeye taşı"), () => { var m = Parts.MoveMenu(store, c, () => store.Words(c).Where(w => w.List == name).Select(w => w.Term).ToList(), name); m.Closed += (s, e) => Later(); Parts.Open(m, folder); }, "Soft", false, count > 0); var tools = Ui.Row(Ui.Label(count.ToString("N0", Text.Culture), 13, "Soft").At(0, 0, 6), folder);
            if (mine) { tools.Children.Add(Ui.Icon("kalem", Text.T("Yeniden adlandır"), () => Try(() => { var n = Ui.AskText(this, Text.T("Listeyi Yeniden Adlandır"), Text.ListName(name)); if (n != null && n.Trim() != Text.ListName(name)) store.RenameList(c, name, n); }))); tools.Children.Add(Ui.Icon("sil", Text.T("Listeyi sil"), () => Try(() => Delete(name, count)), "Soft", false, store.Settings(c).Lists.Count > 1)); }
            var p = new DockPanel(); p.Children.Add(tools.Dock(Dock.Right)); p.Children.Add(Tick(name)); return p;
        }
        void Delete(string name, int count) {
            if (count == 0) { store.DeleteList(lang.Code, name, null); return; } var target = store.Settings(lang.Code).Lists.First(l => l != name);
            int a = Ui.Ask(this, Text.T("“%@” silinsin mi?", Text.ListName(name)), Text.T("Vazgeç"), Text.T("Kelimelerle Birlikte Sil"), Text.T("Kelimeleri “%@” Listesine Taşı", Text.ListName(target))); if (a > 0) store.DeleteList(lang.Code, name, a == 2 ? target : null);
        }
    }

    /// Uygulamanın genel ayarları, yedek ve kaynaklar.
    sealed class AppSettings : Window {
        readonly Shell app; readonly Store store; readonly ScrollViewer view = Ui.Scroll(null);
        public AppSettings(Shell app, Window owner) { this.app = app; store = app.Store; Width = 500; Height = 620; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Ui.Style(this); if (owner != null && owner.IsLoaded) { Owner = owner; WindowStartupLocation = WindowStartupLocation.CenterOwner; } PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) Close(); }; Content = view; Draw(); }
        void Draw() {
            Title = Text.T("Ayarlar"); bool starts = false, menu = false; try { starts = Pc.StartsWithWindows; menu = Pc.InImageMenu; } catch (Exception) { }
            var general = Ui.Column(Ui.Line(Text.T("Uygulama dili"), Ui.Pick(new[] { Ui.Item("", Text.T("Sistem dili")), }.Concat(Text.Interface), store.State.Ui, v => { app.Language(v); Ui.Direction(this); if (Owner != null) Ui.Direction(Owner); Dispatcher.BeginInvoke((Action)Draw); })), Ui.Check(Text.T("Her gün yeni kelime göster"), store.State.Daily, on => store.ChangeState(s => s.Daily = on)), Ui.Check(Text.T("Oturum açıldığında başlat"), starts, on => Pc.StartsWithWindows = on), Ui.Check(Text.T("Resme sağ tıklayınca “Wordseum’a ekle” görünsün"), menu, on => Pc.InImageMenu = on), Ui.Check(Text.T("Yeni ekran görüntülerinden kelime al"), store.State.Watch != "", Watch));
            if (store.State.Watch != "") general.Children.Add(Ui.Label(store.State.Watch, 12, "Soft")); general.Children.Add(Ui.Label(Text.T("Görüntüde kelime, anlam ve örnek varsa doğru dile eklenir. Emin olunamazsa sana sorulur. Görüntüler bilgisayarından çıkmaz."), 12, "Soft").At(0, 4));
            var order = new StackPanel(); var langs = store.Langs.ToList(); foreach (var l in langs) { var x = l; int i = langs.IndexOf(l); var p = new DockPanel { Margin = new Thickness(0, 3, 0, 3) }; p.Children.Add(Ui.Row(Ui.Icon("yukari", Text.T("Yukarı taşı"), () => { store.MoveLang(x.Code, -1); Draw(); }, "Soft", false, i > 0), Ui.Icon("asagi", Text.T("Aşağı taşı"), () => { store.MoveLang(x.Code, 1); Draw(); }, "Soft", false, i < langs.Count - 1)).Dock(Dock.Right)); p.Children.Add(Ui.Row(Ui.Mark(l, 22), Ui.Label(l.Name).At(10))); order.Children.Add(p); }
            var data = Ui.Column(Ui.Push(Text.T("Excel’e Aktar…"), () => Parts.SaveExcel(this, "Wordseum", () => Excel.Everything(store))).At(0, 0, 0, 8), Ui.Row(Ui.Push(Text.T("Yedekle…"), Export), Ui.Push(Text.T("Dosyadan Kelime Al…"), Import).At(8)), Ui.Label(Text.T("Yedek dosyası Mac ve Windows sürümlerinde aynıdır."), 12, "Soft").At(0, 8), Ui.Label(Text.T("Kelimelerin yalnız bu bilgisayarda durur: %@", store.Folder), 12, "Soft").At(0, 4));
            Func<string, UIElement> head = t => Ui.Label(Text.T(t), 13, "Ink", true).At(0, 18, 0, 6);
            view.Content = Ui.Column(head("Genel"), Ui.Box(general, 14), head("Diller"), Ui.Box(order, 14), head("Arşiv"), Ui.Box(data, 14), head("Kaynaklar"), Ui.Box(Ui.Label(File.ReadAllText(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Veri", "kaynaklar.txt"), Encoding.UTF8).Trim(), 12, "Soft"), 14)).At(22, 4, 22, 22);
        }
        void Watch(bool on) {
            var path = ""; if (on) using (var d = new System.Windows.Forms.FolderBrowserDialog { Description = Text.T("Ekran görüntülerinin kaydedildiği klasörü seç."), SelectedPath = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyPictures), "Screenshots") }) if (d.ShowDialog() == System.Windows.Forms.DialogResult.OK) path = d.SelectedPath;
            store.ChangeState(s => s.Watch = path); app.Watch(); Draw();
        }
        void Export() { var d = new Microsoft.Win32.SaveFileDialog { FileName = "Wordseum-" + DateTime.Today.ToString("yyyy-MM-dd") + ".csv", Filter = "CSV|*.csv" }; if (d.ShowDialog(this) == true) try { File.WriteAllText(d.FileName, store.ExportCsv(), new UTF8Encoding(true)); Ui.Ask(this, Text.T("Yedek oluşturuldu."), Text.T("Tamam")); } catch (Exception e) { Ui.Ask(this, Text.T("Kaydedilemedi: %@", e.Message), Text.T("Tamam")); } }
        void Import() { var d = new Microsoft.Win32.OpenFileDialog { Filter = "CSV|*.csv" }; if (d.ShowDialog(this) == true) try { int n = store.ImportCsv(File.ReadAllText(d.FileName, Encoding.UTF8)); Ui.Ask(this, Text.T("%lld kelime eklendi.", n), Text.T("Tamam")); Draw(); } catch (Exception e) { Ui.Ask(this, e.Message, Text.T("Tamam")); } }
    }

    /// Bildirim alanındaki simgeye basınca açılan küçük kart.
    sealed class CardWindow : Window {
        readonly Shell app; readonly ContentControl body = new ContentControl { Focusable = false };
        public CardWindow(Shell app) {
            this.app = app; Title = "Wordseum"; WindowStyle = WindowStyle.None; ResizeMode = ResizeMode.NoResize; ShowInTaskbar = false; Topmost = true; SizeToContent = SizeToContent.WidthAndHeight; Ui.Style(this); var frame = new Border { BorderThickness = new Thickness(1), Child = body }; frame.SetResourceReference(Border.BorderBrushProperty, "Line"); Content = frame;
            Deactivated += (s, e) => Hide(); PreviewKeyDown += (s, e) => { if (e.Key == Key.Escape) Hide(); }; app.Refreshed += () => { if (IsVisible) Draw(); }; SizeChanged += (s, e) => Place();
        }
        public void Present() { Draw(); Show(); Place(); Activate(); }
        void Place() { var a = SystemParameters.WorkArea; Left = a.Right - ActualWidth - 12; Top = a.Bottom - ActualHeight - 12; }
        public void Draw() {
            var s = app.Store; var rows = new StackPanel { Width = 340 }; var head = new DockPanel(); head.Children.Add(Ui.Icon("yenile", Text.T("Bütün dillerde sıradaki kelimeye geç"), s.NextAll).Dock(Dock.Right)); head.Children.Add(Ui.Label(Text.T("Bugün"), 17, "Ink", true)); rows.Children.Add(head);
            foreach (var l in s.Langs) { var code = l.Code; var w = s.Card(code); if (w == null) continue; var p = new DockPanel { Margin = new Thickness(0, 10, 0, 0) }; p.Children.Add(Ui.Icon("ileri", Text.T("Sıradaki %@ kelimesi", l.Name), () => s.Next(code)).Dock(Dock.Right)); p.Children.Add(Parts.Badge(w).Dock(Dock.Right)); p.Children.Add(Ui.Mark(l).At(0, 0, 12)); var m = (TextBlock)Parts.Meaning(app, w, 13); m.MaxHeight = 36; m.TextTrimming = TextTrimming.CharacterEllipsis; var t = Parts.Term(w, 18); p.Children.Add(Ui.Column(w.Pinyin.Length > 0 ? Ui.Row(t, Ui.Label(w.Pinyin, 13, "Accent").At(8)) : (UIElement)t, m)); rows.Children.Add(p); }
            var open = Ui.Push(Text.T("Wordseum’u Aç"), () => { Hide(); app.Present(); }); rows.Children.Add(open.At(0, 14)); var scroll = Ui.Scroll(rows.At(18, 14, 14, 16)); scroll.MaxHeight = Math.Max(300, SystemParameters.WorkArea.Height * 0.75); body.Content = scroll;
        }
    }
}
