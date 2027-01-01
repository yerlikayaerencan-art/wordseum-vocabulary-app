using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Runtime.Serialization;
using System.Text;
using System.Text.RegularExpressions;

namespace DillerCemberi {
    /// Vikisözlük'ten kelime anlamı. Yalnız aranan kelime gönderilir.
    public sealed class Wiki {
        public sealed class Answer { public List<string> Items; public string Language, Url; }
        /// Sınama için sayfa kaynağı değiştirilebilir. Sayfa yoksa null döner.
        public Func<string, string, string> Page = Download;
        readonly Dictionary<string, string> titles = new Dictionary<string, string>();
        readonly Dictionary<string, Answer> cache = new Dictionary<string, Answer>();
        readonly object gate = new object();

        public Wiki(string data) {
            foreach (var line in File.ReadLines(Path.Combine(data, "sozluk-adlari.tsv"), Encoding.UTF8)) { var p = line.Split('\t'); if (p.Length == 3) titles[p[0] + ":" + p[1]] = p[2]; }
        }

        /// Önce istenen dildeki Vikisözlük'e, orada yoksa en geniş olan İngilizcesine bakar.
        public Answer Find(string term, string code, string meaning) {
            term = (term ?? "").Trim();
            if (term.Length == 0 || term.Length > 80) return null;
            var key = code + "|" + meaning + "|" + term; Answer saved;
            lock (gate) if (cache.TryGetValue(key, out saved)) return saved;
            string edition = meaning == "arz" ? "ar" : titles.ContainsKey(meaning + ":en") ? meaning : "en";
            foreach (var host in edition == "en" ? new[] { "en" } : new[] { edition, "en" })
                foreach (var spelling in new[] { term, code == "tr" ? term.ToLower(System.Globalization.CultureInfo.GetCultureInfo("tr-TR")) : term.ToLowerInvariant() }.Distinct()) {
                    var html = Page(spelling, host);
                    if (html == null) continue;
                    var items = Parse(html, code, host);
                    if (items.Count == 0) continue;
                    var answer = new Answer { Items = items, Language = host == edition ? meaning : "en", Url = "https://" + host + ".wiktionary.org/wiki/" + Uri.EscapeDataString(spelling.Replace(' ', '_')) };
                    lock (gate) { if (cache.Count > 300) cache.Clear(); cache[key] = answer; }
                    return answer;
                }
            return null;
        }

        [DataContract] sealed class Reply { [DataMember(Name = "parse")] public ReplyPage Parse; }
        [DataContract] sealed class ReplyPage { [DataMember(Name = "text")] public string Text; }
        static string Download(string term, string host) {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
            var request = (HttpWebRequest)WebRequest.Create("https://" + host + ".wiktionary.org/w/api.php?action=parse&prop=text&redirects=1&format=json&formatversion=2&disablelimitreport=1&disableeditsection=1&page=" + Uri.EscapeDataString(term));
            request.UserAgent = "VocabularyApp/1.0"; request.Timeout = 12000; request.ReadWriteTimeout = 12000;
            request.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            try { return Read(request); } catch (WebException e) {
                // Vikisözlük dakikada sınırlı sayıda soruya cevap verir ve ne kadar beklenmesi gerektiğini söyler.
                var answer = e.Response as HttpWebResponse; if (answer == null || (int)answer.StatusCode != 429) throw;
                int seconds; throw new Busy { Seconds = int.TryParse(answer.Headers["Retry-After"], out seconds) ? Math.Max(5, Math.Min(seconds, 120)) : 30 };
            }
        }
        /// Sözlük "çok sık soruyorsun" dedi.
        public sealed class Busy : Exception { public int Seconds; }
        static string Read(HttpWebRequest request) {
            using (var response = request.GetResponse()) using (var stream = response.GetResponseStream()) {
                var reply = Json.Read<Reply>(stream);
                return reply.Parse == null ? null : reply.Parse.Text;
            }
        }

        // Sayfadan anlamları ayırma

        sealed class Node {
            public string Name, Class = "", Style = "", Value; public Node Parent; public readonly List<Node> Children = new List<Node>();
        }
        static readonly HashSet<string> empty = new HashSet<string> { "br", "img", "hr", "link", "meta", "input", "wbr", "source", "area", "col" };
        static readonly Regex tag = new Regex(@"<!--.*?-->|<(/?)([a-zA-Z][a-zA-Z0-9]*)((?:[^>""']|""[^""]*""|'[^']*')*)>", RegexOptions.Singleline | RegexOptions.Compiled);
        static readonly Regex attribute = new Regex(@"\b(class|style)\s*=\s*(?:""([^""]*)""|'([^']*)')", RegexOptions.IgnoreCase | RegexOptions.Compiled);

