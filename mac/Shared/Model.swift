import Foundation

struct Reading: Codable, Equatable {
    let pinyin: String
    let meanings: [String]
}

struct Word: Codable, Equatable, Identifiable {
    let hanzi: String
    let level: Int
    let readings: [Reading]
    var id: String { hanzi }
    var pinyin: String {
        var seen = Set<String>()
        return readings.map(\.pinyin).filter { seen.insert($0).inserted }.joined(separator: " / ")
    }
    var english: String { readings.map { "\($0.pinyin) · \($0.meanings.joined(separator: "; "))" }.joined(separator: "\n") }
    var shortEnglish: String { readings.first?.meanings.prefix(2).joined(separator: " · ") ?? "" }
}

struct CourseWord: Codable {
    let level: Int
    let unit: Int
    let hanzi: String
    let turkish: String
}

enum MeaningLanguage: String, CaseIterable, Codable {
    case turkish = "Türkçe"
    case english = "English"
}

struct StudyState: Codable {
    var level = 1
    var progress: [Int: Int] = [:]
    var course: [CourseWord] = []
    var courseName = ""
    var language = MeaningLanguage.english
    var current: String?

    var learned: [CourseWord] {
        course.filter { $0.level <= level && $0.unit <= progress[$0.level, default: 0] }
    }
}

struct StrokeData: Codable, Equatable {
    let strokes: [String]
    let medians: [[[Double]]]
}

struct StrokeCatalog: Decodable {
    let characters: [String: StrokeData]
}

struct CharacterDiagram: Codable, Equatable {
    let hanzi: String
    let data: StrokeData
}

enum HSKBook: String, CaseIterable, Codable, Comparable {
    case one = "1", two = "2", three = "3"
    case fourA = "4A", fourB = "4B", fiveA = "5A", fiveB = "5B", sixA = "6A", sixB = "6B"
    // HSK 3.0’da kitabı henüz bölünmemiş seviyeler
    case five = "5", six = "6", seven = "7–9"

    var level: Int { rawValue.first?.wholeNumberValue ?? 1 }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Sınavın kelime listesi. Kullanıcı Çince ayarlarından seçer.
enum HSKEdition: String, Codable, CaseIterable {
    case two = "2.0", three = "3.0"

    var books: [HSKBook] {
        self == .two ? [.one, .two, .three, .fourA, .fourB, .fiveA, .fiveB, .sixA, .sixB]
            : [.one, .two, .three, .fourA, .fourB, .five, .six, .seven]
    }
    var levels: ClosedRange<Int> { self == .two ? 1...6 : 1...7 }
    func books(level: Int) -> [HSKBook] { books.filter { $0.level == min(level, levels.upperBound) } }

    /// 7, 8 ve 9 tek sınavdır, listesi de ortaktır.
    static func name(level: Int) -> String { level >= 7 ? "HSK 7–9" : "HSK \(level)" }
}

/// Bir sürümden ötekine geçince önceki seçim unutulmaz.
struct HSKChoice: Codable, Equatable {
    var range: HSKRange?
    var books: HSKBookRange?
    var units: [HSKLesson]?
}

struct HSKBookRange: Codable, Equatable {
    let start: HSKBook
    let end: HSKBook

    func contains(level: Int, lesson: HSKLesson?, edition: HSKEdition = .two) -> Bool {
        guard start <= end else { return false }
        if let lesson { return (start...end).contains(lesson.book) }
        // An unassigned word still belongs in a range covering its full exam level.
        let books = edition.books(level: level)
        return !books.isEmpty && books.allSatisfy { (start...end).contains($0) }
    }
}

struct HSKLesson: Codable, Hashable {
    let book: HSKBook
    let unit: Int

    var label: String { String(localized: "HSK \(book.rawValue) · Ünite \(unit)") }
}

struct Card: Codable, Equatable {
    let word: Word
    let courseLevel: Int
    let unit: Int
    let fullMeaning: String
    let shortMeaning: String
    let meaningLanguage: MeaningLanguage
    var diagrams: [CharacterDiagram]
    var example: String? = nil
    var notes: String? = nil
    var textbookLesson: HSKLesson? = nil
    /// Kullanıcının koyduğu liste. Hazır kelimede boştur.
    var list: String? = nil

