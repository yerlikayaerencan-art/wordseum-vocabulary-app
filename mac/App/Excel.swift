import Compression
import Foundation

/// Gerçek .xlsx dosyası yazar: XML parçalarından oluşan sıkıştırılmış bir ZIP. Ek kütüphane gerekmez.
enum Excel {
    struct Sheet {
        var name: String
        var columns: [(title: String, width: Int)]
        var rows: [[String]]
    }

    static func data(_ sheets: [Sheet]) -> Data {
        let head = #"<?xml version="1.0" encoding="UTF-8" standalone="yes"?>"# + "\n"
        let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main", office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let package = "http://schemas.openxmlformats.org/package/2006", kind = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        let titles = names(sheets.map(\.name)), numbers = Array(1...max(1, sheets.count))
        var files = [(name: String, text: String)]()
        files.append(("[Content_Types].xml", head + "<Types xmlns=\"\(package)/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"\(kind).sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"\(kind).styles+xml\"/>"
            + numbers.map { "<Override PartName=\"/xl/worksheets/sheet\($0).xml\" ContentType=\"\(kind).worksheet+xml\"/>" }.joined() + "</Types>"))
        files.append(("_rels/.rels", head + "<Relationships xmlns=\"\(package)/relationships\"><Relationship Id=\"rId1\" Type=\"\(office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"))
        files.append(("xl/workbook.xml", head + "<workbook xmlns=\"\(main)\" xmlns:r=\"\(office)\"><sheets>"
            + zip(titles, numbers).map { "<sheet name=\"\(escape($0))\" sheetId=\"\($1)\" r:id=\"rId\($1)\"/>" }.joined() + "</sheets></workbook>"))
        files.append(("xl/_rels/workbook.xml.rels", head + "<Relationships xmlns=\"\(package)/relationships\">"
            + numbers.map { "<Relationship Id=\"rId\($0)\" Type=\"\(office)/worksheet\" Target=\"worksheets/sheet\($0).xml\"/>" }.joined()
            + "<Relationship Id=\"rId\(numbers.count + 1)\" Type=\"\(office)/styles\" Target=\"styles.xml\"/></Relationships>"))
        let font = "<sz val=\"12\"/><name val=\"Calibri\"/>"
        files.append(("xl/styles.xml", head + "<styleSheet xmlns=\"\(main)\"><fonts count=\"2\"><font>\(font)</font><font><b/>\(font)</font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"49\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyAlignment=\"1\"><alignment vertical=\"top\" wrapText=\"1\"/></xf><xf numFmtId=\"49\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyNumberFormat=\"1\" applyFont=\"1\"/></cellXfs><cellStyles count=\"1\"><cellStyle name=\"Normal\" xfId=\"0\" builtinId=\"0\"/></cellStyles></styleSheet>"))
        for (sheet, number) in zip(sheets, numbers) {
            let letters = sheet.columns.indices.map { String(UnicodeScalar(UInt8(65 + $0))) }
            func row(_ cells: [String], _ index: Int, _ style: Int) -> String {
                "<row r=\"\(index)\">" + zip(cells, letters).map { text, letter in
                    text.isEmpty ? "" : "<c r=\"\(letter)\(index)\" s=\"\(style)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escape(text))</t></is></c>"
                }.joined() + "</row>"
            }
            var text = head + "<worksheet xmlns=\"\(main)\"><sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews><cols>"
            for (index, column) in sheet.columns.enumerated() { text += "<col min=\"\(index + 1)\" max=\"\(index + 1)\" width=\"\(column.width)\" customWidth=\"1\"/>" }
            text += "</cols><sheetData>" + row(sheet.columns.map { $0.title }, 1, 1)
            for (index, cells) in sheet.rows.enumerated() { text += row(cells, index + 2, 0) }
            text += "</sheetData><autoFilter ref=\"A1:\(letters.last ?? "A")\(sheet.rows.count + 1)\"/></worksheet>"
            files.append(("xl/worksheets/sheet\(number).xml", text))
        }
        return archive(files.map { ($0.name, Data($0.text.utf8)) })
    }

    /// Excel sayfa adında bazı işaretlere, 31 harften uzun ve tekrar eden ada izin vermez.
    static func names(_ wanted: [String]) -> [String] {
        var used = Set<String>()
        return wanted.map { name in
            var clean = String(name.map { "[]:*?/\\\n\r\t".contains($0) ? " " : $0 }).trimmingCharacters(in: CharacterSet(charactersIn: " '"))
            if clean.isEmpty { clean = "Wordseum" }
            func cut(_ length: Int) -> String { var text = clean; while text.utf16.count > length { text.removeLast() }; return text }
            var result = cut(31), number = 2
            while !used.insert(result.lowercased()).inserted { result = cut(27) + " \(number)"; number += 1 }
            return result
        }
    }

