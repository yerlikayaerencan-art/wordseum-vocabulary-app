import Foundation

/// Vikisözlük'ten bir kelimenin anlamları. Her dil kendi veya başka bir dildeki sözlükle eşleşir.
struct Definitions: Equatable {
    var items: [String]
    /// Anlamların yazıldığı dil. İstenen dilde madde yoksa İngilizce olabilir.
    var language: String
    var url: URL
}

/// Hazır listelerdeki kelimelerin uygulamayla gelen anlamları. İnternet gerekmez.
enum BundledMeanings {
    /// meanings-<dil>.tsv dosyasındaki sütunlar, bkz. Tools/make-meanings.py
    static let languages = ["tr", "en", "fr", "de", "es", "it", "zh", "arz", "la"]
    /// Bu dillerin Vikisözlük sürümü bütünüyle tarandı. Burada yoksa internette de yoktur.
    static let complete: Set<String> = ["tr", "en", "fr"]

    static func load(_ code: String) -> [String: Substring] {
        guard let url = Bundle.main.url(forResource: "meanings-\(code)", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var lines: [String: Substring] = [:]
        for line in text.split(separator: "\n") {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            lines[String(line[..<tab])] = line[line.index(after: tab)...]
        }
        return lines
    }

    static func cell(_ line: Substring, language: String) -> String? {
        guard let column = languages.firstIndex(of: language == "ar" ? "arz" : language) else { return nil }
        let cells = line.split(separator: "\t", maxSplits: column + 1, omittingEmptySubsequences: false)
        return cells.count > column && !cells[column].isEmpty ? String(cells[column]) : nil
    }
}

/// Sözlük "çok sık soruyorsun" dedi.
struct DictionaryBusy: Error { let seconds: Double }

actor WordDictionary {
    static let shared = WordDictionary()
    private var cache: [String: Definitions] = [:]

    /// Önce istenen dildeki Vikisözlük'e, orada yoksa en geniş olan İngilizcesine bakar.
    func lookup(_ term: String, code: String, meaning: String) async throws -> Definitions? {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, term.count <= 80, !code.isEmpty else { return nil }
        let key = [term, code, meaning].joined(separator: "|")
        if let saved = cache[key] { return saved }
        let edition = Self.edition(meaning)
        for host in edition == "en" ? ["en"] : [edition, "en"] {
            var spellings = [term]
            let lower = term.lowercased(with: Locale(identifier: code))
            if lower != term { spellings.append(lower) }
            for spelling in spellings {
                guard let html = try await page(spelling, host: host) else { continue }
                let items = Self.parse(html, code: code, edition: host)
                guard !items.isEmpty, let url = Self.link(spelling, host: host) else { continue }
                let found = Definitions(items: items, language: host == edition ? meaning : "en", url: url)
                if cache.count > 300 { cache.removeAll() }
                cache[key] = found
                return found
            }
        }
        return nil
    }

    /// Mısır Arapçasının ve Norveççenin ayrı Vikisözlük adresi yok.
    private static func edition(_ code: String) -> String {
        switch code {
        case "arz": return "ar"
        case "nb": return "no"
        case "": return "en"
        default: return code
        }
    }

    private static func link(_ term: String, host: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host + ".wiktionary.org"
        parts.path = "/wiki/" + term.replacingOccurrences(of: " ", with: "_")
        return parts.url
    }

    /// Çerez, önbellek ve kimlik bilgisi diske yazılmaz, sunucunun çerezi kabul edilmez.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpCookieStorage = nil
        settings.httpShouldSetCookies = false
        settings.httpCookieAcceptPolicy = .never
        settings.urlCredentialStorage = nil
        return URLSession(configuration: settings)
    }()

    private func page(_ term: String, host: String) async throws -> String? {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host + ".wiktionary.org"
        parts.path = "/w/api.php"
        parts.queryItems = ["action": "parse", "prop": "text", "redirects": "1", "format": "json", "formatversion": "2",
                            "disablelimitreport": "1", "disableeditsection": "1", "page": term].map(URLQueryItem.init)
        // Bağlantıdaki + işareti sunucuda boşluk sayılır.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.setValue("VocabularyApp/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await Self.session.data(for: request)
        let http = response as? HTTPURLResponse
        // Vikisözlük dakikada sınırlı sayıda soruya cevap verir ve ne kadar beklenmesi gerektiğini söyler.
        if http?.statusCode == 429 { throw DictionaryBusy(seconds: Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30) }
        guard http?.statusCode == 200 else { throw URLError(.badServerResponse) }
        struct Reply: Decodable { struct Page: Decodable { let text: String }; let parse: Page? }
        return try JSONDecoder().decode(Reply.self, from: data).parse?.text
    }

    // MARK: Sayfadan anlamları ayırma