    /// En dar yerler için: "HSK 3" veya listenin adı.
    var shortLabel: String { list.map(Deck.listName) ?? textbookLesson.map { "HSK \($0.book.rawValue)" } ?? HSKEdition.name(level: courseLevel) }
    var placeLabel: String { list.map(Deck.listName) ?? textbookLesson?.label ?? HSKEdition.name(level: courseLevel) }

    var levelLabel: String {
        guard let list, let textbookLesson else { return placeLabel }
        return Deck.listName(list) + " · " + textbookLesson.label
    }

    func withDiagrams(from strokes: [String: StrokeData]) -> Card {
        var card = self
        card.diagrams = word.hanzi.compactMap { character in
            let key = String(character)
            return strokes[key].map { CharacterDiagram(hanzi: key, data: $0) }
        }
        return card
    }
}

enum HSK {
    static let widgetKind = "HSKKart.Widget"
    static let appURL = URL(string: "hskkart://practice")!
    static let refreshURL = URL(string: "hskkart://refresh")!

    static var sharedFile: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "HSKAppGroup") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appendingPathComponent("cards-v3.json")
    }

    static func resource<T: Decodable>(_ name: String, as: T.Type) throws -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
}

enum ImportFailure: LocalizedError {
    case invalid(LocalizedStringResource)

    var errorDescription: String? {
        switch self {
        case .invalid(let message): return String(localized: message)
        }
    }
}

enum CourseImport {
    static func parse(_ source: String, catalog: [String: Word]) throws -> [CourseWord] {
        let input = source.hasPrefix("\u{FEFF}") ? String(source.dropFirst()) : source
        var rows = try csv(input)
        guard let header = rows.first?.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }),
              header == ["level", "unit", "hanzi"] || header == ["level", "unit", "hanzi", "tr"] else {
            throw ImportFailure.invalid("Başlık level,unit,hanzi veya level,unit,hanzi,tr olmalı.")
        }
        rows.removeFirst()
        var used = Set<String>()
        var result: [CourseWord] = []
        for (index, fields) in rows.enumerated() {
            let values = fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if values.allSatisfy(\.isEmpty) { continue }
            let row = index + 2
            guard values.count == header.count, let level = Int(values[0]), (1...6).contains(level),
                  let unit = Int(values[1]), (1...9999).contains(unit) else {
                throw ImportFailure.invalid("CSV kaydı \(row) için geçerli bir seviye (1–6) ve ünite (1–9999) gir.")
            }
            let hanzi = values[2]
            guard let word = catalog[hanzi] else {
                throw ImportFailure.invalid("CSV kaydı \(row) katalogda bulunamadı: \(hanzi)")
            }
            guard level >= word.level else {
                throw ImportFailure.invalid("CSV kaydı \(row): \(hanzi) ilk kez HSK \(word.level) düzeyinde geçiyor.")
            }
            guard used.insert(hanzi).inserted else {
                throw ImportFailure.invalid("CSV kaydı \(row): \(hanzi) birden fazla kez tanımlanmış. İlk öğrendiğin üniteyi bırak.")
            }
            result.append(CourseWord(level: level, unit: unit, hanzi: hanzi, turkish: values.count == 4 ? values[3] : ""))
        }
        guard !result.isEmpty else {
            throw ImportFailure.invalid("Dosyada içe aktarılacak kelime yok.")
        }
        return result
    }

    private enum FieldState { case start, unquoted, quoted, closed }

    static func csv(_ text: String) throws -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var state = FieldState.start
        func finishField() {
            row.append(field)
            field = ""
            state = .start
        }
        for character in text {
            if state == .quoted {
                if character == "\"" { state = .closed } else { field.append(character) }
                continue
            }
            switch character {
            case ",":
                finishField()
            case "\r\n", "\n", "\r":
                finishField()
                rows.append(row)
                row = []
            case "\"" where state == .start:
                state = .quoted
            case "\"" where state == .closed:
                field.append(character)
                state = .quoted
            default:
                guard state == .start || state == .unquoted, character != "\"" else {
                    throw ImportFailure.invalid("CSV kaydı \(rows.count + 1) geçersiz tırnak içeriyor.")
                }
                field.append(character)
                state = .unquoted
            }
        }
        guard state != .quoted else {
            throw ImportFailure.invalid("CSV kaydı \(rows.count + 1) kapanmamış tırnak içeriyor.")
        }
        if !row.isEmpty || state != .start {
            finishField()
            rows.append(row)
        }
        return rows
    }
}