    static func escape(_ text: String) -> String {
        var result = "", length = 0
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars {
            // Bir hücre en çok 32.767 karakter alır.
            length += scalar.value > 0xFFFF ? 2 : 1
            if length > 32_767 { break }
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "\n", "\t": result.unicodeScalars.append(scalar)
            case _ where scalar.value < 0x20 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: continue
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    // MARK: ZIP

    private static let table: [UInt32] = (0..<256).map { start in
        (0..<8).reduce(UInt32(start)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    private static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(UInt32.max) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }

    private static func deflate(_ data: Data) -> Data? {
        var output = Data(count: data.count + 1024)
        let capacity = output.count
        let size = output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                compression_encode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, capacity, source.bindMemory(to: UInt8.self).baseAddress!, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return size == 0 ? nil : output.prefix(size)
    }

    private static func archive(_ files: [(name: String, data: Data)]) -> Data {
        var result = Data(), directory = Data()
        func add(_ value: Int, _ bytes: Int, to data: inout Data) { for index in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (8 * index))) } }
        for file in files {
            let name = Data(file.name.utf8), packed = deflate(file.data), body = packed ?? file.data, start = result.count
            // Sürüm, UTF-8 bayrağı, yöntem, saat, tarih (1 Ocak 1980), denetim toplamı ve boyutlar iki kayıtta da aynıdır.
            var common = Data()
            add(20, 2, to: &common); add(0x800, 2, to: &common); add(packed == nil ? 0 : 8, 2, to: &common); add(0, 2, to: &common); add(33, 2, to: &common)
            add(Int(checksum(file.data)), 4, to: &common); add(body.count, 4, to: &common); add(file.data.count, 4, to: &common)
            add(name.count, 2, to: &common); add(0, 2, to: &common)
            add(0x0403_4B50, 4, to: &result); result += common + name + body
            add(0x0201_4B50, 4, to: &directory); add(20, 2, to: &directory); directory += common
            add(0, 2, to: &directory); add(0, 2, to: &directory); add(0, 2, to: &directory); add(0, 4, to: &directory); add(start, 4, to: &directory)
            directory += name
        }
        let start = result.count
        result += directory
        add(0x0605_4B50, 4, to: &result); add(0, 4, to: &result); add(files.count, 2, to: &result); add(files.count, 2, to: &result)
        add(directory.count, 4, to: &result); add(start, 4, to: &result); add(0, 2, to: &result)
        return result
    }
}

extension StudyStore {
    /// Gösterilen diller ve kullanıcının kelimesi, listesi ya da işareti olan bütün diller.
    var excelDecks: [Deck] {
        decks + Deck.catalog.map(\.deck).filter { deck in
            !decks.contains(deck) && (!personalTerms(in: deck).isEmpty || preferences.lists?[deck]?.isEmpty == false)
        }
    }

    /// Her dil ayrı sayfadadır.
    func excelFile() -> Data {
        Excel.data(excelDecks.map { deck in
            let all = entries(for: deck), known = Set(all.map(\.term))
            let rest = CardList.allCases.flatMap { marked($0, in: deck) }.filter { !known.contains($0.term) }
            return excelSheet(all + rest, in: deck, name: deck.name)
        })
    }

    func excelSheet(_ entries: [VocabularyEntry], in deck: Deck, name: String) -> Excel.Sheet {
        let marks = preferences.lists?[deck] ?? [:], chinese = deck == .chinese
        var columns = [(title: String(localized: "Kelime"), width: 26)]
        if chinese { columns.append((String(localized: "Okunuş"), 20)) }
        columns += [(String(localized: "Anlam"), 46), (String(localized: "Tür"), 16), (String(localized: "Örnek"), 50), (String(localized: "Notlar"), 40),
                    (String(localized: "Liste"), 22), (String(localized: "İşaret"), 14)]
        return Excel.Sheet(name: name, columns: columns, rows: entries.map { entry in
            let mark = marks[entry.term].map { $0 == .important ? String(localized: "Yıldızlılar") : String(localized: "Kara Liste") } ?? ""
            let grammar = (entry.grammar ?? "").isEmpty ? "" : NounGender.label(entry.grammar!)
            return [entry.title] + (chinese ? [entry.pinyin ?? ""] : []) + [entry.meaning, grammar, entry.example ?? "", entry.notes ?? "", place(of: entry), mark]
        })
    }
}
