using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Text;

namespace DillerCemberi {
    /// Gerçek .xlsx dosyası yazar: XML parçalarından oluşan bir ZIP. Mac sürümüyle aynı düzen.
    public static class Excel {
        public sealed class Sheet {
            public string Name; public string[] Columns; public int[] Widths; public List<string[]> Rows = new List<string[]>();
        }

        public static byte[] Data(IList<Sheet> sheets) {
            const string head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n", main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main",
                office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships", package = "http://schemas.openxmlformats.org/package/2006", kind = "application/vnd.openxmlformats-officedocument.spreadsheetml";
            var names = Names(sheets.Select(s => s.Name)); var numbers = Enumerable.Range(1, sheets.Count).ToList();
            using (var memory = new MemoryStream()) {
                using (var zip = new ZipArchive(memory, ZipArchiveMode.Create, true, Encoding.UTF8)) {
                    Action<string, string> add = (name, text) => { using (var w = new StreamWriter(zip.CreateEntry(name, CompressionLevel.Optimal).Open(), new UTF8Encoding(false))) w.Write(text); };
                    add("[Content_Types].xml", head + "<Types xmlns=\"" + package + "/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"" + kind + ".sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"" + kind + ".styles+xml\"/>"
                        + string.Concat(numbers.Select(n => "<Override PartName=\"/xl/worksheets/sheet" + n + ".xml\" ContentType=\"" + kind + ".worksheet+xml\"/>")) + "</Types>");
                    add("_rels/.rels", head + "<Relationships xmlns=\"" + package + "/relationships\"><Relationship Id=\"rId1\" Type=\"" + office + "/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>");
                    add("xl/workbook.xml", head + "<workbook xmlns=\"" + main + "\" xmlns:r=\"" + office + "\"><sheets>" + string.Concat(numbers.Select(n => "<sheet name=\"" + Escape(names[n - 1]) + "\" sheetId=\"" + n + "\" r:id=\"rId" + n + "\"/>")) + "</sheets></workbook>");
                    add("xl/_rels/workbook.xml.rels", head + "<Relationships xmlns=\"" + package + "/relationships\">" + string.Concat(numbers.Select(n => "<Relationship Id=\"rId" + n + "\" Type=\"" + office + "/worksheet\" Target=\"worksheets/sheet" + n + ".xml\"/>"))
                        + "<Relationship Id=\"rId" + (sheets.Count + 1) + "\" Type=\"" + office + "/styles\" Target=\"styles.xml\"/></Relationships>");
                    const string font = "<sz val=\"12\"/><name val=\"Calibri\"/>";
                    add("xl/styles.xml", head + "<styleSheet xmlns=\"" + main + "\"><fonts count=\"2\"><font>" + font + "</font><font><b/>" + font + "</font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"49\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/></xf><xf numFmtId=\"49\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>");
                    foreach (var n in numbers) {
                        var s = sheets[n - 1]; var b = new StringBuilder(head);
                        b.Append("<worksheet xmlns=\"").Append(main).Append("\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>");
                        for (int i = 0; i < s.Widths.Length; i++) b.Append("<col min=\"" + (i + 1) + "\" max=\"" + (i + 1) + "\" width=\"" + s.Widths[i] + "\" customWidth=\"1\"/>");
                        b.Append("</cols><sheetData>"); Row(b, s.Columns, 1, 1);
                        for (int i = 0; i < s.Rows.Count; i++) Row(b, s.Rows[i], i + 2, 0);
                        b.Append("</sheetData><autoFilter ref=\"A1:").Append((char)('A' + s.Columns.Length - 1)).Append(s.Rows.Count + 1).Append("\"/></worksheet>");
                        add("xl/worksheets/sheet" + n + ".xml", b.ToString());
                    }
                }
                return memory.ToArray();
            }
        }
        static void Row(StringBuilder b, string[] cells, int index, int style) {
            b.Append("<row r=\"").Append(index).Append("\">");
            for (int i = 0; i < cells.Length; i++) if (!string.IsNullOrEmpty(cells[i]))
                b.Append("<c r=\"").Append((char)('A' + i)).Append(index).Append("\" s=\"").Append(style).Append("\" t=\"inlineStr\"><is><t xml:space=\"preserve\">").Append(Escape(cells[i])).Append("</t></is></c>");
            b.Append("</row>");
        }