/// Bir dil ve o dile ait kelime listesi. Ham değer arşivde saklanan Türkçe addır.
struct Deck: RawRepresentable, Hashable, Codable, Identifiable {
    let rawValue: String
    var id: String { rawValue }

    static let chinese = Deck(rawValue: "Çince")
    static let english = Deck(rawValue: "İngilizce")
    static let french = Deck(rawValue: "Fransızca")

    /// Dil seçimi yapılmamış eski arşivlerde gösterilen diller.
    static let defaults: [Deck] = [.chinese, .french, .english]
    static let personalLevel = "Kelimelerim"
    /// "Bütün listeler" seçimi.
    static let everything = "*"
    /// Çincede HSK aralığının liste seçimindeki adı.
    static let hskList = "#HSK"

    /// Birden çok liste tek alanda, satır satır saklanır. Boş küme bütün listeler demektir.
    static func selection(_ saved: String) -> Set<String> {
        saved == everything ? [] : Set(saved.components(separatedBy: "\n"))
    }

    /// Uygulamayla gelen hazır listeler.
    var builtInLists: [String] {
        self == .chinese ? [] : Self.levels
    }
    /// Avrupa dil çerçevesinin seviyeleri. Çincede yerini HSK alır.
    static let levels = ["A1", "A2", "B1", "B2", "C1", "C2"]

    static func listName(_ list: String) -> String {
        switch list {
        case everything: return String(localized: "Bütün listeler")
        case personalLevel: return String(localized: "Kelimelerim")
        case hskList: return String(localized: "HSK aralığı")
        default: return list
        }
    }

    struct Info {
        let deck: Deck
        let native: String
        /// Dilin kısa kodu. Mısır Arapçası için "arz".
        let code: String
        let voice: String
        let mark: String
    }

    var info: Info { Self.known[rawValue] ?? Info(deck: self, native: rawValue, code: "", voice: "", mark: String(rawValue.prefix(1))) }
    var isSupported: Bool { Self.known[rawValue] != nil }

    static let catalog: [Info] = [
        Info(deck: .chinese, native: "中文", code: "zh", voice: "zh-CN", mark: "中"),
        Info(deck: .english, native: "English", code: "en", voice: "en-GB", mark: "En"),
        Info(deck: .french, native: "Français", code: "fr", voice: "fr-FR", mark: "Fr"),
        Info(deck: Deck(rawValue: "Almanca"), native: "Deutsch", code: "de", voice: "de-DE", mark: "De"),
        Info(deck: Deck(rawValue: "İspanyolca"), native: "Español", code: "es", voice: "es-ES", mark: "Es"),
        Info(deck: Deck(rawValue: "İtalyanca"), native: "Italiano", code: "it", voice: "it-IT", mark: "It"),
        Info(deck: Deck(rawValue: "Mısır Arapçası"), native: "مصري", code: "arz", voice: "ar-001", mark: "ع"),
        // macOS'ta Latince ses yok, en yakını İtalyanca.
        Info(deck: Deck(rawValue: "Latince"), native: "Latina", code: "la", voice: "it-IT", mark: "La"),
        Info(deck: Deck(rawValue: "Türkçe"), native: "Türkçe", code: "tr", voice: "tr-TR", mark: "Tr")
    ]
    /// Uygulama dilindeki adı.
    var name: String { Language.name(info.code) ?? rawValue }

