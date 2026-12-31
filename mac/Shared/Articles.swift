import CoreServices
import Foundation
import NaturalLanguage

enum NounGender: String, Codable, CaseIterable {
    case masculine = "eril", feminine = "dişil", neuter = "nötr"

    /// Kayıtta Türkçe duran "isim, eril" bilgisini uygulama dilinde gösterir.
    static func label(_ grammar: String) -> String {
        let names = ["isim": String(localized: "isim"), "eril": String(localized: "eril"), "dişil": String(localized: "dişil"),
                     "nötr": String(localized: "nötr"), "fiil": String(localized: "fiil"),
                     "sıfat": String(localized: "sıfat"), "zarf": String(localized: "zarf"), "zamir": String(localized: "zamir"),
                     "edat": String(localized: "edat"), "bağlaç": String(localized: "bağlaç"), "sayı": String(localized: "sayı"),
                     "ünlem": String(localized: "ünlem"), "belirleyici": String(localized: "belirleyici")]
        let words = grammar.components(separatedBy: CharacterSet(charactersIn: ",/·")).map { $0.trimmingCharacters(in: .whitespaces) }
        guard words.allSatisfy({ names[$0] != nil }) else { return grammar }
        return words.reduce(grammar) { text, word in
            text.replacingOccurrences(of: "(?<!\\p{L})\(word)(?!\\p{L})", with: names[word]!, options: .regularExpression)
        }
    }
}

/// Artikelli dillerde ismin artikelini bulur. Kesin kanıt yoksa kullanıcıya sorulur.
enum Articles {
    struct Choice: Hashable {
        let label: String
        let gender: NounGender
    }

    static func choices(for deck: Deck?) -> [Choice] {
        switch deck?.info.code {
        case "de": return [.init(label: "der", gender: .masculine), .init(label: "die", gender: .feminine), .init(label: "das", gender: .neuter)]
        case "fr": return [.init(label: "le", gender: .masculine), .init(label: "la", gender: .feminine)]
        case "es": return [.init(label: "el", gender: .masculine), .init(label: "la", gender: .feminine)]
        case "it": return [.init(label: "il", gender: .masculine), .init(label: "la", gender: .feminine)]
        default: return []
        }
    }

    // MARK: Artikeli isme ekleme ve ayırma

    static func title(_ noun: String, gender: NounGender, deck: Deck) -> String {
        guard let article = choices(for: deck).first(where: { $0.gender == gender })?.label else { return noun }
        let plain = fold(noun)
        let vowel = plain.first.map { "aeiouœæ".contains($0) } ?? false
        switch deck.info.code {
        case "fr":
            let silent = plain.hasPrefix("h") && !aspirated.contains { plain.hasPrefix($0) }
            if vowel || silent { return "l’" + noun }
        case "it":
            if vowel { return "l’" + noun }
            if gender == .masculine, plain.range(of: "^(s[^aeiou]|z|gn|ps|pn|x|y)", options: .regularExpression) != nil { return "lo " + noun }
        case "es":
            // Vurgulu a ile başlayan dişil isimler: el agua
            if gender == .feminine, stressedA.contains(plain) { return "el " + noun }
        default: break
        }
        return article + " " + noun
    }

    private static let aspirated = ["hach", "hain", "hall", "halt", "hamac", "hameau", "hamster", "hanche", "handicap", "hangar", "harc", "haricot", "harnais",
                                    "harpe", "hasard", "hate", "hauss", "haut", "havre", "heros", "heurt", "hibou", "hierarchie", "hockey", "homard",
                                    "honte", "hoquet", "hors", "hotte", "housse", "hublot", "huit", "hurl", "hutte", "hernie", "herisson", "hetre"]
    private static let stressedA: Set<String> = ["agua", "aguila", "alma", "arma", "ala", "aula", "hambre", "area", "ama", "hacha", "hada", "habla",
                                                 "alba", "ancla", "ave", "haba", "arca", "acta", "asma", "aspa", "ansia", "haya"]

    /// "die Katze" → Katze, dişil. Artikel cinsiyeti göstermiyorsa (l’, ein) cinsiyet boş kalır.
    static func split(_ term: String, deck: Deck) -> (noun: String, gender: NounGender?, hadArticle: Bool) {
        let text = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !choices(for: deck).isEmpty else { return (text, nil, false) }
        // "el / la artista" iki cinsiyetlidir.
        let labels = choices(for: deck).map(\.label).joined(separator: "|")
        if let both = text.range(of: "^(\(labels))( / (\(labels)))+ ", options: .regularExpression) { return (String(text[both.upperBound...]), nil, true) }
        let lower = text.lowercased()
        var known: [(String, NounGender?)] = choices(for: deck).map { ($0.label + " ", $0.gender) }
        switch deck.info.code {
        case "de": known += [("ein ", nil), ("eine ", .feminine)]
        case "fr": known += [("un ", .masculine), ("une ", .feminine), ("l'", nil), ("l’", nil), ("les ", nil), ("des ", nil)]
        case "es": known += [("un ", .masculine), ("una ", .feminine), ("los ", nil), ("las ", nil)]
        case "it": known += [("lo ", .masculine), ("un ", .masculine), ("uno ", .masculine), ("una ", .feminine), ("un'", .feminine), ("un’", .feminine), ("l'", nil), ("l’", nil)]
        default: break
        }
        for (prefix, gender) in known where lower.hasPrefix(prefix) && text.count > prefix.count {
            let noun = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            let isStressed = deck.info.code == "es" && stressedA.contains(fold(noun))
            return (noun, isStressed ? .feminine : gender, true)
        }
        return (text, nil, false)
    }