        static Node Tree(string html) {
            var root = new Node { Name = "body" }; var at = root; int position = 0;
            foreach (Match m in tag.Matches(html)) {
                if (m.Index > position) at.Children.Add(new Node { Parent = at, Value = WebUtility.HtmlDecode(html.Substring(position, m.Index - position)) });
                position = m.Index + m.Length;
                if (!m.Groups[2].Success) continue;
                var name = m.Groups[2].Value.ToLowerInvariant();
                if (m.Groups[1].Value == "/") {
                    var open = at; while (open != null && open.Name != name) open = open.Parent;
                    if (open != null && open.Parent != null) at = open.Parent;
                    continue;
                }
                // Kapanmamış madde yeni maddeyle kapanır.
                if (at.Name == "p" && (name == "p" || name == "ol" || name == "ul" || name == "dl" || name == "h2")) at = at.Parent;
                if (name == "li" && at.Name == "li" || (name == "dd" || name == "dt") && (at.Name == "dd" || at.Name == "dt")) at = at.Parent;
                var node = new Node { Name = name, Parent = at };
                foreach (Match a in attribute.Matches(m.Groups[3].Value)) {
                    var v = a.Groups[2].Success ? a.Groups[2].Value : a.Groups[3].Value;
                    if (a.Groups[1].Value.ToLowerInvariant() == "class") node.Class = v; else node.Style = v.Replace(" ", "");
                }
                at.Children.Add(node);
                if (!empty.Contains(name) && !m.Groups[3].Value.EndsWith("/", StringComparison.Ordinal)) at = node;
            }
            if (position < html.Length) at.Children.Add(new Node { Parent = at, Value = WebUtility.HtmlDecode(html.Substring(position)) });
            return root;
        }
        static IEnumerable<Node> Blocks(Node node) {
            foreach (var c in node.Children) {
                if (c.Name == null) continue;
                if (c.Name == "h1" || c.Name == "h2" || c.Name == "ol" || c.Name == "dl" || c.Name == "p") yield return c;
                foreach (var d in Blocks(c)) yield return d;
            }
        }
        static readonly HashSet<string> skipped = new HashSet<string> { "style", "script", "sup", "ul", "ol", "dl", "table", "figure", "link" };
        static readonly string[] hidden = { "nyms", "HQToggle", "citation", "example", "exemple", "mw-editsection", "noprint", "maintenance" };
        static void Collect(Node node, StringBuilder b) {
            if (node.Value != null) { b.Append(node.Value); return; }
            if (skipped.Contains(node.Name) || hidden.Any(node.Class.Contains) || node.Style.Contains("display:none")) return;
            foreach (var c in node.Children) Collect(c, b);
        }
        static string Plain(Node node) {
            var b = new StringBuilder(); foreach (var c in node.Children) Collect(c, b);
            return Regex.Replace(Regex.Replace(b.ToString(), @"\s+", " "), @"\s+([.,;:)])", "$1").Trim();
        }
        static bool Nested(Node node) {
            for (var p = node.Parent; p != null; p = p.Parent) if (p.Name == "li" || p.Name == "ol" || p.Name == "ul" || p.Name == "dd" || p.Name == "table") return true;
            return node.Class.Contains("references");
        }
        static bool Matches(string heading, string[] names) {
            heading = Text.Fold(heading); if (heading.StartsWith("ال", StringComparison.Ordinal)) heading = heading.Substring(2);
            var inside = Regex.Match(heading, @"\(([^)]*)\)$").Groups[1].Value;
            return names.Any(n => heading == n || inside == n || inside.Split(' ').Contains(n));
        }

        public List<string> Parse(string html, string code, string edition) {
            string all; if (!titles.TryGetValue(edition + ":" + code, out all)) return new List<string>();
            var blocks = Blocks(Tree(html)).ToList();
            foreach (var group in all.Split(';')) {
                var names = group.Split('|').Distinct().ToArray();
                bool active = false, meanings = false; var items = new List<string>();
                foreach (var node in blocks) {
                    if (node.Name == "h1" || node.Name == "h2") {
                        if (active && items.Count > 0) return items;
                        active = Matches(Plain(node), names); meanings = false;
                    } else if (node.Name == "p") {
                        var label = Plain(node).ToLowerInvariant();
                        if (label.EndsWith(":", StringComparison.Ordinal) && label.Length < 40) meanings = label.StartsWith("bedeutungen", StringComparison.Ordinal);
                    } else if (active && !Nested(node)) {
                        if (node.Name == "ol") items.AddRange(node.Children.Where(c => c.Name == "li").Select(Plain));
                        else if (edition == "de" && meanings) items.AddRange(node.Children.Where(c => c.Name == "dd").Select(c => Regex.Replace(Plain(c), @"^[\[(][\d.,–\-a-z ]+[\])]\s*", "")));
                        else if (edition == "es") {
                            var parts = node.Children.Where(c => c.Name != null).ToList();
                            if (parts.Count > 0 && parts[0].Name == "dt" && Plain(parts[0]).Length > 0 && char.IsDigit(Plain(parts[0])[0])) items.AddRange(parts.Where(c => c.Name == "dd").Take(1).Select(Plain));
                        }
                    }
                    items.RemoveAll(i => !i.Any(char.IsLetter));
                    if (items.Count >= 6) return items.Take(6).ToList();
                }
                if (items.Count > 0) return items;
            }
            return new List<string>();
        }
    }
}