    private static let known = Dictionary(uniqueKeysWithValues: catalog.map { ($0.deck.rawValue, $0) })
}

struct AdvancedWord: Codable, Equatable {
    let deck: Deck
    let level: String
    let term: String
    let grammar: String
    let meaning: String
    let example: String
    var notes: String? = nil
}

extension AdvancedWord {
    func moved(to list: String) -> AdvancedWord {
        AdvancedWord(deck: deck, level: list, term: term, grammar: grammar, meaning: meaning, example: example, notes: notes)
    }
}

enum FrenchGender: Equatable {
    case masculine, feminine, both
}

extension AdvancedWord {
    private var explicitFrenchArticle: FrenchGender? {
        let name = term.lowercased()
        if name.hasPrefix("le ") || name.hasPrefix("un ") { return .masculine }
        if name.hasPrefix("la ") || name.hasPrefix("une ") { return .feminine }
        return nil
    }

    var frenchGender: FrenchGender? {
        guard deck == .french else { return nil }
        let tokens = (grammar + " " + (term.components(separatedBy: "\n").dropFirst().first ?? ""))
            .lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        let masculine = tokens.contains { ["m", "masculin", "eril"].contains($0) }
        let feminine = tokens.contains { ["f", "féminin", "dişil"].contains($0) }
        if masculine && feminine { return .both }
        if masculine { return .masculine }
        if feminine { return .feminine }
        if let explicitFrenchArticle { return explicitFrenchArticle }
        switch term.lowercased().replacingOccurrences(of: "’", with: "'") {
        case "l'écart", "l'illogisme", "l'apogée", "l'édifice",
             "fainéant", "grincheux", "suppléant", "vagabond":
            return .masculine
        case "boudeur / boudeuse", "dégueulasse":
            return .both
        default:
            return nil
        }
    }

    // Some imported adjective cards have no part-of-speech label.
    private static let adjectivePairsWithoutGrammar: Set<String> = [
        "péjoratif / péjorative", "pédant / pédante", "épais / épaisse", "fin / fine",
        "ténébreux / ténébreuse", "tumultueux / tumultueuse", "somptueux / somptueuse",
        "fabuleux / fabuleuse", "étourdi / étourdie"
    ]

    private var isFrenchAdjective: Bool {
        deck == .french && (grammar.lowercased().hasPrefix("adj") || grammar.hasPrefix("sıfat")
            || Self.adjectivePairsWithoutGrammar.contains(term)
            || Self.masculineAdjectiveForms.contains(term)
            || ["décoiffée", "tacite", "incontournable", "morose", "vestimentaire",
                "amer / piquant / épicé / âpre"].contains(term))
            && !["vague", "boudeur / boudeuse"].contains(term)
    }

    var frenchTermParts: [(text: String, gender: FrenchGender?)] {
        guard deck == .french else { return [(term, nil)] }
        let text = displayTerm
        if isFrenchAdjective || term == "boudeur / boudeuse" {
            let separator = text.contains(" / ") ? " / " : ", "
            let forms = text.components(separatedBy: separator)
            if term == "amer / piquant / épicé / âpre" {
                return [("amer / piquant / épicé", .masculine), (" / ", nil), ("âpre", .both)]
            }
            if forms.count == 2 || term == "ledit / ladite / lesdits / lesdites" {
                return forms.enumerated().flatMap { index, form -> [(String, FrenchGender?)] in
                    let part: (String, FrenchGender?) = (form, index.isMultiple(of: 2) ? .masculine : .feminine)
                    return index == 0 ? [part] : [(separator, nil), part]
                }
            }
            if ["étroite", "décoiffée"].contains(term) { return [(text, .feminine)] }
            if Self.masculineAdjectiveForms.contains(term) { return [(text, .masculine)] }
            return [(text, .both)]
        }
        return [(text, frenchGender)]
    }

