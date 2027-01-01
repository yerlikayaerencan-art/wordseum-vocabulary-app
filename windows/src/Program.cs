using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace DillerCemberi {
#if !CHECKS
    static class Program {
        [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int process);
        [STAThread] static int Main(string[] args) {
            var folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Wordseum"); Directory.CreateDirectory(folder);
            bool first;
            using (var mutex = new Mutex(true, @"Local\Wordseum.running", out first)) using (var show = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\Wordseum.show")) {
                var files = args.Where(File.Exists).ToArray();
                if (!first) {
                    // Çalışan uygulamaya görüntüyü bildirir ve öne gelmesini ister.
                    if (files.Length > 0) File.WriteAllLines(Path.Combine(folder, "gelen-" + Guid.NewGuid().ToString("N") + ".txt"), files.Select(Path.GetFullPath), Encoding.UTF8);
                    AllowSetForegroundWindow(-1); show.Set(); return 0;
                }
                new Shell(folder, show, args.Contains("--arka"), files).Run(); GC.KeepAlive(mutex); return 0;
            }
        }
    }
#endif

    /// Bildirim alanındaki simge, pencereler ve arka plan işleri.
    public sealed class Shell : Application {
        public readonly Store Store; public readonly Wiki Wiki;
        readonly string folder; readonly EventWaitHandle show; readonly bool background; readonly string[] files;
        readonly DispatcherTimer clock = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromSeconds(30) };
        MainWindow window; CardWindow card; Forms.NotifyIcon tray; RegisteredWaitHandle waiting; FileSystemWatcher watcher; int cardHidden; DateTime day = DateTime.Today, quietUntil;
        readonly Queue<KeyValuePair<string, Word>> questions = new Queue<KeyValuePair<string, Word>>(); bool asking;
        public event Action Refreshed;

        public Shell(string folder, EventWaitHandle show, bool background, string[] files) {
            this.folder = folder; this.show = show; this.background = background; this.files = files ?? new string[0]; ShutdownMode = ShutdownMode.OnExplicitShutdown;
            var data = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Veri"); var system = System.Globalization.CultureInfo.InstalledUICulture.TwoLetterISOLanguageName;
            try { system = System.Globalization.CultureInfo.CurrentUICulture.TwoLetterISOLanguageName; } catch (Exception) { }
            Text.Load(data, "", system); Store = new Store(folder, data); if (Store.State.Ui != "") Text.Load(data, Store.State.Ui, system); Wiki = new Wiki(data);
            Ui.Load(Resources, Ui.SystemDark()); Store.Changed += Refresh;
        }
        public void Language(string code) { Text.Load(Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "Veri"), code, Text.SystemCode == "arz" ? "ar" : Text.SystemCode); Store.ChangeState(s => s.Ui = code); }

        protected override void OnStartup(StartupEventArgs e) {
            base.OnStartup(e); if (show == null) return;   // yalnız pencere çizen denemeler
            DispatcherUnhandledException += (s, x) => { x.Handled = true; try { File.WriteAllText(Path.Combine(folder, "hata.txt"), DateTime.Now + "\r\n" + x.Exception); } catch (IOException) { } Ui.Ask(window, x.Exception.Message, Text.T("Tamam")); };
            var menu = new Forms.ContextMenuStrip();
            menu.Opening += (s, a) => { menu.Items.Clear(); menu.Items.Add(Text.T("Wordseum’u Aç"), null, (x, y) => Present()); menu.Items.Add(Text.T("Bütün dillerde sıradaki kelimeye geç"), null, (x, y) => Store.NextAll()); menu.Items.Add(Text.T("Panodan Al"), null, (x, y) => { Present(); window.Paste(); }); menu.Items.Add(Text.T("Çık"), null, (x, y) => Shutdown()); a.Cancel = false; };
            using (var stream = typeof(Shell).Assembly.GetManifestResourceStream("app.ico")) tray = new Forms.NotifyIcon { Icon = new System.Drawing.Icon(stream, Forms.SystemInformation.SmallIconSize), ContextMenuStrip = menu, Visible = true };
            tray.MouseUp += (s, a) => { if (a.Button == Forms.MouseButtons.Left && unchecked(Environment.TickCount - cardHidden) > 300) ShowCard(); };
            waiting = ThreadPool.RegisterWaitForSingleObject(show, (s, t) => Dispatcher.BeginInvoke((Action)(() => { Present(); Collect(); })), null, -1, false);
            Microsoft.Win32.SystemEvents.UserPreferenceChanged += Theme;
            clock.Tick += (s, a) => { if (DateTime.Today != day) { day = DateTime.Today; Refresh(); } else Fill(); }; clock.Start();
            Watch(); Fill(); Tip(); if (!background) Present(); Collect(); foreach (var f in files) window.Import(f);
        }
        void Theme(object s, Microsoft.Win32.UserPreferenceChangedEventArgs e) { Dispatcher.BeginInvoke((Action)(() => { bool dark = Ui.SystemDark(); if (dark != Ui.Dark) Ui.Load(Resources, dark); })); }
        public void Present() {
            if (window == null) { window = new MainWindow(this); window.Closed += (s, e) => window = null; }
            window.Show(); if (window.WindowState == WindowState.Minimized) window.WindowState = WindowState.Normal; window.Activate();
        }
        void ShowCard() { if (card == null) { card = new CardWindow(this); card.IsVisibleChanged += (s, e) => { if (!(bool)e.NewValue) cardHidden = Environment.TickCount; }; } card.Present(); }

        void Refresh() { Tip(); Fill(); var r = Refreshed; if (r != null) r(); }
        /// Simgenin üstünde durunca günün kelimeleri görünür. Windows en çok 63 harf gösterir.
        void Tip() {
            if (tray == null) return;
            var text = string.Join(" · ", Store.State.Langs.ToList().Select(Store.Card).Where(w => w != null).Select(w => w.Title));
            tray.Text = text.Length == 0 ? "Wordseum" : text.Length > 63 ? text.Substring(0, 62) + "…" : text;
        }

        // Sözlük soruları teker teker gider.

        void Fill() { foreach (var c in Store.State.Langs.ToList()) { var w = Store.Card(c); if (w != null) Meaning(w); } }
        public bool Waiting { get { return DateTime.Now < quietUntil; } }
        public void Meaning(Word w) {
            var key = Store.Question(w);
            if (key == null || DateTime.Now < quietUntil || questions.Any(q => q.Key == key)) return;
            questions.Enqueue(new KeyValuePair<string, Word>(key, w)); if (!asking) Next();
        }
        void Next() {
            if (questions.Count == 0) { asking = false; return; }
            asking = true; var q = questions.Peek(); var parts = q.Key.Split('|'); var noun = Articles.Noun(q.Value.Term, q.Value.Lang);
            ThreadPool.QueueUserWorkItem(_ => {
                string found = null; int wait = 0;
                try { var a = Wiki.Find(noun, parts[0], parts[1]); found = a == null ? null : a.Items[0]; } catch (Wiki.Busy busy) { wait = busy.Seconds; } catch (Exception) { wait = 30; }
                Dispatcher.BeginInvoke((Action)(() => {
                    // Beklenir, sonra görünen kartlar kendiliğinden yeniden sorulur.
                    if (wait > 0) {
                        questions.Clear(); quietUntil = DateTime.Now.AddSeconds(wait); asking = false; var changed = Refreshed; if (changed != null) changed();
                        var again = new DispatcherTimer { Interval = TimeSpan.FromSeconds(wait + 1) }; again.Tick += (s, e) => { again.Stop(); Refresh(); }; again.Start(); return;
                    }
                    questions.Dequeue(); Store.Remember(q.Key, found); var r = Refreshed; if (r != null) r(); Next();
                }));
            });
        }

        // Sağ tık menüsünden ve izlenen klasörden gelen görüntüler

        void Collect() {
            foreach (var note in Directory.GetFiles(folder, "gelen-*.txt")) { var paths = File.ReadAllLines(note, Encoding.UTF8); File.Delete(note); Present(); foreach (var p in paths.Where(File.Exists)) window.Import(p); }
        }
        public void Watch() {
            if (watcher != null) { watcher.Dispose(); watcher = null; }
            var path = Store.State.Watch; if (string.IsNullOrEmpty(path) || !Directory.Exists(path)) return;
            watcher = new FileSystemWatcher(path) { NotifyFilter = NotifyFilters.FileName };
            FileSystemEventHandler seen = (s, e) => { if (IsImage(e.FullPath)) ThreadPool.QueueUserWorkItem(_ => Arrived(e.FullPath)); };
            watcher.Created += seen; watcher.Renamed += (s, e) => seen(s, e); watcher.EnableRaisingEvents = true;
        }
        public static bool IsImage(string path) { return new[] { ".png", ".jpg", ".jpeg", ".bmp" }.Contains(Path.GetExtension(path).ToLowerInvariant()); }
        void Arrived(string path) {
            for (int i = 0; i < 20; i++) try { using (File.Open(path, FileMode.Open, FileAccess.Read, FileShare.Read)) break; } catch (IOException) { Thread.Sleep(250); }
            string text; try { text = Pc.ReadImage(path, Lang.All); } catch (UserError) { return; }
            Dispatcher.BeginInvoke((Action)(() => {
                var d = Reader.Read(text, Store); if (d.Lang == null || d.Term.Length == 0) return;
                if (d.Meaning.Length > 0 && d.Example.Length > 0 && !d.NeedsArticle && Store.State.Langs.Contains(d.Lang)) {
                    var w = new Word { Lang = d.Lang, Term = d.Title, Meaning = d.Meaning, Example = d.Example }; bool added = Store.Add(w); var list = Store.Own(d.Lang, w.Term);
                    tray.ShowBalloonTip(4000, "Wordseum", Text.T(added ? "“%@” eklendi: %@ · %@" : "“%@” zaten vardı: %@ · %@", d.Title, Lang.Of(d.Lang).Name, Text.ListName(list == null ? Store.Settings(d.Lang).Intake : list.List)), Forms.ToolTipIcon.None);
                } else { Present(); window.Capture(d); }
            }));
        }
        protected override void OnExit(ExitEventArgs e) {
            Microsoft.Win32.SystemEvents.UserPreferenceChanged -= Theme; if (waiting != null) waiting.Unregister(null); if (watcher != null) watcher.Dispose(); if (tray != null) { tray.Visible = false; tray.Dispose(); } base.OnExit(e);
        }
    }
}