    // MARK: Artikeli bulma

    /// Kelime isimse cinsiyetini doldurur. `isGuess` olan sonuç kullanıcıya onaylatılır.
    static func fill(_ draft: inout CaptureDraft) {
        draft.gender = nil
        draft.isNoun = nil
        draft.isArticleGuess = nil
        guard let deck = draft.deck, !choices(for: deck).isEmpty, !draft.term.isEmpty else { return }
        let parts = split(draft.term, deck: deck)
        draft.term = parts.noun
        if parts.hadArticle { draft.isNoun = true }
        if let gender = parts.gender { draft.gender = gender; return }

        let word = parts.noun
        let definition = dictionary(word)
        let lines = draft.text.components(separatedBy: .newlines)
        let labels = lines.filter { !CaptureReader.isSentence($0) && ($0.contains(word) || $0.range(of: nounMark, options: [.regularExpression, .caseInsensitive]) != nil) } + [definition]
        let isSingle = !word.contains(where: \.isWhitespace)

        if draft.isNoun == nil {
            let marked = labels.joined(separator: "\n")
            let saysNoun = marked.range(of: nounMark, options: [.regularExpression, .caseInsensitive]) != nil
            let saysOther = marked.range(of: otherMark, options: [.regularExpression, .caseInsensitive]) != nil
            if deck.info.code == "de" { draft.isNoun = isSingle && word.first?.isUppercase == true }
            else if saysNoun != saysOther { draft.isNoun = saysNoun }
            else if !isSingle { draft.isNoun = false }
            else { draft.isNoun = tagged(word, in: draft.example, code: deck.info.code) }
        }
        guard draft.isNoun != false else { return }

        var found = Set(labels.compactMap(labelGender))
        if deck.info.code == "de" {
            for line in lines + [definition] {
                if let match = capture("\\b\(NSRegularExpression.escapedPattern(for: word)),? ?(der|die|das)\\b(?! \\p{Lu})", in: line) {
                    found.formUnion(choices(for: deck).filter { $0.label == match }.map(\.gender))
                }
            }
        }
        // Dilin cinsiyetleri dışındaki etiketler sayılmaz.
        found.formIntersection(choices(for: deck).map(\.gender))
        if found.isEmpty { found = context(word, in: draft.text + "\n" + draft.example, code: deck.info.code) }
        if found.count == 1 { draft.gender = found.first; draft.isNoun = true; return }
        if found.count > 1 { return }
        if let ending = ending(word, code: deck.info.code) {
            draft.gender = ending.gender
            draft.isArticleGuess = ending.isSure ? nil : true
        }
    }

    private static let nounMark = "\\b(substantiv|substantivo|sustantivo|sostantivo|noun|nom (masc|fém)|isim|naamwoord|substantivum|n\\. ?[mf]\\b|s\\. ?[mf]\\b)"
    private static let otherMark = "\\b(verb|verbe|verbo|adjectif|adjektiv|adjetivo|aggettivo|adjective|adverbe|adverb|adverbio|avverbio|fiil|sıfat|zarf|werkwoord)\\b"