    private static let masculineAdjectiveForms: Set<String> = [
        "sous-jacent", "lénifiant", "inchoatif", "consubstantiel", "assoupi", "gêné",
        "tortillant", "épris (de)", "creux", "fainéant", "grincheux", "acquis",
        "broussailleux", "décisif", "démesuré", "approbateur", "coquin", "hardi",
        "marrant", "natal", "instructif", "fulgurant", "lointain", "ambigu(adj.)",
        "convoité", "effrayant", "ravi", "brumeux", "serré"
    ]

    var displayTerm: String {
        guard deck == .french else {
            // "isim, eril / dişil": el / la artista
            guard grammar.hasPrefix("isim, "), grammar.contains(" / ") else { return term }
            let kinds = grammar.dropFirst(6).components(separatedBy: " · ")[0].components(separatedBy: " / ").compactMap(NounGender.init)
            return Articles.choices(for: deck).filter { kinds.contains($0.gender) }.map(\.label).joined(separator: " / ") + " " + term
        }
        guard !isFrenchAdjective, let gender = frenchGender else { return term }
        let noun = term.components(separatedBy: "\n").first ?? term
        let name = noun.lowercased()
        let articles = ["le ", "la ", "les ", "l'", "l’", "un ", "une ", "des "]
        if articles.contains(where: { name.hasPrefix($0) }) { return noun }
        if grammar.range(of: #"\bpl\b"#, options: .regularExpression) != nil { return "les " + noun }
        if name == "boudeur / boudeuse" { return "le boudeur / la boudeuse" }
        if let first = name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "fr")).first,
           "aeiouœæ".contains(first) {
            return "l’" + noun
        }
        switch gender {
        case .masculine: return "le " + noun
        case .feminine: return "la " + noun
        case .both: return "le / la " + noun
        }
    }
}

enum CardList: String, CaseIterable, Codable {
    case important = "Önemli"
    case known = "Bilinenler"
}

struct HSKRange: Codable, Equatable {
    let start: Int
    let end: Int

    func contains(_ level: Int) -> Bool { level >= start && level <= end }
}

/// Dil kodlarıyla ilgili ortak işler.
enum Language {
    static let system = "system"
    static let own = "own"
    /// Uygulamanın kendi yazılarının dilleri.
    static let interface = [("tr", "Türkçe"), ("en", "English"), ("fr", "Français"), ("de", "Deutsch"), ("es", "Español"), ("it", "Italiano"),
                            ("zh-Hans", "中文"), ("ar", "العربية"), ("la", "Latina")]

    /// Uygulamanın diline göre dil adı: de → Almanca
    static func name(_ code: String) -> String? {
        if let deck = Deck.catalog.first(where: { $0.code == code })?.deck { return Bundle.main.localizedString(forKey: deck.rawValue, value: nil, table: nil) }
        let locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "tr")
        return locale.localizedString(forLanguageCode: code).map { $0.prefix(1).capitalized(with: locale) + $0.dropFirst() }
    }

    /// Mac'in dili. Uygulama için ayrı seçilen dil bunu değiştirmez.
    static var systemCode: String {
        let all = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Locale(identifier: all?.first ?? Locale.preferredLanguages.first ?? "en").language.languageCode?.identifier ?? "en"
    }

    /// Dil tanıma ve çeviri Mısır Arapçasını ayrı bilmez.
    static func general(_ code: String) -> String { code == "arz" ? "ar" : code == "zh" ? "zh-Hans" : code }
}

/// Bir dilin kendi ayarları.
struct DeckSettings: Codable, Equatable {
    /// Anlamların dili: "system", "own" (kendi dilinde) veya dil kodu.
    var meaning = Language.system
    /// Kullanıcının oluşturduğu listeler.
    var lists = [Deck.personalLevel]
    /// Ekran görüntüsünden otomatik gelenlerin gideceği liste.
    var intake = Deck.personalLevel
    /// Kartlarda gösterilen listeler, bkz. Deck.selection. Boşsa hepsi.
    var shown: String?
    var usesDictionary = true
}

/// Paylaş menüsünün bir dil için bilmesi gerekenler.
struct DeckChoice: Codable, Equatable {
    var lists = [Deck.personalLevel]
    var intake = Deck.personalLevel
    var meaning = Language.systemCode
    var usesDictionary = true
}