        /// Excel sayfa adında bazı işaretlere, 31 harften uzun ve tekrar eden ada izin vermez.
        public static List<string> Names(IEnumerable<string> wanted) {
            var used = new HashSet<string>(StringComparer.OrdinalIgnoreCase); var all = new List<string>();
            foreach (var name in wanted) {
                var clean = new string((name ?? "").Select(c => "[]:*?/\\\n\r\t".IndexOf(c) >= 0 ? ' ' : c).ToArray()).Trim(' ', '\''); if (clean.Length == 0) clean = "Wordseum";
                Func<int, string> cut = n => clean.Length <= n ? clean : clean.Substring(0, char.IsHighSurrogate(clean[n - 1]) ? n - 1 : n);
                var result = cut(31); for (int i = 2; !used.Add(result); i++) result = cut(27) + " " + i;
                all.Add(result);
            }
            return all;
        }
        public static string Escape(string text) {
            text = text.Replace("\r\n", "\n"); if (text.Length > 32767) text = text.Substring(0, char.IsHighSurrogate(text[32766]) ? 32766 : 32767);
            var b = new StringBuilder(text.Length);
            for (int i = 0; i < text.Length; i++) {
                char c = text[i];
                if (c == '&') b.Append("&amp;"); else if (c == '<') b.Append("&lt;"); else if (c == '>') b.Append("&gt;"); else if (c == '"') b.Append("&quot;");
                else if (char.IsHighSurrogate(c) && i + 1 < text.Length && char.IsLowSurrogate(text[i + 1])) b.Append(c).Append(text[++i]);
                else if (c == '\n' || c == '\t' || c >= ' ' && !char.IsSurrogate(c) && c < '\uFFFE') b.Append(c);
            }
            return b.ToString();
        }

        /// Gösterilen diller ve kullanıcının kelimesi ya da işareti olan bütün diller. Her dil ayrı sayfadadır.
        public static byte[] Everything(Store store) {
            var s = store.State; var codes = s.Langs.Concat(Lang.All.Select(l => l.Code).Where(c => !s.Langs.Contains(c) && (s.Words.Any(w => w.Lang == c) || s.Marks.Keys.Any(k => k.StartsWith(c + "|", StringComparison.Ordinal)))));
            return Data(codes.ToList().Select(c => {
                var all = store.Words(c); var known = new HashSet<string>(all.Select(w => w.Term));
                return Of(store, c, all.Concat(new[] { "important", "known" }.SelectMany(m => store.Marked(c, m)).Where(w => !known.Contains(w.Term))), Lang.Of(c).Name);
            }).ToList());
        }
        public static Sheet Of(Store store, string code, IEnumerable<Word> words, string name) {
            bool zh = code == "zh"; var columns = new List<string> { "Kelime", "Anlam", "Tür", "Örnek", "Notlar", "Liste", "İşaret" }; var widths = new List<int> { 26, 46, 16, 50, 40, 22, 14 };
            if (zh) { columns.Insert(1, "Okunuş"); widths.Insert(1, 20); }
            var sheet = new Sheet { Name = name, Columns = columns.Select(c => Text.T(c)).ToArray(), Widths = widths.ToArray() };
            foreach (var w in words) {
                var mark = store.Mark(code, w.Term); var row = new List<string> { w.Title, store.Meaning(w), Text.Grammar(w.Grammar ?? ""), w.Example, w.Notes, Parts.Level(w), mark == "important" ? Text.T("Yıldızlılar") : mark == "known" ? Text.T("Kara Liste") : "" };
                if (zh) row.Insert(1, w.Pinyin);
                sheet.Rows.Add(row.ToArray());
            }
            return sheet;
        }
    }
}