    private static func labelGender(_ text: String) -> NounGender? {
        func has(_ pattern: String) -> Bool { text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
        let m = has("\\b(masculin|masculine|masculino|maschile|maskulin|maskulinum|männlich|eril)\\b|\\b[ns]\\. ?m\\b|,? m\\.?$")
        let f = has("\\b(féminin|feminine|femenino|feminino|femminile|feminin|femininum|weiblich|dişil)\\b|\\b[ns]\\. ?f\\b|,? f\\.?$")
        let n = has("\\b(neutrum|neutral|neuter|sächlich|onzijdig|nötr)\\b|substantiv, n\\.?$")
        switch (m, f, n) {
        case (true, false, false): return .masculine
        case (false, true, false): return .feminine
        case (false, false, true): return .neuter
        default: return nil
        }
    }

    /// Cümledeki artikele bakar. Almancada hal eki yüzünden belirsiz olanlar ("der" cümle ortasında) sayılmaz.
    private static func context(_ word: String, in text: String, code: String) -> Set<NounGender> {
        let w = NSRegularExpression.escapedPattern(for: word)
        let rules: [(String, NounGender)]
        switch code {
        case "de":
            let weak = "(?:(?!eine|keine|meine)\\p{Ll}+en? )?"
            rules = [("(?:^|[.!?:„“\"] ?)Der \(weak)", .masculine), ("\\b[Ee]inen (?:\\p{Ll}+ )?(?:\\p{Ll}+en )?", .masculine),
                     ("\\b[Ee]iner? (?:\\p{Ll}+ )?(?:\\p{Ll}+en? )?", .feminine), ("\\b[Zz]ur \(weak)", .feminine), ("\\b[Dd]ie \(weak)", .feminine),
                     ("\\b[Dd]as \(weak)", .neuter), ("\\b(?:[Ii]ns|[Aa]ns|[Aa]ufs) \(weak)", .neuter)]
        case "fr": rules = [("(?i)\\b(?:le|un|du|au|ce|cet) ", .masculine), ("(?i)\\b(?:la|une|cette) ", .feminine)]
        case "es": rules = stressedA.contains(fold(word)) ? [("(?i)\\b(?:el|la|una?|del|al) ", .feminine)]
            : [("(?i)\\b(?:el|un|del|al) ", .masculine), ("(?i)\\b(?:la|una) ", .feminine)]
        case "it": rules = [("(?i)\\b(?:il|lo|un|uno|del|dello|al|allo|nel|nello|sul|sullo) ", .masculine), ("(?i)\\b(?:(?:la|una|della|alla|nella|sulla) |un['’])", .feminine)]
        default: rules = []
        }
        return Set(text.components(separatedBy: .newlines).flatMap { line in
            rules.filter { line.range(of: $0.0 + w + "(?!\\p{L})", options: .regularExpression) != nil }.map(\.1)
        })
    }

    /// İstisnasız sayılan son ekler kesindir. Diğerleri yalnız öneridir.
    private static func ending(_ word: String, code: String) -> (gender: NounGender, isSure: Bool)? {
        let plain = word.lowercased()
        func ends(_ list: [String]) -> Bool { list.contains { plain.hasSuffix($0) && plain.count > $0.count + 1 } }
        switch code {
        case "de":
            if ends(["heit", "keit", "schaft", "ität"]) { return (.feminine, true) }
            if ends(["ung"]), !ends(["sprung", "schwung"]), !["sprung", "schwung", "dung"].contains(plain) { return (.feminine, true) }
            if ends(["ismus"]) { return (.masculine, true) }
            if ends(["chen", "lein"]) { return (.neuter, false) }
            if ends(["ion", "ie", "ik", "ur", "enz", "anz", "e"]) { return (.feminine, false) }
            if ends(["er", "ling", "or", "ig"]) { return (.masculine, false) }
            if ends(["um", "ment", "tum"]) { return (.neuter, false) }
        case "es":
            if ends(["ción", "sión", "dad", "tad", "tud"]) { return (.feminine, true) }
            if ends(["ma", "o", "or", "aje"]) { return (.masculine, false) }
            if ends(["a", "ez", "umbre"]) { return (.feminine, false) }
        case "it":
            if ends(["zione", "sione"]) { return (.feminine, true) }
            if ends(["o", "ore", "ma"]) { return (.masculine, false) }
            if ends(["a", "tà", "tù"]) { return (.feminine, false) }
        case "fr":
            if ends(["isme"]) { return (.masculine, true) }
            if ends(["tion", "ité", "ette", "ance", "ence", "ure", "ie"]) { return (.feminine, false) }
            if ends(["ment", "age", "eau", "eur"]) { return (.masculine, false) }
        default: break
        }
        return nil
    }

    private static func tagged(_ word: String, in example: String, code: String) -> Bool? {
        guard ["fr", "es", "it"].contains(code), let range = example.range(of: word, options: .caseInsensitive) else { return nil }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = example
        tagger.setLanguage(NLLanguage(code), range: example.startIndex..<example.endIndex)
        switch tagger.tag(at: range.lowerBound, unit: .word, scheme: .lexicalClass).0 {
        case .noun: return true
        case .verb, .adjective, .adverb, .preposition, .conjunction, .pronoun: return false
        default: return nil
        }
    }

    /// Mac'in Sözlük uygulamasında açık olan sözlükler. Başka bir dilin maddesi geldiyse etiketleri eşleşmez.
    private static func dictionary(_ word: String) -> String {
        guard let text = DCSCopyTextDefinition(nil, word as CFString, CFRange(location: 0, length: word.utf16.count))?.takeRetainedValue() as String?,
              text.lowercased().hasPrefix(word.lowercased()) else { return "" }
        let head = String(text.prefix(90))
        // İngilizce sözlük maddeleri yabancı kelime için kanıt sayılmaz.
        return head.range(of: "nom (masculin|féminin)|Substantiv|sustantivo|nombre (masculino|femenino)|sostantivo|substantivo|naamwoord|adjectif|verbe ",
                          options: .regularExpression) == nil ? "" : head.replacingOccurrences(of: "\n", with: " ")
    }

    private static func capture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func fold(_ text: String) -> String { text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
}