struct DeckPreferences: Codable {
    var english = Deck.everything
    var french = Deck.everything
    var daily = true
    var calendar = Calendar.current
    var positions: [String: Rotation] = [:]

    var chineseCatalog: Bool?
    var hskRange: HSKRange?
    var hskBookRange: HSKBookRange?
    /// Boşsa HSK 2.0.
    var hskEdition: HSKEdition?
    /// Kartlara girecek üniteler. Boşsa aralığın tamamı.
    var hskUnits: [HSKLesson]?
    var hskOther: HSKChoice?
    var chineseSeed: UInt64?
    var chineseScope: String?
    var chineseExcluded: [String]?
    var chineseAvoidFirst: String?
    // Optional for preferences saved before lists were introduced.
    var lists: [Deck: [String: CardList]]?
    var customWords: [AdvancedWord]?
    var advancedSeed: UInt64?
    var chineseWords: [VocabularyEntry]?
    var rpResults: [String: RPResult]?
    var rpVoice: String?
    var vocabularyReviews: [String: VocabularyReview]?
    /// Gösterilen diller, sırasıyla. Listeden çıkan dilin kelimeleri silinmez.
    var decks: [Deck]?
    var deckSettings: [String: DeckSettings]?
    var didSetUp: Bool?

    func settings(for deck: Deck) -> DeckSettings { deckSettings?[deck.rawValue] ?? DeckSettings() }

    /// Hazır listeler ve kullanıcının listeleri.
    func collections(for deck: Deck) -> [String] { deck.builtInLists + settings(for: deck).lists }

    /// Anlamların gerçek dil kodu.
    func meaningCode(for deck: Deck) -> String {
        switch settings(for: deck).meaning {
        case Language.system: return Language.systemCode
        case Language.own: return deck.info.code
        case let code: return code
        }
    }

    func choice(for deck: Deck) -> DeckChoice {
        let settings = settings(for: deck)
        return DeckChoice(lists: collections(for: deck), intake: settings.intake, meaning: meaningCode(for: deck), usesDictionary: settings.usesDictionary)
    }

    var activeDecks: [Deck] {
        let chosen = (decks ?? Deck.defaults).filter(\.isSupported)
        return chosen.isEmpty ? Deck.defaults : chosen
    }

    func level(for deck: Deck) -> String {
        switch deck {
        case .chinese: return ""
        case .english: return english
        case .french: return french
        default: return settings(for: deck).shown ?? Deck.everything
        }
    }

    func words(in list: CardList, deck: Deck) -> [String] {
        (lists?[deck] ?? [:]).filter { $0.value == list }.keys.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }

    func key(for deck: Deck) -> String {
        deck.rawValue + level(for: deck)
    }
}

struct Rotation: Codable {
    var day: Int
    var index: Int

    static func day(at date: Date, calendar: Calendar) -> Int {
        calendar.ordinality(of: .day, in: .era, for: calendar.startOfDay(for: date)) ?? 0
    }

    func position(count: Int, today: Int, daily: Bool) -> Int {
        absolutePosition(today: today, daily: daily) % count
    }

    func absolutePosition(today: Int, daily: Bool) -> Int {
        index + (daily ? max(0, today - day) : 0)
    }
}

enum PriorityRotation {
    static func bonusCount(total: Int, priority: Int) -> Int {
        guard priority > 0, total > 1 else { return 0 }
        return max(priority, total / 5)
    }

    static func round<T: Equatable>(_ pool: [T], important: (T) -> Bool) -> [T] {
        let priority = pool.filter(important)
        let count = bonusCount(total: pool.count, priority: priority.count)
        guard count > 0 else { return pool }
        var bonuses: [Int: T] = [:]
        for index in 0..<count {
            let card = priority[index % priority.count]
            let start = (index + 1) * pool.count / count - 1
            if let slot = (0..<pool.count).lazy.map({ (start + $0) % pool.count }).first(where: {
                bonuses[$0] == nil && pool[$0] != card && pool[($0 + 1) % pool.count] != card
            }) {
                bonuses[slot] = card
            }
        }
        return pool.enumerated().flatMap { index, card in
            bonuses[index].map { [card, $0] } ?? [card]
        }
    }
}

