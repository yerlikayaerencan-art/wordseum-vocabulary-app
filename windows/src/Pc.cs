using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Threading.Tasks;
using Microsoft.Win32;

namespace DillerCemberi {
    /// Windows'a özgü işler: görüntü okuma, ses, açılışta başlama, sağ tık menüsü.
    static class Pc {
        const string run = @"Software\Microsoft\Windows\CurrentVersion\Run", image = @"Software\Classes\SystemFileAssociations\image\shell\Wordseum";
        static string Exe { get { return Assembly.GetEntryAssembly().Location; } }

        public static bool StartsWithWindows {
            get { using (var k = Registry.CurrentUser.OpenSubKey(run)) return k != null && k.GetValue("Wordseum") != null; }
            set { using (var k = Registry.CurrentUser.CreateSubKey(run)) if (value) k.SetValue("Wordseum", "\"" + Exe + "\" --arka"); else k.DeleteValue("Wordseum", false); }
        }
        /// Resim dosyasına sağ tıklayınca görünen "Wordseum’a ekle".
        public static bool InImageMenu {
            get { using (var k = Registry.CurrentUser.OpenSubKey(image)) return k != null; }
            set {
                if (!value) { Registry.CurrentUser.DeleteSubKeyTree(image, false); return; }
                using (var k = Registry.CurrentUser.CreateSubKey(image)) { k.SetValue("", Text.T("Wordseum’a ekle")); k.SetValue("Icon", Exe); using (var c = k.CreateSubKey("command")) c.SetValue("", "\"" + Exe + "\" \"%1\""); }
            }
        }

        // Ses

        static System.Speech.Synthesis.SpeechSynthesizer voice;
        /// Dilin sesi yoksa false döner.
        public static bool Say(string text, Lang lang) {
            if (voice == null) voice = new System.Speech.Synthesis.SpeechSynthesizer();
            var wanted = lang.Voice; var two = wanted.Substring(0, 2);
            var all = voice.GetInstalledVoices().Where(v => v.Enabled).Select(v => v.VoiceInfo).ToList();
            var best = all.FirstOrDefault(v => v.Culture.Name == wanted) ?? all.FirstOrDefault(v => v.Culture.TwoLetterISOLanguageName == two);
            if (best == null) return false;
            voice.SpeakAsyncCancelAll(); voice.SelectVoice(best.Name); voice.SpeakAsync(text); return true;
        }

        // Görüntüden yazı okuma. Windows 10 ve 11'in kendi okuyucusu kullanılır, görüntü bilgisayardan çıkmaz.

        static Type WinRt(string name) { return Type.GetType(name + ", Windows.Foundation, ContentType=WindowsRuntime", true); }
        static object Wait(object operation, Type result) {
            var bridge = Assembly.Load("System.Runtime.WindowsRuntime, Version=4.0.0.0, Culture=neutral, PublicKeyToken=b77a5c561934e089").GetType("System.WindowsRuntimeSystemExtensions", true);
            var asTask = bridge.GetMethods().First(m => m.Name == "AsTask" && m.IsGenericMethodDefinition && m.GetGenericArguments().Length == 1 && m.GetParameters().Length == 1 && m.GetParameters()[0].ParameterType.Name == "IAsyncOperation`1");
            var task = (Task)asTask.MakeGenericMethod(result).Invoke(null, new[] { operation });
            if (!task.Wait(20000)) throw new TimeoutException();
            return task.GetType().GetProperty("Result").GetValue(task, null);
        }
        static object Call(Type type, object on, string name, params object[] args) {
            return type.GetMethods().First(m => m.Name == name && m.GetParameters().Length == args.Length).Invoke(on, args);
        }
        static List<string> Lines(Type engineType, object engine, object bitmap, Type resultType) {
            var result = Wait(Call(engineType, engine, "RecognizeAsync", bitmap), resultType);
            var lines = new List<string>();
            foreach (var line in (System.Collections.IEnumerable)resultType.GetProperty("Lines").GetValue(result, null)) lines.Add((string)WinRt("Windows.Media.Ocr.OcrLine").GetProperty("Text").GetValue(line, null));
            return lines;
        }

        /// Arka plan işinde çağrılır.
        public static string ReadImage(string path, IEnumerable<Lang> langs) {
            try {
                Type file = WinRt("Windows.Storage.StorageFile"), stream = WinRt("Windows.Storage.Streams.IRandomAccessStream"), decoder = WinRt("Windows.Graphics.Imaging.BitmapDecoder"),
                    bitmap = WinRt("Windows.Graphics.Imaging.SoftwareBitmap"), engine = WinRt("Windows.Media.Ocr.OcrEngine"), result = WinRt("Windows.Media.Ocr.OcrResult"), language = WinRt("Windows.Globalization.Language");
                var f = Wait(Call(file, null, "GetFileFromPathAsync", Path.GetFullPath(path)), file);
                var s = Wait(Call(file, f, "OpenAsync", Enum.ToObject(WinRt("Windows.Storage.FileAccessMode"), 0)), stream);
                try {
                    var d = Wait(Call(decoder, null, "CreateAsync", s), decoder); var b = Wait(Call(decoder, d, "GetSoftwareBitmapAsync"), bitmap);
                    var best = new List<string>(); var usual = Call(engine, null, "TryCreateFromUserProfileLanguages");
                    if (usual != null) best = Lines(engine, usual, b, result);
                    // Çince ve Arapça kendi okuyucusunu ister. Windows'ta o dil kurulu değilse atlanır.
                    foreach (var l in langs.Where(l => l.Code == "zh" || l.Code == "arz" || usual == null)) {
                        var own = Call(engine, null, "TryCreateFromLanguage", Activator.CreateInstance(language, l.Code == "zh" ? "zh-Hans" : l.Voice)); if (own == null) continue;
                        var lines = Lines(engine, own, b, result); Func<string, bool> native = t => l.Code == "zh" ? t.Any(Reader.IsHan) : l.Code == "arz" ? t.Any(c => c >= 0x600 && c <= 0x6FF) : true;
                        if (lines.Any(native)) best = lines.Where(native).Concat(best.Where(t => !native(t))).ToList();
                    }
                    // Okuyucu Çince harflerin arasına boşluk koyar.
                    return string.Join("\n", best.Select(t => System.Text.RegularExpressions.Regex.Replace(t, @"(?<=[\u3400-\u9FFF]) (?=[\u3400-\u9FFF])", "")));
                } finally { var x = s as IDisposable; if (x != null) x.Dispose(); }
            } catch (Exception e) { throw new UserError(Text.T("Bu Windows görüntüdeki yazıyı okuyamadı. Kelimeyi elle yazabilirsin.") + "\n" + (e.InnerException ?? e).Message); }
        }
    }
}