    static func parse(_ html: String, code: String, edition: String) -> [String] {
        guard let document = try? XMLDocument(xmlString: "<html><head><meta charset=\"utf-8\"/></head><body>\(html)</body></html>", options: [.documentTidyHTML, .nodeLoadExternalEntitiesNever]),
              let nodes = try? document.nodes(forXPath: "//h1|//h2|//ol|//dl|//p") else { return [] }
        for names in headings(code, edition: edition) {
            var active = false, meanings = false
            var items: [String] = []
            for case let node as XMLElement in nodes {
                switch node.name {
                // Portekizce sürümde dil adı yalnız en üst başlıkta durur.
                case "h2" where edition == "pt": break
                case "h1", "h2":
                    if active, !items.isEmpty { return items }
                    active = matches(text(node), names)
                    meanings = false
                case "p":
                    let label = text(node).lowercased()
                    if label.hasSuffix(":"), label.count < 40 { meanings = label.hasPrefix("bedeutungen") }
                case "ol" where active && !isNested(node) && items.count < 6:
                    items += (node.children ?? []).filter { $0.name == "li" }.map(text)
                case "dl" where active && edition == "pl" && node.children?.first?.name == "dt":
                    meanings = node.children?.first.map(text)?.lowercased().hasPrefix("znaczenia") == true
                case "dl" where active && !isNested(node) && items.count < 6:
                    items += numbered(node, edition: edition, inMeanings: meanings)
                default: break
                }
                items = items.filter { $0.contains(where: \.isLetter) }
                if items.count >= 6 { return Array(items.prefix(6)) }
            }
            if !items.isEmpty { return items }
        }
        return []
    }

    /// Almanca, İspanyolca ve Lehçe sürümler anlamları numaralı liste yerine tanım listesiyle yazar.
    private static func numbered(_ list: XMLElement, edition: String, inMeanings: Bool) -> [String] {
        let children = (list.children ?? []).compactMap { $0 as? XMLElement }
        switch edition {
        case "de", "pl":
            guard inMeanings else { return [] }
            return children.filter { $0.name == "dd" }.map(text).map {
                $0.replacingOccurrences(of: #"^[\[(][\d.,–\-a-z ]+[\])]\s*"#, with: "", options: .regularExpression)
            }
        case "es":
            guard let first = children.first, first.name == "dt", text(first).first?.isNumber == true else { return [] }
            return children.filter { $0.name == "dd" }.prefix(1).map(text)
        default: return []
        }
    }

    private static func isNested(_ node: XMLNode) -> Bool {
        var parent = node.parent
        while let current = parent {
            if ["li", "ol", "ul", "dd", "table"].contains(current.name ?? "") { return true }
            parent = current.parent
        }
        return (node as? XMLElement)?.attribute(forName: "class")?.stringValue?.contains("references") == true
    }

    private static let skipped: Set<String> = ["style", "script", "sup", "ul", "ol", "dl", "table", "figure", "link"]

    private static func text(_ node: XMLNode) -> String {
        func collect(_ node: XMLNode) -> String {
            if node.kind == .text { return node.stringValue ?? "" }
            guard let element = node as? XMLElement else { return "" }
            if skipped.contains(element.name ?? "") { return "" }
            let kind = element.attribute(forName: "class")?.stringValue ?? ""
            if ["nyms", "HQToggle", "citation", "example", "exemple", "mw-editsection", "noprint", "maintenance"].contains(where: kind.contains) { return "" }
            if element.attribute(forName: "style")?.stringValue?.replacingOccurrences(of: " ", with: "").contains("display:none") == true { return "" }
            return (element.children ?? []).map(collect).joined()
        }
        return (node.children ?? []).map(collect).joined()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+([.,;:)])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Sürümlerin bölüm başlıkları. Her grup sırayla denenir.
    private static func headings(_ code: String, edition: String) -> [[String]] {
        let locale = Locale(identifier: edition)
        func names(_ code: String) -> [String] {
            var all = [locale.localizedString(forLanguageCode: code), locale.localizedString(forIdentifier: code)].compactMap { $0 }
            if edition == "zh" { all += all.compactMap { $0.applyingTransform(StringTransform("Hans-Hant"), reverse: false) } }
            // Vikisözlük'ün macOS'tan ayrı yazdığı adlar.
            all += extra[edition + ":" + code] ?? []
            return all.map(fold)
        }
        if code == "arz" { return [names("arz"), names("ar")] }
        if code == "nb" { return [names("nb"), names("no")] }
        return [names(code)]
    }

    private static let extra = ["zh:zh": ["漢語", "汉语"], "ja:zh": ["中国語"], "nl:zh": ["Chinees"], "tr:arz": ["Mısır Arapçası"],
                                "fr:arz": ["Arabe égyptien"], "id:id": ["bahasa Indonesia"],
                                // macOS Latince dil adı bilmez.
                                "la:zh": ["sinice", "lingua sinica"], "la:en": ["anglice", "lingua anglica"], "la:fr": ["francogallice", "francice", "lingua francogallica"], "la:de": ["germanice", "theodisce", "lingua germanica"], "la:es": ["hispanice", "lingua hispanica"], "la:it": ["italice", "italiane", "lingua italiana"], "la:arz": ["arabice", "lingua arabica"], "la:la": ["latine", "lingua latina"], "la:tr": ["turcice", "lingua turcica"]]

    private static func matches(_ heading: String, _ names: [String]) -> Bool {
        let heading = fold(heading)
        // "Sehnsucht (Deutsch)", "huis (język niderlandzki)"
        let inside = heading.range(of: #"\(([^)]*)\)$"#, options: .regularExpression).map { String(heading[$0].dropFirst().dropLast()) }
        return names.contains { name in
            heading == name || inside.map { $0 == name || $0.split(separator: " ").contains(Substring(name)) } == true
        }
    }

    private static func fold(_ text: String) -> String {
        let text = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["ال", "ภาษา"] where text.hasPrefix(prefix) { return String(text.dropFirst(prefix.count)) }
        return text
    }
}