// The seed and absolute position identify the same bag in the app and widget.
struct ChineseRotation: Codable {
    let seed: UInt64
    var avoidFirst: String? = nil

    func window(_ pool: [Card], start: Int, length: Int) -> [Card] {
        guard !pool.isEmpty, length > 0 else { return [] }
        var roundNumber = max(0, start) / pool.count
        var offset = max(0, start) % pool.count
        var result: [Card] = []
        while result.count < length {
            // Two cards must alternate. Larger bags preserve the shuffled tail
            // so a later round can recover its predecessor without replaying history.
            let number = pool.count == 2 ? 0 : roundNumber
            var round = shuffled(pool, round: number)
            let previous = number == 0 ? avoidFirst : shuffled(pool, round: number - 1).last?.word.id
            if round.count > 1, round[0].word.id == previous {
                round.swapAt(0, 1)
            }
            result.append(contentsOf: round.dropFirst(offset).prefix(length - result.count))
            roundNumber += 1
            offset = 0
        }
        return result
    }

    private func shuffled(_ pool: [Card], round: Int) -> [Card] {
        var random = RoundRandom(state: seed &+ UInt64(round) &* 0x9E3779B97F4A7C15)
        random = RoundRandom(state: random.next())
        return pool.shuffled(using: &random)
    }
}

// SplitMix64
struct RoundRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58476D1CE4E5B9
        value = (value ^ (value >> 27)) &* 0x94D049BB133111EB
        return value ^ (value >> 31)
    }
}

struct DisplayCard: Equatable {
    var chinese: Card?
    var english: AdvancedWord?
    var french: AdvancedWord?
    var others: [String: AdvancedWord] = [:]
    var decks: [Deck] = Deck.defaults

    func word(for deck: Deck) -> AdvancedWord? {
        switch deck {
        case .chinese: return nil
        case .english: return english
        case .french: return french
        default: return others[deck.rawValue]
        }
    }

    /// Ekranda görünen, artikelli hali.
    func title(for deck: Deck) -> String? {
        deck == .chinese ? chinese?.word.hanzi : word(for: deck)?.displayTerm
    }

    func term(for deck: Deck) -> String? {
        deck == .chinese ? chinese?.word.hanzi : word(for: deck)?.term
    }
}

struct WidgetCards: Codable {
    let start: Date
    let daily: Bool
    let calendar: Calendar
    let chinese: [Card]
    var english: [AdvancedWord]
    var french: [AdvancedWord]
    // Optional so the widget can still open the previous version's snapshot.
    var chineseRotation: ChineseRotation? = nil
    var chinesePosition: Int? = nil
    var others: [String: [AdvancedWord]]? = nil
    var decks: [Deck]? = nil
    var choices: [String: DeckChoice]? = nil

    func display(on date: Date, strokes: [String: StrokeData] = [:]) -> DisplayCard {
        displays(starting: date, length: 1, strokes: strokes)[0]
    }

    func displays(starting date: Date, length: Int, strokes: [String: StrokeData]) -> [DisplayCard] {
        let elapsed = offset(on: date)
        let cards = chineseRotation?.window(chinese, start: (chinesePosition ?? 0) + elapsed, length: length)
        return (0..<length).map { index in
            let offset = elapsed + (daily ? index : 0)
            let card: Card?
            if let cards {
                card = item(in: cards, offset: daily ? index : 0, repeats: false)?.withDiagrams(from: strokes)
            } else {
                card = item(in: chinese, offset: offset, repeats: false)
            }
            return DisplayCard(chinese: card,
                               english: item(in: english, offset: offset, repeats: true),
                               french: item(in: french, offset: offset, repeats: true),
                               others: (others ?? [:]).compactMapValues { item(in: $0, offset: offset, repeats: true) },
                               decks: decks ?? Deck.defaults)
        }
    }

    /// `start` gününden bu yana geçen gün.
    func offset(on date: Date) -> Int {
        daily ? max(0, calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0) : 0
    }

    func words(for deck: Deck) -> [AdvancedWord] {
        switch deck {
        case .chinese: return []
        case .english: return english
        case .french: return french
        default: return others?[deck.rawValue] ?? []
        }
    }

    private func item<T>(in cards: [T], offset: Int, repeats: Bool) -> T? {
        guard !cards.isEmpty else { return nil }
        return cards[repeats ? offset % cards.count : min(offset, cards.count - 1)]
    }
}

struct RPResult: Codable, Equatable {
    var correct = 0
    var attempts = 0
    var lastReviewed: Date
}

struct VocabularyEntry: Codable, Equatable {
    let deck: Deck
    var level: String?
    let term: String
    var pinyin: String?
    var grammar: String?
    let meaning: String
    var example: String?
    var notes: String?
    /// Çince kelimenin kullanıcı listesi. Diğer dillerde `level` liste adıdır.
    var list: String?

    /// Kart görünümü: artikel ve cinsiyet rengi buradan gelir.
    var word: AdvancedWord {
        AdvancedWord(deck: deck, level: level ?? "", term: term, grammar: grammar ?? "", meaning: meaning, example: example ?? "", notes: notes)
    }
    /// İlk satır, artikeliyle.
    var title: String { word.displayTerm.components(separatedBy: .newlines)[0] }

    static let columns = ["deck", "level", "term", "pinyin", "grammar", "meaning", "example", "notes"]

    static func parseCSV(_ data: Data) throws -> [Self] {
        guard let source = String(data: data, encoding: .utf8) else {
            throw ImportFailure.invalid("CSV dosyası UTF-8 olmalı.")
        }
        let text = source.hasPrefix("\u{FEFF}") ? String(source.dropFirst()) : source
        let rows = try CourseImport.csv(text)
        guard rows.first == columns else {
            throw ImportFailure.invalid("CSV başlıkları: \(columns.joined(separator: ","))")
        }
        return try rows.dropFirst().filter { !$0.allSatisfy(\.isEmpty) }.map { row in
            guard row.count == columns.count, case let deck = Deck(rawValue: row[0]), deck.isSupported else {
                throw ImportFailure.invalid("CSV kaydında sekiz sütun ve geçerli bir dil olmalı.")
            }
            return Self(deck: deck, level: row[1], term: row[2], pinyin: row[3],
                        grammar: row[4], meaning: row[5], example: row[6], notes: row[7])
        }
    }

    static func csv(_ entries: [Self]) -> Data {
        var rows = [columns.joined(separator: ",")]
        for entry in entries {
            let fields = [entry.deck.rawValue, entry.level ?? "", entry.term, entry.pinyin ?? "",
                          entry.grammar ?? "", entry.meaning, entry.example ?? "", entry.notes ?? ""]
            rows.append(fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
    }

    var key: String {
        deck.rawValue + ":" + term.folding(options: [.caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .precomposedStringWithCanonicalMapping
    }
}

struct VocabularyUpdate: Codable {
    let version: Int
    let entries: [VocabularyEntry]
}

struct LocalArchive: Codable {
    let version: Int
    let study: StudyState
    let preferences: DeckPreferences
    let hsk: [Word]
    let advanced: [AdvancedWord]
    /// Arşivi son yazan uygulama sürümü. 3.6’dan önce yoktu.
    var app: String?
}

struct VocabularyReview: Codable, Equatable {
    let deck: Deck
    let term: String
    let due: Date
    let interval: Int
    let attempts: Int

    func scheduled(remembered: Bool, at date: Date, calendar: Calendar) -> Self {
        let days = remembered ? min(90, max(1, interval * 2)) : 0
        let next = days == 0 ? date.addingTimeInterval(600) : (calendar.date(byAdding: .day, value: days, to: date) ?? date)
        return Self(deck: deck, term: term, due: next, interval: days, attempts: attempts + 1)
    }
}
