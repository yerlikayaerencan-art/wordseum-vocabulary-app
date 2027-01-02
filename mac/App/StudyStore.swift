import Foundation
import SwiftUI
import WidgetKit
import Combine
import ServiceManagement

@MainActor
final class StudyStore: ObservableObject {
    @Published private(set) var state = StudyState()
    @Published private(set) var display = DisplayCard()
    @Published private(set) var preferences = DeckPreferences() { didSet { shownEntries = [:] } }
    /// Hazır seviye kelimelerinin sözlükten alınmış anlamları.
    @Published private(set) var meanings: [String: String] = [:] { didSet { shownEntries = [:] } }
    private var shownEntries: [Deck: [VocabularyEntry]] = [:]
    var card: Card? { display.chinese }
    var chineseCatalog: Bool { preferences.chineseCatalog ?? state.course.isEmpty }
    var selectedHSKRange: HSKRange { preferences.hskRange ?? HSKRange(start: 1, end: state.level) }
    var selectedHSKBookRange: HSKBookRange {
        if let range = preferences.hskBookRange { return range }
        return HSKBookRange(start: hskEdition.books(level: selectedHSKRange.start).first ?? .one,
                            end: hskEdition.books(level: selectedHSKRange.end).last ?? .sixB)
    }
    var hskEdition: HSKEdition { preferences.hskEdition ?? .two }

    /// Ünite dizini olmayan dağıtımda 4A ve 4B ayrılamaz, yalnız tam seviyeler sunulur.
    var hasUnits: Bool { !catalog(hskEdition).lessons.isEmpty }
    var hskBooks: [HSKBook] { hasUnits ? hskEdition.books : hskEdition.levels.compactMap { hskEdition.books(level: $0).first } }
    func hskName(_ book: HSKBook) -> String { hasUnits ? "HSK \(book.rawValue)" : HSKEdition.name(level: book.level) }

    /// Bir HSK sürümünün kelimeleri ve ders kitabındaki yerleri.
    private struct Catalog {
        var ordered: [Word] = []
        var words: [String: Word] = [:]
        var lessons: [String: [HSKLesson]] = [:]
        var units: [HSKBook: [Int]] = [:]

        init(_ ordered: [Word], lessons file: String) {
            self.ordered = ordered
            words = Dictionary(ordered.map { ($0.hanzi, $0) }, uniquingKeysWith: { first, _ in first })
            // Ünite dizini her dağıtımda bulunmaz.
            lessons = (try? HSK.resource(file, as: [String: [HSKLesson]].self)) ?? [:]
            units = lessons.values.joined().reduce(into: [HSKBook: Set<Int>]()) { $0[$1.book, default: []].insert($1.unit) }.mapValues { $0.sorted() }
        }
    }

    /// HSK 3.0 yalnız gerektiğinde okunur.
    private func catalog(_ edition: HSKEdition) -> Catalog {
        if edition == .two { return secondEdition }
        if let thirdEdition { return thirdEdition }
        let loaded = Catalog((try? HSK.resource("hsk3", as: [Word].self)) ?? [], lessons: "textbook-lessons-3")
        thirdEdition = loaded
        return loaded
    }

    /// Seçili sürümdeki kelime. Orada yoksa ötekine bakılır.
    private func word(_ term: String) -> Word? {
        catalog(hskEdition).words[term] ?? catalog(hskEdition == .two ? .three : .two).words[term]
    }

    func textbookLesson(for term: String, level: Int, in settings: DeckPreferences? = nil) -> HSKLesson? {
        let settings = settings ?? preferences
        guard let lessons = catalog(settings.hskEdition ?? .two).lessons[term] else { return nil }
        if let units = settings.hskUnits, let picked = lessons.first(where: units.contains) { return picked }
        return lessons.first { $0.book.level == level } ?? lessons.first
    }

    /// Kitabın dizinde bulunan üniteleri.
    func units(in book: HSKBook) -> [Int] { catalog(hskEdition).units[book] ?? [] }
    func isIn(_ lesson: HSKLesson, term: String) -> Bool { catalog(hskEdition).lessons[term]?.contains(lesson) ?? false }

    /// Kelimenin yanında yazan seviye, ünite veya liste.
    func place(of entry: VocabularyEntry) -> String {
        guard entry.deck == .chinese else { return Deck.listName(entry.level ?? "") }
        let level = catalog(hskEdition).words[entry.term]?.level
        let lesson = textbookLesson(for: entry.term, level: level ?? 1)?.label
        if let own = preferences.chineseWords?.first(where: { $0.term == entry.term }) {
            return [Deck.listName(own.list ?? Deck.personalLevel), lesson].compactMap { $0 }.joined(separator: " · ")
        }
        return lesson ?? level.map(HSKEdition.name) ?? ""
    }

    func textbookCards(in book: HSKBook?, query: String) -> [Card] {
        let personalEntries = preferences.chineseWords ?? []
        let personal = personalEntries.reduce(into: [String: VocabularyEntry]()) { $0[$1.term] = $1 }
        let bundled = catalog(hskEdition).ordered.map { CourseWord(level: $0.level, unit: 0, hanzi: $0.hanzi, turkish: "") }
        let added = personalEntries.map {
            CourseWord(level: Int($0.level ?? "") ?? 1, unit: 0, hanzi: $0.term, turkish: $0.meaning)
        }
        return (bundled + added).filter { word in
            let lesson = textbookLesson(for: word.hanzi, level: word.level)
            guard lesson?.book == book else { return false }
            let pinyin = personal[word.hanzi]?.pinyin ?? self.word(word.hanzi)?.pinyin ?? ""
            return query.isEmpty || word.hanzi.contains(query) || pinyin.localizedStandardContains(query)
        }.compactMap { makeCard($0, language: state.language, personal: personal[$0.hanzi]) }
         .sorted { ($0.textbookLesson?.unit ?? 0, $0.word.hanzi) < ($1.textbookLesson?.unit ?? 0, $1.word.hanzi) }
    }

    var chineseCount: Int { chinesePool(preferences).count }
    @Published private(set) var loginStatus = SMAppService.mainApp.status

    private func chinesePool(_ settings: DeckPreferences, study: StudyState? = nil, excludingKnown: Bool = true) -> [CourseWord] {
        let state = study ?? self.state
        let edition = settings.hskEdition ?? .two
        let words = catalog(edition).words, lessons = catalog(edition).lessons
        let units = Set(settings.hskUnits ?? [])
        let range = settings.hskRange
        let pool = settings.chineseCatalog ?? state.course.isEmpty
            ? catalog(edition).ordered.filter {
                settings.hskBookRange != nil || (range?.contains($0.level) ?? ($0.level <= state.level))
            }.map {
                CourseWord(level: $0.level, unit: 0, hanzi: $0.hanzi, turkish: "")
            }
            : (range == nil ? state.learned : state.course.filter {
                $0.unit <= state.progress[$0.level, default: 0]
            })
        let lists = settings.lists?[.chinese] ?? [:]
        var seen = Set<String>()
        let personal = (settings.chineseWords ?? []).map {
            CourseWord(level: Int($0.level ?? "") ?? 1, unit: 0, hanzi: $0.term, turkish: $0.meaning)
        }
        let personalTerms = Set(personal.map(\.hanzi))
        let listed = Dictionary((settings.chineseWords ?? []).compactMap { word in word.list.map { (word.term, $0) } }, uniquingKeysWith: { $1 })
        let picked = settings.settings(for: .chinese).shown.map(Deck.selection) ?? []
        func isShown(_ word: CourseWord) -> Bool {
            if !picked.isEmpty {
                if personalTerms.contains(word.hanzi) { return picked.contains(listed[word.hanzi] ?? Deck.personalLevel) }
                if !picked.contains(Deck.hskList) { return false }
            } else if listed[word.hanzi] != nil {
                // Kullanıcının listesine kendi eklediği kelime HSK aralığına bakılmadan gösterilir.
                return true
            }
            if !units.isEmpty { return lessons[word.hanzi]?.contains(where: units.contains) ?? false }
            return settings.hskBookRange?.contains(level: word.level, lesson: textbookLesson(for: word.hanzi, level: word.level, in: settings), edition: edition)
                ?? range?.contains(word.level) ?? true
        }
        return (personal + pool).filter {
            isShown($0) && (words[$0.hanzi] != nil || personalTerms.contains($0.hanzi)) && (!excludingKnown || lists[$0.hanzi] != .known) && seen.insert($0.hanzi).inserted
        }
    }
    private var published: WidgetCards?
    /// Arşivde saklanan hazır kelimeler.
    private var bundledAdvancedWords: [AdvancedWord] = [] { didSet { bundledCache = [:]; sortedCache = [:]; shownEntries = [:] } }
    /// Arşivdeki hazır kelimeler ve A1–C2 listeleri. Dil ilk kez açılınca okunur.
    private var bundledCache: [String: [AdvancedWord]] = [:]
    private var sortedCache: [String: [AdvancedWord]] = [:]
    /// Denetimler küçük havuzlarla çalışırken kapatılır.
    static var includesLevelLists = true
    typealias Lookup = (_ term: String, _ code: String, _ meaning: String) async throws -> String?
    private let lookup: Lookup?
    private var looking = false
    @Published private var lookAgain = Date.distantPast
    private var bundledMeanings: [String: [String: Substring]] = [:]
    /// Denetimler internet yolunu sınarken kapatılır.
    static var usesBundledMeanings = true
    /// Sözlükte bulunmayanlar yeniden sorulmaz.
    @Published private var missing: Set<String> = []
    private var dayObserver: AnyCancellable?
    @Published private(set) var error: String?
    @Published private(set) var widgetError: String?
    private var secondEdition = Catalog([], lessons: "")
    private var thirdEdition: Catalog?
    private var strokes: [String: StrokeData] = [:]
    let archiveFile: URL
    private let widgetFile: URL?
    private var loadedPreferences = false
    private let locationKey = "DillerCemberiArchiveBookmark"
    private let customArchiveAccess: Bool
    @Published private(set) var backupError: String?
    @Published private(set) var archiveNotice: String?

    init(
        stateDirectory: URL = URL.applicationSupportDirectory.appending(path: "HSKKart", directoryHint: .isDirectory),
        widgetFile: URL? = HSK.sharedFile,
        useSavedLocation: Bool = false,
        lookup: Lookup? = nil
    ) {
        self.lookup = lookup
        self.widgetFile = widgetFile
        let defaultFile = stateDirectory.appending(path: "Diller-Cemberi.json")
        var selectedFile = defaultFile
        var access = false
        var locationError: Error?
        if useSavedLocation, let bookmark = UserDefaults.standard.data(forKey: locationKey) {
            do {
                var stale = false
                let folder = try URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI],
                                     relativeTo: nil, bookmarkDataIsStale: &stale)
                access = folder.startAccessingSecurityScopedResource()
                guard access else { throw CocoaError(.fileReadNoPermission) }
                selectedFile = folder.appending(path: "Diller-Cemberi.json")
                if stale { try saveBookmark(for: folder, key: locationKey) }
            } catch { locationError = error }
        }
        archiveFile = selectedFile
        customArchiveAccess = access
        do {
            if let locationError { throw locationError }
            let decoder = JSONDecoder()
            let manager = FileManager.default
            strokes = try HSK.resource("strokes", as: StrokeCatalog.self).characters
            if manager.fileExists(atPath: archiveFile.path) || customArchiveAccess {
                let data = try Data(contentsOf: archiveFile)
                do {
                    let archive = try decoder.decode(LocalArchive.self, from: data)
                    try install(archive)
                    if archive.app != Self.version { keepCopyBeforeUpgrade(data) }
                } catch { try recover(from: data, after: error) }
            } else {
                secondEdition = Catalog(try HSK.resource("hsk2", as: [Word].self), lessons: "textbook-lessons")
                bundledAdvancedWords = try HSK.resource("advanced", as: [AdvancedWord].self)
                let legacyState = stateDirectory.appending(path: "study.json")
                let legacyDecks = stateDirectory.appending(path: "decks.json")
                if manager.fileExists(atPath: legacyState.path) {
                    state = try decoder.decode(StudyState.self, from: Data(contentsOf: legacyState))
                }
                if manager.fileExists(atPath: legacyDecks.path) {
                    preferences = Self.upgraded(try decoder.decode(DeckPreferences.self, from: Data(contentsOf: legacyDecks)))
                }
                // Yeni kurulum. Boş ayar "eski arşiv" sanılmasın.
                preferences.deckSettings = preferences.deckSettings ?? [:]
            }
            loadedPreferences = true
            meanings = (try? decoder.decode([String: String].self, from: Data(contentsOf: meaningsFile))) ?? [:]
            apply(preferences)
            dayObserver = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
                .sink { [weak self] date in self?.showScheduledCard(at: date) }
        } catch {
            self.error = String(localized: "Arşiv açılamadı. \(error.localizedDescription)")
        }
    }

    deinit {
        if customArchiveAccess { archiveFile.deletingLastPathComponent().stopAccessingSecurityScopedResource() }
    }

    /// Test paketinde sürüm yoktur.
    static var version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "test"
    private var backupFolder: URL { archiveFile.deletingLastPathComponent().appending(path: "Diller-Cemberi-Yedekler") }

    /// Yeni sürüm ilk kez yazmadan önce eski arşivi olduğu gibi saklar. Günlük yedeklerle birlikte silinmez.
    private func keepCopyBeforeUpgrade(_ data: Data) {
        let copy = backupFolder.appending(path: "surum-oncesi-\(Self.version).json")
        guard !FileManager.default.fileExists(atPath: copy.path) else { return }
        do {
            try FileManager.default.createDirectory(at: backupFolder, withIntermediateDirectories: true)
            try data.write(to: copy, options: .atomic)
        } catch { backupError = String(localized: "Otomatik yedek kaydedilemedi: \(error.localizedDescription)") }
    }

    /// Arşiv okunamıyorsa en yeni sağlam yedek açılır. Okunamayan dosya da saklanır.
    private func recover(from broken: Data, after problem: Error) throws {
        struct Header: Decodable { let version: Int }
        // Daha yeni bir uygulamanın arşivi bozuk değildir, ona dokunulmaz.
        if let header = try? JSONDecoder().decode(Header.self, from: broken), header.version > 1 { throw problem }
        func date(_ file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let backups = ((try? FileManager.default.contentsOfDirectory(at: backupFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasPrefix("bozuk-") }.sorted { date($0) > date($1) }
        for backup in backups {
            guard let data = try? Data(contentsOf: backup), let archive = try? JSONDecoder().decode(LocalArchive.self, from: data) else { continue }
            guard (try? install(archive)) != nil else { continue }
            let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
            try broken.write(to: backupFolder.appending(path: "bozuk-\(stamp).json"), options: .atomic)
            self.error = String(localized: "Arşiv okunamadı, son sağlam yedek açıldı: \(backup.lastPathComponent)")
            return
        }
        throw problem
    }

    private func install(_ archive: LocalArchive) throws {
        guard archive.version == 1, (1...6).contains(archive.study.level),
              !archive.hsk.isEmpty, Set(archive.hsk.map(\.hanzi)).count == archive.hsk.count,
              archive.preferences.positions.values.allSatisfy({ (0...1_000_000_000).contains($0.index) && (0...1_000_000_000).contains($0.day) }) else {
            throw ImportFailure.invalid("Arşivin sürümü veya içeriği geçersiz.")
        }
        secondEdition = Catalog(archive.hsk, lessons: "textbook-lessons")
        // Eski sürümlerdeki kişisel sözlük artık uygulamanın parçası değil.
        bundledAdvancedWords = archive.advanced.filter { $0.level != "Altın Sözlük" }.map { $0.level == "C2+" ? $0.moved(to: "C2") : $0 }
        state = archive.study
        preferences = Self.withEveryList(Self.upgraded(archive.preferences))
    }

    /// Kelimesi olan her liste görünür kalır. Yeni sürümde adı kalkmış bir liste de kullanıcının listesi olur.
    private static func withEveryList(_ old: DeckPreferences) -> DeckPreferences {
        var updated = old
        func keep(_ list: String, _ deck: Deck) {
            guard !updated.collections(for: deck).contains(list) else { return }
            updated.deckSettings = updated.deckSettings ?? [:]
            updated.deckSettings![deck.rawValue, default: DeckSettings()].lists.append(list)
        }
        updated.customWords = old.customWords?.map { $0.level.trimmingCharacters(in: .whitespaces).isEmpty ? $0.moved(to: Deck.personalLevel) : $0 }
        for word in updated.customWords ?? [] { keep(word.level, word.deck) }
        for word in updated.chineseWords ?? [] { keep(word.list ?? Deck.personalLevel, .chinese) }
        return updated
    }

    /// Listeler ve dil ayarları gelmeden önce kaydedilmiş arşivleri çevirir.
    private static func upgraded(_ old: DeckPreferences) -> DeckPreferences {
        guard old.deckSettings == nil else { return old }
        var updated = old
        updated.customWords = old.customWords?.map { $0.level == "Altın Sözlük" || $0.level.isEmpty ? $0.moved(to: Deck.personalLevel) : $0 }
        // Eski sürümde bütün anlamlar Türkçeydi.
        updated.deckSettings = Dictionary(uniqueKeysWithValues: Deck.catalog.map { ($0.deck.rawValue, DeckSettings(meaning: "tr")) })
        // Eski "seviye" adları kullanıcının listesi olur, hiçbir kelime listesiz kalmaz.
        for word in updated.customWords ?? [] where !updated.collections(for: word.deck).contains(word.level) {
            updated.deckSettings![word.deck.rawValue, default: DeckSettings(meaning: "tr")].lists.append(word.level)
        }
        // Kartlar, kullanıcının en çok kelime eklediği listeyle sürer.
        func start(_ deck: Deck, _ old: String) -> String {
            if deck.builtInLists.contains(old) { return old }
            let counts = Dictionary(grouping: (updated.customWords ?? []).filter { $0.deck == deck }, by: \.level).mapValues(\.count)
            return old == "C2+" ? "C2" : counts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? Deck.everything
        }
        updated.english = start(.english, old.english)
        updated.french = start(.french, old.french)
        return updated
    }

    var units: [Int] {
        [0] + Set(state.course.filter { $0.level == state.level }.map(\.unit)).sorted()
    }

    func setLevel(_ level: Int) {
        var updated = state
        updated.level = level
        update(updated)
    }

    func setUnit(_ unit: Int) {
        var updated = state
        updated.progress[updated.level] = unit
        update(updated)
    }

    func setLanguage(_ language: MeaningLanguage) {
        var updated = state
        updated.language = language
        update(updated)
    }

    func loadCourse(_ url: URL) {
        do {
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            guard let source = String(data: data, encoding: .utf8) else {
                throw ImportFailure.invalid("CSV dosyası UTF-8 kodlamalı olmalı.")
            }
            var updated = state
            updated.course = try CourseImport.parse(source, catalog: secondEdition.words)
            updated.courseName = url.lastPathComponent
            updated.progress = [:]
            updated.current = nil
            update(updated, useCourse: true)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setDeckLevel(_ level: String, for deck: Deck) {
        var updated = preferences
        guard deck != .chinese, Deck.selection(level).isSubset(of: updated.collections(for: deck)) else { return }
        switch deck {
        case .english: updated.english = level
        case .french: updated.french = level
        default: updated.deckSettings = updated.deckSettings ?? [:]; updated.deckSettings![deck.rawValue, default: DeckSettings()].shown = level
        }
        apply(updated)
    }

    // MARK: Kartlarda gösterilen listeler

    /// Dilde işaretlenebilen listeler.
    func selectable(in deck: Deck) -> [String] {
        (deck == .chinese ? [Deck.hskList] : deck.builtInLists) + settings(for: deck).lists
    }

    func shownLists(in deck: Deck) -> Set<String> {
        let saved = deck == .chinese ? settings(for: deck).shown ?? Deck.everything : preferences.level(for: deck)
        let picked = Deck.selection(saved), all = Set(selectable(in: deck))
        return picked.isEmpty ? all : picked.intersection(all)
    }

    /// Bir listeyi kartlara ekler veya çıkarır. Son liste çıkarılamaz.
    func show(_ list: String, _ on: Bool, in deck: Deck) {
        let all = selectable(in: deck)
        var picked = shownLists(in: deck)
        guard all.contains(list) else { return }
        if on { picked.insert(list) } else { picked.remove(list) }
        setShown(picked, in: deck)
    }

    func setShown(_ picked: Set<String>, in deck: Deck) {
        let all = selectable(in: deck)
        guard !picked.isEmpty, picked.isSubset(of: all) else { return }
        let saved = picked.count == all.count ? Deck.everything : all.filter(picked.contains).joined(separator: "\n")
        if deck == .chinese { updateSettings(deck) { $0.shown = saved == Deck.everything ? nil : saved } } else { setDeckLevel(saved, for: deck) }
    }

    /// Yıldızlı veya kara listedeki kelimeler, alfabe sırasıyla.
    func marked(_ list: CardList, in deck: Deck) -> [VocabularyEntry] {
        let terms = Set(preferences.words(in: list, deck: deck))
        guard !terms.isEmpty else { return [] }
        let found = entries(for: deck).filter { terms.contains($0.term) }
        // Yalnız öteki HSK sürümünde bulunan veya yeni sürümün listelerinden çıkmış işaretli kelimeler de görünür.
        let rest = terms.subtracting(found.map(\.term)).map { term in
            let word = deck == .chinese ? word(term) : nil
            return VocabularyEntry(deck: deck, term: term, pinyin: word?.pinyin, meaning: word.map(chineseMeaning) ?? cachedMeaning(term, in: deck) ?? "")
        }
        return (found + rest)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    // MARK: Dilin kendi ayarları ve listeleri

    var choices: [String: DeckChoice] {
        Dictionary(uniqueKeysWithValues: Deck.catalog.map { ($0.deck.rawValue, preferences.choice(for: $0.deck)) })
    }

    func count(of list: String, in deck: Deck) -> Int {
        deck == .chinese ? (preferences.chineseWords ?? []).filter { ($0.list ?? Deck.personalLevel) == list }.count
            : advancedCatalog(for: deck).filter { $0.level == list }.count
    }

    func settings(for deck: Deck) -> DeckSettings { preferences.settings(for: deck) }

    func updateSettings(_ deck: Deck, _ change: (inout DeckSettings) -> Void) {
        var updated = preferences
        var settings = updated.settings(for: deck)
        change(&settings)
        guard settings != updated.settings(for: deck) || updated.deckSettings == nil else { return }
        updated.deckSettings = updated.deckSettings ?? [:]
        updated.deckSettings![deck.rawValue] = settings
        apply(updated)
    }

    func finishSetup() {
        var updated = preferences
        updated.didSetUp = true
        updated.decks = updated.activeDecks
        apply(updated)
    }

    private func validName(_ name: String, deck: Deck, except old: String? = nil) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != Deck.everything, name != Deck.hskList, !name.contains(where: \.isNewline) else { throw ImportFailure.invalid("Listeye bir ad ver.") }
        guard !preferences.collections(for: deck).contains(where: { $0 != old && $0.compare(name, options: .caseInsensitive) == .orderedSame }) else {
            throw ImportFailure.invalid("Bu dilde aynı adlı bir liste var.")
        }
        return name
    }

    func createList(_ name: String, in deck: Deck) throws {
        let name = try validName(name, deck: deck)
        updateSettings(deck) { $0.lists.append(name) }
    }

    func renameList(_ old: String, to name: String, in deck: Deck) throws {
        let name = try validName(name, deck: deck, except: old)
        guard name != old else { return }
        relocate(from: old, to: name, in: deck) { settings in
            settings.lists = settings.lists.map { $0 == old ? name : $0 }
        }
    }

    /// Listeyi siler. `target` verilirse kelimeler oraya taşınır, verilmezse onlar da silinir.
    func deleteList(_ name: String, in deck: Deck, moveTo target: String?) {
        guard settings(for: deck).lists.contains(name) else { return }
        relocate(from: name, to: target, in: deck) { settings in
            settings.lists.removeAll { $0 == name }
            // Her dilde en az bir liste kalır.
            if settings.lists.isEmpty { settings.lists = [Deck.personalLevel] }
        }
    }

    private func relocate(from old: String, to target: String?, in deck: Deck, _ change: (inout DeckSettings) -> Void) {
        let now = Date.now
        var updated = preferences
        var settings = updated.settings(for: deck)
        change(&settings)
        if settings.intake == old { settings.intake = target ?? settings.lists[0] }
        /// Kalkan listenin yerine hedefi koyar. Seçim boşalırsa bütün listeler gösterilir.
        func replaced(_ saved: String) -> String {
            var picked = saved.components(separatedBy: "\n")
            guard let place = picked.firstIndex(of: old) else { return saved }
            if let target, !picked.contains(target) { picked[place] = target } else { picked.remove(at: place) }
            return picked.isEmpty ? Deck.everything : picked.joined(separator: "\n")
        }
        settings.shown = settings.shown.map(replaced).flatMap { $0 == Deck.everything ? nil : $0 }
        updated.deckSettings = updated.deckSettings ?? [:]
        updated.deckSettings![deck.rawValue] = settings
        if deck == .english { updated.english = replaced(updated.english) }
        if deck == .french { updated.french = replaced(updated.french) }
        var removed: [String] = []
        if deck == .chinese {
            updated.chineseWords = updated.chineseWords?.compactMap { word in
                guard (word.list ?? Deck.personalLevel) == old else { return word }
                guard let target else { removed.append(word.term); return nil }
                var moved = word
                moved.list = target
                return moved
            }
        } else {
            updated.customWords = updated.customWords?.compactMap { word in
                guard word.deck == deck, word.level == old else { return word }
                guard let target else { removed.append(word.term); return nil }
                return word.moved(to: target)
            }
        }
        for term in removed {
            updated.lists?[deck]?.removeValue(forKey: term)
            updated.vocabularyReviews?.removeValue(forKey: VocabularyEntry(deck: deck, term: term, meaning: "").key)
        }
        preservePositions(deck, in: &updated, at: now)
        apply(updated, at: now)
    }

    /// Kelimenin bulunduğu kullanıcı listesi. Hazır kelimede boştur.
    func personalList(of term: String, in deck: Deck) -> String? {
        if deck == .chinese { return preferences.chineseWords?.first { $0.term == term }.map { $0.list ?? Deck.personalLevel } }
        return preferences.customWords?.first { $0.deck == deck && $0.term == term }?.level
    }

    /// Kelimeyi listeye koyar. Hazır kelimenin bir kopyası alınır, silinince hazır hali geri gelir.
    func file(_ entry: VocabularyEntry, in list: String, meaning: String? = nil) {
        let deck = entry.deck
        guard preferences.collections(for: deck).contains(list) else { return }
        let now = Date.now
        var updated = preferences
        // Sözlükten gelen anlam kopyaya yazılmaz, anlam dili değişince o da değişsin.
        let text = meaning ?? (entry.meaning == cachedMeaning(entry.term, in: deck) && (deck == .chinese || storedMeaning(entry.term, in: deck).isEmpty) ? "" : entry.meaning)
        if deck == .chinese {
            var copy = VocabularyEntry(deck: deck, level: entry.level, term: entry.term, pinyin: entry.pinyin, grammar: entry.grammar,
                                       meaning: text, example: entry.example, notes: entry.notes)
            copy.list = list
            let all = updated.chineseWords ?? []
            updated.chineseWords = all.contains { $0.term == entry.term } ? all.map { $0.term == entry.term ? copy : $0 } : all + [copy]
        } else {
            let copy = AdvancedWord(deck: deck, level: list, term: entry.term, grammar: entry.grammar ?? "", meaning: text,
                                    example: entry.example ?? "", notes: entry.notes)
            let all = updated.customWords ?? []
            let isOwn = all.contains { $0.deck == deck && $0.term == entry.term }
            updated.customWords = isOwn ? all.map { $0.deck == deck && $0.term == entry.term ? copy : $0 } : all + [copy]
        }
        preservePositions(deck, in: &updated, at: now)
        apply(updated, at: now)
    }

    /// Sözlükteki anlamı kelimenin kendi anlamı yapar.
    func setMeaning(_ meaning: String, for entry: VocabularyEntry) {
        let list = personalList(of: entry.term, in: entry.deck)
            ?? (entry.deck == .chinese ? settings(for: .chinese).intake : entry.level ?? settings(for: entry.deck).intake)
        file(entry, in: list, meaning: meaning)
    }

    /// Kelimeleri başka listeye taşır. Hazır kelimenin kopyası alınır, hazır listeler bozulmaz.
    @discardableResult
    func move(_ terms: Set<String>, in deck: Deck, to list: String) -> Int {
        guard preferences.collections(for: deck).contains(list) else { return 0 }
        let now = Date.now
        var updated = preferences
        var count = 0
        if deck == .chinese {
            var own = updated.chineseWords ?? []
            for index in own.indices where terms.contains(own[index].term) && (own[index].list ?? Deck.personalLevel) != list {
                own[index].list = list
                count += 1
            }
            let known = Set(own.map(\.term))
            // Yeni eklenen üstte görünür; ters eklenince toplu taşınanlar listede sıralı durur.
            for word in catalog(hskEdition).ordered.reversed() where terms.contains(word.hanzi) && !known.contains(word.hanzi) {
                own.append(VocabularyEntry(deck: deck, level: String(min(word.level, 6)), term: word.hanzi, pinyin: word.pinyin, meaning: word.shortEnglish, list: list))
                count += 1
            }
            updated.chineseWords = own
        } else {
            var own = updated.customWords ?? []
            for index in own.indices where own[index].deck == deck && terms.contains(own[index].term) && own[index].level != list {
                own[index] = own[index].moved(to: list)
                count += 1
            }
            let known = Set(own.filter { $0.deck == deck }.map(\.term))
            for word in sortedBundled(deck).reversed() where terms.contains(word.term) && !known.contains(word.term) && word.level != list {
                own.append(word.moved(to: list))
                count += 1
            }
            updated.customWords = own
        }
        guard count > 0 else { return 0 }
        preservePositions(deck, in: &updated, at: now)
        apply(updated, at: now)
        return count
    }

    /// Bir listedeki bütün kelimeler.
    func terms(of list: String, in deck: Deck) -> Set<String> {
        deck == .chinese ? Set((preferences.chineseWords ?? []).filter { ($0.list ?? Deck.personalLevel) == list }.map(\.term))
            : Set(advancedCatalog(for: deck).filter { $0.level == list }.map(\.term))
    }

    private func preservePositions(_ deck: Deck, in updated: inout DeckPreferences, at now: Date) {
        guard deck != .chinese else { return }
        for level in Set(updated.collections(for: deck) + [Deck.everything, updated.level(for: deck)]) {
            preserveAdvancedPosition(deck, level: level, in: &updated, at: now)
        }
    }

    var decks: [Deck] { preferences.activeDecks }

    /// Dilleri ve sırasını değiştirir. Çıkarılan dilin kelimeleri ve ilerlemesi arşivde kalır.
    func setDecks(_ decks: [Deck]) {
        var seen = Set<Deck>()
        let chosen = decks.filter { $0.isSupported && seen.insert($0).inserted }
        guard !chosen.isEmpty, chosen != preferences.activeDecks else { return }
        var updated = preferences
        updated.decks = chosen
        apply(updated)
    }

    func addDeck(_ deck: Deck) { setDecks(decks + [deck]) }
    func removeDeck(_ deck: Deck) { setDecks(decks.filter { $0 != deck }) }

    func setHSKBoundary(_ level: Int, isStart: Bool) {
        guard (1...6).contains(level) else { return }
        let current = selectedHSKRange
        var updated = preferences
        updated.hskBookRange = nil
        updated.hskRange = isStart
            ? HSKRange(start: level, end: max(level, current.end))
            : HSKRange(start: min(level, current.start), end: level)
        apply(updated)
    }

    func setHSKBookBoundary(_ book: HSKBook, isStart: Bool) {
        let current = selectedHSKBookRange
        var range = isStart
            ? HSKBookRange(start: book, end: max(book, current.end))
            : HSKBookRange(start: min(book, current.start), end: book)
        if !hasUnits {
            range = HSKBookRange(start: hskEdition.books(level: range.start.level).first ?? range.start,
                                 end: hskEdition.books(level: range.end.level).last ?? range.end)
        }
        var updated = preferences
        updated.hskBookRange = range
        updated.hskRange = HSKRange(start: range.start.level, end: range.end.level)
        updated.hskUnits = updated.hskUnits?.filter { (range.start...range.end).contains($0.book) }
        apply(updated)
    }

    /// Her sürümün aralığı ve üniteleri ayrı hatırlanır.
    func setHSKEdition(_ edition: HSKEdition) {
        guard edition != hskEdition else { return }
        let current = selectedHSKBookRange
        var updated = preferences
        updated.hskOther = HSKChoice(range: updated.hskRange, books: updated.hskBookRange, units: updated.hskUnits)
        updated.hskEdition = edition
        if let saved = preferences.hskOther {
            updated.hskRange = saved.range
            updated.hskBookRange = saved.books
            updated.hskUnits = saved.units
        } else {
            let range = HSKBookRange(start: edition.books(level: current.start.level).first ?? .one, end: edition.books(level: current.end.level).last ?? .three)
            updated.hskBookRange = range
            updated.hskRange = HSKRange(start: range.start.level, end: range.end.level)
            updated.hskUnits = nil
        }
        // Tamamlanan üniteler HSK 2.0 kitaplarına göre tutulur.
        if edition == .three { updated.chineseCatalog = true }
        apply(updated)
    }

    func setHSKUnits(_ units: Set<HSKLesson>) {
        var updated = preferences
        updated.hskUnits = units.isEmpty ? nil : units.sorted { ($0.book.rawValue, $0.unit) < ($1.book.rawValue, $1.unit) }
        apply(updated)
    }

    func setChineseCatalog(_ enabled: Bool) {
        var updated = preferences
        updated.chineseCatalog = enabled
        apply(updated)
    }

    func term(for deck: Deck) -> String? {
        display.term(for: deck)
    }

    func advancedCatalog(for deck: Deck) -> [AdvancedWord] {
        advancedCatalog(for: deck, settings: preferences)
    }

    private func advancedCatalog(for deck: Deck, settings: DeckPreferences) -> [AdvancedWord] {
        // Kullanıcının listesine aldığı hazır kelime iki kez gösterilmez.
        let own = (settings.customWords ?? []).filter { $0.deck == deck }
        let terms = Set(own.map(\.term))
        return bundled(for: deck).filter { !terms.contains($0.term) } + own
    }

    private func sortedBundled(_ deck: Deck) -> [AdvancedWord] {
        let key = bundledKey(deck)
        if let saved = sortedCache[key] { return saved }
        let sorted = bundled(for: deck).map { (Articles.split($0.term, deck: deck).noun, $0) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }.map(\.1)
        sortedCache[key] = sorted
        return sorted
    }

    /// Uygulamayla gelen açıklamalar Türkçedir. Başka anlam dilinde sözlüğe bırakılır.
    private func bundledKey(_ deck: Deck) -> String { deck.rawValue + (preferences.meaningCode(for: deck) == "tr" ? "|tr" : "") }

    private func bundled(for deck: Deck) -> [AdvancedWord] {
        let key = bundledKey(deck)
        if let saved = bundledCache[key] { return saved }
        let isTurkish = key.hasSuffix("|tr")
        let curated = bundledAdvancedWords.filter { $0.deck == deck }.map { word in
            guard !isTurkish else { return word }
            return AdvancedWord(deck: deck, level: word.level, term: word.term, grammar: word.grammar.components(separatedBy: " · ")[0], meaning: "", example: word.example)
        }
        func plain(_ word: AdvancedWord) -> String { Articles.fold(Articles.split(word.term, deck: deck).noun) }
        let known = Set(curated.map(plain))
        var words = curated
        if Self.includesLevelLists, let url = Bundle.main.url(forResource: "levels-\(deck.info.code)", withExtension: "tsv"), let text = try? String(contentsOf: url, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard parts.count == 3, deck.builtInLists.contains(String(parts[0])) else { continue }
                let word = AdvancedWord(deck: deck, level: String(parts[0]), term: String(parts[1]), grammar: String(parts[2]), meaning: "", example: "")
                if known.isEmpty || !known.contains(plain(word)) { words.append(word) }
            }
        }
        bundledCache[key] = words
        return words
    }

    // MARK: Anlamı olmayan hazır kelimeler

    private var meaningsFile: URL { archiveFile.deletingLastPathComponent().appending(path: "Anlamlar.json") }

    private func meaningKey(_ term: String, in deck: Deck) -> String {
        [deck.info.code, preferences.meaningCode(for: deck), term].joined(separator: "|")
    }

    private func bundledMeaning(_ term: String, in deck: Deck, language: String) -> String? {
        guard Self.usesBundledMeanings else { return nil }
        let code = deck.info.code
        if bundledMeanings[code] == nil { bundledMeanings[code] = BundledMeanings.load(code) }
        return bundledMeanings[code]?[term].flatMap { BundledMeanings.cell($0, language: language) }
    }

    /// Anlam dilindeki karşılık: önce uygulamayla gelen, sonra internetten alınıp saklanan.
    private func exactMeaning(_ term: String, in deck: Deck) -> String? {
        bundledMeaning(term, in: deck, language: preferences.meaningCode(for: deck)) ?? meanings[meaningKey(term, in: deck)]
    }

    /// Anlam dilinde karşılık yoksa İngilizcesi gösterilir.
    private func cachedMeaning(_ term: String, in deck: Deck) -> String? {
        exactMeaning(term, in: deck) ?? bundledMeaning(term, in: deck, language: "en")
    }

    /// Kelime kendi anlamını taşımıyorsa ve uygulamada da yoksa internete sorulur.
    func needsMeaning(_ term: String, _ meaning: String, in deck: Deck) -> Bool {
        guard deck != .chinese, exactMeaning(term, in: deck) == nil, !missing.contains(meaningKey(term, in: deck)) else { return false }
        guard let english = bundledMeaning(term, in: deck, language: "en") else { return meaning.isEmpty }
        return (meaning.isEmpty || meaning == english) && !BundledMeanings.complete.contains(preferences.meaningCode(for: deck))
    }

    /// Hazır Çince kelimenin anlamı. Katalogda yalnız İngilizcesi vardır.
    private func chineseMeaning(_ word: Word) -> String {
        bundledMeaning(word.hanzi, in: .chinese, language: preferences.meaningCode(for: .chinese)) ?? word.shortEnglish
    }

    /// Listeye taşınırken İngilizcesi kopyalanmış kelime de anlam diline uyar.
    private func localized(_ entry: VocabularyEntry) -> VocabularyEntry {
        guard let word = word(entry.term), entry.meaning.isEmpty || entry.meaning == word.shortEnglish else { return entry }
        var copy = VocabularyEntry(deck: entry.deck, level: entry.level, term: entry.term, pinyin: entry.pinyin, grammar: entry.grammar,
                                   meaning: chineseMeaning(word), example: entry.example, notes: entry.notes)
        copy.list = entry.list
        return copy
    }

    private func storedMeaning(_ term: String, in deck: Deck) -> String {
        if deck == .chinese { return preferences.chineseWords?.first { $0.term == term }?.meaning ?? word(term)?.shortEnglish ?? "" }
        return advancedCatalog(for: deck).first { $0.term == term }?.meaning ?? ""
    }

    private func completed(_ word: AdvancedWord) -> AdvancedWord {
        guard word.meaning.isEmpty, let found = cachedMeaning(word.term, in: word.deck) else { return word }
        return AdvancedWord(deck: word.deck, level: word.level, term: word.term, grammar: word.grammar, meaning: found, example: word.example, notes: word.notes)
    }

    enum MeaningState { case ready, loading, missing, offline, off }

    func meaningState(_ term: String, _ meaning: String, in deck: Deck) -> MeaningState {
        if !meaning.isEmpty || cachedMeaning(term, in: deck) != nil { return .ready }
        if !settings(for: deck).usesDictionary { return .off }
        if missing.contains(meaningKey(term, in: deck)) { return .missing }
        return Date.now < lookAgain ? .offline : .loading
    }

    /// Kartta ve ayrıntıda görünen kelimenin anlamını sözlükten alıp saklar.
    func findMeaning(of term: String, in deck: Deck) async {
        let key = meaningKey(term, in: deck)
        guard let lookup, settings(for: deck).usesDictionary, Date.now >= lookAgain, exactMeaning(term, in: deck) == nil, !missing.contains(key) else { return }
        let noun = Articles.split(term.components(separatedBy: .newlines)[0], deck: deck).noun
        do {
            if let found = try await lookup(noun, deck.info.code, preferences.meaningCode(for: deck)) {
                remember(found, key: key)
            } else {
                missing.insert(key)
            }
        } catch is CancellationError {
        } catch let busy as DictionaryBusy { lookAgain = Date.now.addingTimeInterval(min(max(busy.seconds, 5), 120))
        } catch { lookAgain = Date.now.addingTimeInterval(30) }
    }

    private func remember(_ meaning: String, key: String) {
        meanings[key] = meaning
        if let data = try? JSONEncoder().encode(meanings) { try? data.write(to: meaningsFile, options: .atomic) }
        publish(preferences)
    }

    /// Bugünkü ve sıradaki iki kelimenin eksik anlamlarını teker teker tamamlar.
    private func fillMeanings() {
        guard lookup != nil, !looking, Date.now >= lookAgain, let published else { return }
        let today = published.offset(on: .now)
        var wanted: [(Deck, String)] = []
        for deck in preferences.activeDecks where deck != .chinese && settings(for: deck).usesDictionary {
            let cards = published.words(for: deck)
            for step in 0..<min(3, cards.count) {
                let word = cards[(today + step) % cards.count]
                if needsMeaning(word.term, word.meaning, in: deck) { wanted.append((deck, word.term)) }
            }
        }
        guard !wanted.isEmpty else { return }
        looking = true
        Task { [weak self] in
            for (deck, term) in wanted {
                await self?.findMeaning(of: term, in: deck)
                guard let self, Date.now >= self.lookAgain else { break }
            }
            self?.looking = false
        }
    }

    func addWord(deck: Deck, level: String, term: String, meaning: String, example: String) throws {
        let term = term.trimmingCharacters(in: .whitespacesAndNewlines)
        let meaning = meaning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard deck != .chinese, preferences.collections(for: deck).contains(level), !term.isEmpty, !meaning.isEmpty else {
            throw ImportFailure.invalid("Dil, seviye, kelime ve anlam alanlarını doldur.")
        }
        // Seviye listesindeki anlamsız hazır kelime, kullanıcının eklemesini engellemez.
        guard !advancedCatalog(for: deck).contains(where: {
            $0.term.compare(term, options: .caseInsensitive) == .orderedSame && (!$0.meaning.isEmpty || isPersonal($0.term, in: deck))
        }) else {
            throw ImportFailure.invalid("Bu kelime seçili dilde zaten var.")
        }

        let now = Date.now
        var updated = preferences
        updated.customWords = (updated.customWords ?? []) + [
            AdvancedWord(deck: deck, level: level, term: term, grammar: "", meaning: meaning,
                         example: example.trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        preservePositions(deck, in: &updated, at: now)
        try savePreferences(updated, at: now)
    }

    func mark(_ deck: Deck, as list: CardList) {
        guard let term = term(for: deck) else { return }
        mark(term, in: deck, as: list)
    }

    func mark(_ term: String, in deck: Deck, as list: CardList) {
        guard preferences.lists?[deck]?[term] != list else { return }
        changeList(deck) { $0[term] = list }
    }

    func list(of term: String, in deck: Deck) -> CardList? { preferences.lists?[deck]?[term] }

    func toggle(_ term: String, in deck: Deck, _ target: CardList) {
        if list(of: term, in: deck) == target { remove(term, from: deck) } else { mark(term, in: deck, as: target) }
    }

    // MARK: Dilin kelime listesi

    /// Dilin bütün kelimeleri. Kullanıcının ekledikleri en üstte, en yeni önce.
    func entries(for deck: Deck) -> [VocabularyEntry] {
        if let saved = shownEntries[deck] { return saved }
        let all = allEntries(for: deck)
        shownEntries[deck] = all
        return all
    }

    private func allEntries(for deck: Deck) -> [VocabularyEntry] {
        if deck == .chinese {
            let personal = (preferences.chineseWords ?? []).reversed().map(localized)
            let own = Set(personal.map(\.term))
            return personal + catalog(hskEdition).ordered.filter { !own.contains($0.hanzi) }.map {
                VocabularyEntry(deck: .chinese, level: String($0.level), term: $0.hanzi, pinyin: $0.pinyin, meaning: chineseMeaning($0))
            }
        }
        let personal = (preferences.customWords ?? []).filter { $0.deck == deck }.reversed()
        let own = Set(personal.map(\.term))
        return (personal + sortedBundled(deck).filter { !own.contains($0.term) }).map(completed).map {
            VocabularyEntry(deck: deck, level: $0.level, term: $0.term, grammar: $0.grammar,
                            meaning: $0.meaning, example: $0.example, notes: $0.notes)
        }
    }

    /// Uygulamayla gelen kelime mi?
    func isBundled(_ term: String, in deck: Deck) -> Bool {
        deck == .chinese ? catalog(hskEdition).words[term] != nil : bundled(for: deck).contains { $0.term == term }
    }

    /// Kelimenin şu an durduğu liste.
    func list(holding term: String, in deck: Deck) -> String? {
        personalList(of: term, in: deck) ?? (deck == .chinese ? nil : bundled(for: deck).first { $0.term == term }?.level)
    }

    func isPersonal(_ term: String, in deck: Deck) -> Bool {
        deck == .chinese ? (preferences.chineseWords ?? []).contains { $0.term == term }
            : (preferences.customWords ?? []).contains { $0.deck == deck && $0.term == term }
    }

    func personalTerms(in deck: Deck) -> Set<String> {
        deck == .chinese ? Set((preferences.chineseWords ?? []).map(\.term)) : Set((preferences.customWords ?? []).filter { $0.deck == deck }.map(\.term))
    }

    /// Yalnız kullanıcının eklediği kelimeyi siler. Hazır kelimelere dokunmaz.
    func deleteWord(_ term: String, from deck: Deck) {
        guard isPersonal(term, in: deck) else { return }
        let now = Date.now
        var updated = preferences
        updated.lists?[deck]?.removeValue(forKey: term)
        updated.vocabularyReviews?.removeValue(forKey: VocabularyEntry(deck: deck, term: term, meaning: "").key)
        if deck == .chinese {
            updated.chineseWords?.removeAll { $0.term == term }
        } else {
            updated.customWords?.removeAll { $0.deck == deck && $0.term == term }
            preservePositions(deck, in: &updated, at: now)
        }
        apply(updated, at: now)
    }

    // MARK: Görüntüden ve Paylaş menüsünden gelenler

    struct CaptureNotice: Equatable {
        let deck: Deck
        let term: String
        let list: String
        let added: Bool
    }
    @Published private(set) var captureNotice: CaptureNotice?
    @Published private(set) var pending: [CaptureDraft] = []

    /// Kelimeyi kendi dilinin listesine ekler. Dil kapalıysa açar.
    @discardableResult
    func accept(_ draft: CaptureDraft) throws -> Bool {
        var draft = draft
        if let deck = draft.deck, draft.list == nil { draft.list = settings(for: deck).intake }
        guard let entry = draft.entry else { throw ImportFailure.invalid("Dil, kelime ve anlam gerekli.") }
        let list = draft.list ?? settings(for: entry.deck).intake
        var added = false
        if let old = existing(entry) {
            if storedMeaning(old.term, in: entry.deck).isEmpty {
                // Seviye listesindeki kelime, kullanıcının anlamıyla onun listesine girer.
                added = personalList(of: old.term, in: entry.deck) == nil
                file(VocabularyEntry(deck: old.deck, level: old.level, term: old.term, grammar: old.grammar, meaning: entry.meaning,
                                     example: entry.example, notes: entry.notes), in: list, meaning: entry.meaning)
            } else if personalList(of: old.term, in: entry.deck) != list { file(old, in: list) }
            if !decks.contains(entry.deck) { addDeck(entry.deck) }
            captureNotice = CaptureNotice(deck: entry.deck, term: old.term, list: list, added: added)
            return added
        } else { added = try merge([entry]).added == 1 }
        if !decks.contains(entry.deck) { addDeck(entry.deck) }
        captureNotice = CaptureNotice(deck: entry.deck, term: entry.term, list: list, added: added)
        return added
    }

    /// Aynı isim artikelsiz veya aynı artikelle kayıtlıysa yeniden eklenmez. "der See" ve "die See" ayrı kelimedir.
    private func existing(_ entry: VocabularyEntry) -> VocabularyEntry? {
        let new = Articles.split(entry.term, deck: entry.deck)
        let hasArticles = !Articles.choices(for: entry.deck).isEmpty
        let same = entries(for: entry.deck).filter { word in
            guard hasArticles else { return word.key == entry.key }
            let old = Articles.split(word.title, deck: entry.deck)
            guard Articles.fold(old.noun) == Articles.fold(new.noun) else { return false }
            if old.gender == new.gender { return true }
            guard old.gender == nil || new.gender == nil else { return false }
            // Almancada isim büyük harfle başlar: "essen" fiildir, "das Essen" isimdir.
            return entry.deck.rawValue != "Almanca" || old.noun.first?.isUppercase == new.noun.first?.isUppercase
        }
        // "essen" ile "das Essen" karışmasın: önce aynı yazım, sonra aynı harf büyüklüğü aranır.
        return same.first { $0.term == entry.term } ?? same.first { Articles.split($0.title, deck: entry.deck).noun == new.noun } ?? same.first
    }

    func undoCapture() {
        if let notice = captureNotice, notice.added { deleteWord(notice.term, from: notice.deck) }
        captureNotice = nil
    }

    func dismissCaptureNotice() { captureNotice = nil }

    func collectInbox(in folder: URL? = CaptureInbox.folder) {
        var waiting: [CaptureDraft] = []
        for (url, draft) in CaptureInbox.items(in: folder) {
            // Kayıt başarılı olmadan gelen dosya silinmez.
            if draft.isSure, draft.entry != nil, (try? accept(draft)) != nil {
                try? FileManager.default.removeItem(at: url)
            } else {
                waiting.append(draft)
            }
        }
        if waiting != pending { pending = waiting }
    }

    func discard(_ draft: CaptureDraft, in folder: URL? = CaptureInbox.folder) {
        for item in CaptureInbox.items(in: folder) where item.draft.id == draft.id { try? FileManager.default.removeItem(at: item.url) }
        pending.removeAll { $0.id == draft.id }
    }

    func remove(_ term: String, from deck: Deck) {
        changeList(deck) { $0.removeValue(forKey: term) }
    }

    func clearKnown(in deck: Deck) {
        changeList(deck) { $0 = $0.filter { $0.value != .known } }
    }

    private func changeList(_ deck: Deck, change: (inout [String: CardList]) -> Void) {
        let now = Date.now
        var updated = preferences
        var lists = updated.lists ?? [:]
        let previous = lists[deck, default: [:]]
        change(&lists[deck, default: [:]])
        guard lists[deck] != previous else { return }
        updated.lists = lists
        preservePositions(deck, in: &updated, at: now)
        apply(updated, at: now)
    }

    private func preserveAdvancedPosition(_ deck: Deck, level: String, in updated: inout DeckPreferences, at now: Date) {
        let key = deck.rawValue + level
        guard let position = preferences.positions[key] else { return }
        let oldRound = advancedRound(deck, level: level, settings: preferences)
        let newRound = advancedRound(deck, level: level, settings: updated)
        guard !oldRound.isEmpty, !newRound.isEmpty else {
            updated.positions.removeValue(forKey: key)
            return
        }
        let today = Rotation.day(at: now, calendar: updated.calendar)
        let index = position.position(count: oldRound.count, today: today, daily: updated.daily)
        let eligible = Set(newRound.map(\.term))
        let next = (oldRound[index...] + oldRound[..<index]).first { eligible.contains($0.term) }
        let nextIndex = newRound.firstIndex { $0.term == next?.term } ?? 0
        updated.positions[key] = Rotation(day: today, index: nextIndex)
    }

    func updateLoginStatus() {
        loginStatus = SMAppService.mainApp.status
    }

    func configureLoginOnFirstInstalledLaunch() {
        guard Bundle.main.bundleURL.deletingLastPathComponent().lastPathComponent == "Applications",
              !UserDefaults.standard.bool(forKey: "didConfigureLogin") else { return }
        updateLoginStatus()
        if loginStatus == .notRegistered { setLaunchAtLogin(true) }
        if loginStatus == .enabled || loginStatus == .requiresApproval {
            UserDefaults.standard.set(true, forKey: "didConfigureLogin")
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            UserDefaults.standard.set(true, forKey: "didConfigureLogin")
        } catch {
            self.error = String(localized: "Oturum açma ayarı değiştirilemedi. \(error.localizedDescription)")
        }
        updateLoginStatus()
    }

    func setDaily(_ daily: Bool) {
        guard preferences.daily != daily else { return }
        let now = Date.now
        let today = Rotation.day(at: now, calendar: preferences.calendar)
        var updated = preferences
        if preferences.daily {
            updated.positions = updated.positions.mapValues {
                Rotation(day: today, index: $0.index + max(0, today - $0.day))
            }
        } else {
            updated.positions = updated.positions.mapValues { Rotation(day: today, index: $0.index) }
        }
        updated.daily = daily
        apply(updated, at: now)
    }

    func refresh() { refresh(decks: decks) }

    func refresh(_ deck: Deck) { refresh(decks: [deck]) }

    private func refresh(decks: [Deck]) {
        let now = Date.now
        let today = Rotation.day(at: now, calendar: preferences.calendar)
        var updated = preferences
        for deck in decks where deck != .chinese || chineseCount > 0 {
            let rotation = rotation(for: deck, in: updated, today: today)
            let next = rotation.absolutePosition(today: today, daily: updated.daily) + 1
            updated.positions[updated.key(for: deck)] = Rotation(day: today, index: next)
        }
        apply(updated, at: now)
    }

    func handleRefreshURL(_ url: URL) {
        if url == HSK.refreshURL { refresh() }
    }

    private func archiveData(state: StudyState, preferences: DeckPreferences) throws -> Data {
        try JSONEncoder().encode(LocalArchive(version: 1, study: state, preferences: preferences,
                                             hsk: secondEdition.ordered, advanced: bundledAdvancedWords, app: Self.version))
    }

    func useArchiveFolderOnRestart(_ folder: URL) throws {
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        let target = folder.appending(path: archiveFile.lastPathComponent)
        if !FileManager.default.fileExists(atPath: target.path) {
            guard loadedPreferences else { throw ImportFailure.invalid("Önce mevcut arşivi aç.") }
            try archiveData(state: state, preferences: preferences).write(to: target, options: .withoutOverwriting)
        } else {
            let existing = try JSONDecoder().decode(LocalArchive.self, from: Data(contentsOf: target))
            guard existing.version == 1 else { throw ImportFailure.invalid("Desteklenmeyen arşiv sürümü.") }
        }
        try saveBookmark(for: folder, key: locationKey)
        archiveNotice = String(localized: "Seçilen arşiv uygulama yeniden açıldığında kullanılacak.")
    }

    func exportBackup(to parent: URL) throws {
        guard loadedPreferences else { throw ImportFailure.invalid("Mevcut arşiv açılamadı.") }
        let granted = parent.startAccessingSecurityScopedResource()
        defer { if granted { parent.stopAccessingSecurityScopedResource() } }
        let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
        let folder = parent.appending(path: "Wordseum Yedek-\(stamp)-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            try archiveData(state: state, preferences: preferences)
                .write(to: folder.appending(path: archiveFile.lastPathComponent), options: .atomic)
            let entries = (preferences.chineseWords ?? []) + secondEdition.ordered.map {
                VocabularyEntry(deck: .chinese, level: String($0.level), term: $0.hanzi, pinyin: $0.pinyin,
                                meaning: $0.english)
            } + (bundledAdvancedWords + (preferences.customWords ?? [])).map {
                VocabularyEntry(deck: $0.deck, level: $0.level, term: $0.term, grammar: $0.grammar,
                                meaning: $0.meaning, example: $0.example, notes: $0.notes)
            }
            try VocabularyEntry.csv(entries).write(to: folder.appending(path: "kelimeler.csv"), options: .atomic)
            if !state.course.isEmpty {
                let rows = state.course.map { word in
                    let fields = [String(word.level), String(word.unit), word.hanzi, word.turkish]
                    return fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
                        .joined(separator: ",")
                }
                let csv = (["level,unit,hanzi,tr"] + rows).joined(separator: "\n") + "\n"
                try Data(csv.utf8).write(to: folder.appending(path: "dersler.csv"), options: .atomic)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    func importVocabulary(_ url: URL) throws -> (added: Int, skipped: Int) {
        let granted = url.startAccessingSecurityScopedResource()
        defer { if granted { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if url.pathExtension.lowercased() == "csv" { return try merge(VocabularyEntry.parseCSV(data)) }
        let update = try JSONDecoder().decode(VocabularyUpdate.self, from: data)
        guard update.version == 1 else { throw ImportFailure.invalid("Desteklenmeyen güncelleme sürümü.") }
        return try merge(update.entries)
    }

    func merge(_ entries: [VocabularyEntry]) throws -> (added: Int, skipped: Int) {
        guard !entries.isEmpty else { throw ImportFailure.invalid("Güncelleme dosyasında kelime bulunamadı.") }
        var updated = preferences
        var chinese = updated.chineseWords ?? []
        var advanced = updated.customWords ?? []
        let normalize = { (deck: Deck, term: String) in VocabularyEntry(deck: deck, term: term, meaning: "").key }
        // Yedekteki hazır kelimelerin listesi yazmaz. Onlar HSK 2.0’dan gelir.
        let backup = entries.contains { $0.deck == .chinese && $0.list == nil } ? secondEdition.ordered : []
        var known = Set((catalog(hskEdition).ordered + backup).map { normalize(.chinese, $0.hanzi) })
        known.formUnion(chinese.map(\.key))
        known.formUnion((bundledAdvancedWords + advanced).map { normalize($0.deck, $0.term) })
        var changed = Set<Deck>()
        var added = 0
        for entry in entries {
            let term = entry.term.trimmingCharacters(in: .whitespacesAndNewlines)
            let meaning = entry.meaning.trimmingCharacters(in: .whitespacesAndNewlines)
            let pinyin = (entry.pinyin ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard entry.deck.isSupported else { throw ImportFailure.invalid("Bilinmeyen dil: \(entry.deck.rawValue)") }
            let fallback = entry.deck == .chinese ? String(min(word(term)?.level ?? 1, 6)) : updated.settings(for: entry.deck).intake
            let level = entry.level.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 } ?? fallback
            // Dosyadaki veya Paylaş menüsündeki yeni liste adı kendiliğinden açılır.
            let list = entry.deck == .chinese ? entry.list : level
            if let list, !updated.collections(for: entry.deck).contains(list) {
                guard list != Deck.everything, list.count <= 60 else { throw ImportFailure.invalid("Geçersiz liste adı: \(list)") }
                updated.deckSettings = updated.deckSettings ?? [:]
                updated.deckSettings![entry.deck.rawValue, default: DeckSettings()].lists.append(list)
            }
            // Seviye listesinden taşınmış kelimenin anlamı yedekte boş olabilir, sözlükten gelir.
            guard !term.isEmpty, !meaning.isEmpty || bundled(for: entry.deck).contains(where: { $0.term == term }) else {
                throw ImportFailure.invalid("Kelime ve anlam zorunlu.")
            }
            let key = normalize(entry.deck, term)
            // HSK kataloğundaki kelime de kullanıcının kendi listesine alınabilir.
            let isListed = entry.deck == .chinese && entry.list != nil && !chinese.contains { $0.key == key }
            guard known.insert(key).inserted || isListed else { continue }
            if entry.deck == .chinese {
                guard let hsk = Int(level), (1...6).contains(hsk), !pinyin.isEmpty else {
                    throw ImportFailure.invalid("Yeni Çince kelimede Pinyin ve 1–6 arası seviye gerekir.")
                }
                chinese.append(VocabularyEntry(deck: .chinese, level: String(hsk), term: term, pinyin: pinyin,
                                               grammar: entry.grammar, meaning: meaning, example: entry.example, notes: entry.notes, list: entry.list))
            } else {
                advanced.append(AdvancedWord(deck: entry.deck, level: level, term: term, grammar: entry.grammar ?? "",
                                             meaning: meaning, example: entry.example ?? "", notes: entry.notes))
            }
            changed.insert(entry.deck)
            added += 1
        }
        guard added > 0 else { return (0, entries.count) }
        updated.chineseWords = chinese
        updated.customWords = advanced
        let now = Date.now
        for deck in changed {
            preservePositions(deck, in: &updated, at: now)
        }
        try savePreferences(prepared(updated, study: state, at: now), at: now)
        return (added, entries.count - added)
    }

    func recordRPAnswer(lesson: String, correct: Bool, at date: Date = .now) {
        var updated = preferences
        var results = updated.rpResults ?? [:]
        var result = results[lesson] ?? RPResult(lastReviewed: date)
        result.attempts += 1
        if correct { result.correct += 1 }
        result.lastReviewed = date
        results[lesson] = result
        updated.rpResults = results
        do { try savePreferences(updated, at: date, syncWidget: false) }
        catch { showError(error) }
    }

    func markRPReviewed(lesson: String, at date: Date = .now) {
        var updated = preferences
        var results = updated.rpResults ?? [:]
        var result = results[lesson] ?? RPResult(lastReviewed: date)
        result.lastReviewed = date
        results[lesson] = result
        updated.rpResults = results
        do { try savePreferences(updated, at: date, syncWidget: false) }
        catch { showError(error) }
    }

    func selectRPVoice(_ identifier: String?) {
        var updated = preferences
        updated.rpVoice = identifier
        do { try savePreferences(updated, at: .now, syncWidget: false) }
        catch { showError(error) }
    }

    func nextReview(for deck: Deck, at date: Date = .now) -> VocabularyEntry? {
        let reviews = preferences.vocabularyReviews ?? [:]
        let chineseTerms = deck == .chinese ? chinesePool(preferences).map(\.hanzi) : []
        let eligible = deck == .chinese && (preferences.hskRange != nil || settings(for: .chinese).shown != nil) ? Set(chineseTerms) : nil
        let due = reviews.values.filter {
            $0.deck == deck && $0.due <= date && (eligible?.contains($0.term) ?? true)
        }.sorted {
            if $0.due == $1.due { return $0.term < $1.term }
            return $0.due < $1.due
        }
        for review in due {
            if let entry = reviewEntry(deck: deck, term: review.term) { return entry }
        }
        let terms: [String]
        if deck == .chinese {
            terms = chineseTerms
        } else {
            terms = advancedRound(deck, level: preferences.level(for: deck), settings: preferences).map(\.term)
        }
        let current = term(for: deck).map { [$0] } ?? []
        for term in current + terms {
            if let entry = reviewEntry(deck: deck, term: term), reviews[entry.key] == nil { return entry }
        }
        return nil
    }

    func gradeReview(_ entry: VocabularyEntry, remembered: Bool, at date: Date = .now) throws {
        var updated = preferences
        var reviews = updated.vocabularyReviews ?? [:]
        let review = reviews[entry.key] ?? VocabularyReview(deck: entry.deck, term: entry.term, due: date, interval: 0, attempts: 0)
        reviews[entry.key] = review.scheduled(remembered: remembered, at: date, calendar: updated.calendar)
        updated.vocabularyReviews = reviews
        try savePreferences(updated, at: date, syncWidget: false)
    }

    private func reviewEntry(deck: Deck, term: String) -> VocabularyEntry? {
        if deck == .chinese {
            if let personal = preferences.chineseWords?.first(where: { $0.term == term }) { return localized(personal) }
            guard let word = word(term) else { return nil }
            let translation = state.course.first(where: { $0.hanzi == term })?.turkish
            return VocabularyEntry(deck: deck, level: String(word.level), term: term, pinyin: word.pinyin,
                                   meaning: translation.flatMap { $0.isEmpty ? nil : $0 }
                                       ?? bundledMeaning(term, in: deck, language: preferences.meaningCode(for: deck)) ?? word.english)
        }
        guard let word = advancedCatalog(for: deck).first(where: { $0.term == term }) else { return nil }
        return VocabularyEntry(deck: deck, level: word.level, term: word.term, grammar: word.grammar,
                               meaning: completed(word).meaning, example: word.example, notes: word.notes)
    }

    func retryWidget() { publish(preferences) }
    func dismissError() { error = nil }
    func showError(_ error: Error) { self.error = error.localizedDescription }

    private func update(_ proposed: StudyState, useCourse: Bool = false) {
        var settings = preferences
        if useCourse { settings.chineseCatalog = false }
        let now = Date.now
        do { try savePreferences(prepared(settings, study: proposed, at: now), study: proposed, at: now) }
        catch { self.error = String(localized: "İlerleme kaydedilemedi. \(error.localizedDescription)") }
    }

    private func apply(_ proposed: DeckPreferences, at now: Date = .now) {
        do { try savePreferences(prepared(proposed, study: state, at: now), at: now) }
        catch { self.error = String(localized: "Deste ayarları kaydedilemedi. \(error.localizedDescription)") }
    }

    private func prepared(_ proposed: DeckPreferences, study state: StudyState, at now: Date) -> DeckPreferences {
        var updated = proposed
        let today = Rotation.day(at: now, calendar: updated.calendar)
        let catalog = updated.chineseCatalog ?? state.course.isEmpty
        let progress = (1...max(1, state.level)).map { String(state.progress[$0, default: 0]) }.joined(separator: ",")
        let scope: String
        if let range = updated.hskRange {
            let units = (1...6).map { String(state.progress[$0, default: 0]) }.joined(separator: ",")
            let mode = catalog ? "catalog" : "course:\(units)"
            let start = updated.hskBookRange?.start.rawValue ?? String(range.start)
            let end = updated.hskBookRange?.end.rawValue ?? String(range.end)
            scope = "\(mode):\(start)-\(end)"
        } else {
            scope = catalog ? "catalog:\(state.level)" : "course:\(progress)"
        }
        let shown = updated.settings(for: .chinese).shown
        let units = (updated.hskUnits ?? []).map { "\($0.book.rawValue).\($0.unit)" }.joined(separator: ",")
        let scopeKey = (shown.map { "list:\($0)" } ?? scope) + (updated.hskEdition == .three ? "|3.0" : "") + (units.isEmpty ? "" : "|" + units)
        let lists = updated.lists?[.chinese] ?? [:]
        let excluded = chinesePool(updated, study: state, excludingKnown: false).map(\.hanzi)
            .filter { lists[$0] == .known }.sorted()
        if updated.chineseSeed == nil || updated.chineseScope != scopeKey || updated.chineseExcluded != excluded {
            updated.chineseSeed = UInt64.random(in: .min ... .max)
            updated.chineseScope = scopeKey
            updated.chineseExcluded = excluded
            updated.chineseAvoidFirst = published?.display(on: now).chinese?.word.id
            updated.positions.removeValue(forKey: updated.key(for: .chinese))
        }
        if updated.advancedSeed == nil {
            updated.advancedSeed = UInt64.random(in: .min ... .max)
            for deck in [Deck.english, .french] {
                preservePositions(deck, in: &updated, at: now)
            }
        }
        for deck in updated.activeDecks {
            updated.positions[updated.key(for: deck)] = rotation(for: deck, in: updated, today: today)
        }
        return updated
    }

    private func savePreferences(_ updated: DeckPreferences, study proposed: StudyState? = nil,
                                 at now: Date, syncWidget: Bool = true) throws {
        guard loadedPreferences else { throw ImportFailure.invalid("Mevcut arşiv okunamadı.") }
        let newState = proposed ?? state
        let directory = archiveFile.deletingLastPathComponent()
        let manager = FileManager.default
        let data = try archiveData(state: newState, preferences: updated)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: archiveFile, options: .atomic)
        state = newState
        preferences = updated
        do {
            let backups = backupFolder
            try manager.createDirectory(at: backups, withIntermediateDirectories: true)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate]
            let date = formatter.string(from: now)
            try data.write(to: backups.appending(path: "\(date).json"), options: .atomic)
            let snapshots = try manager.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.range(of: #"^\d{4}-\d{2}-\d{2}\.json$"#, options: .regularExpression) != nil }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            for old in snapshots.dropFirst(14) { try manager.removeItem(at: old) }
            backupError = nil
        } catch { backupError = String(localized: "Otomatik yedek kaydedilemedi: \(error.localizedDescription)") }
        if syncWidget { publish(updated, at: now) }
    }

    private func rotation(for deck: Deck, in settings: DeckPreferences, today: Int) -> Rotation {
        if let saved = settings.positions[settings.key(for: deck)] { return saved }
        return Rotation(day: today, index: 0)
    }

    private func publish(_ settings: DeckPreferences, at now: Date = .now) {
        let calendar = settings.calendar
        let today = Rotation.day(at: now, calendar: calendar)
        let chinese = chinesePool(settings)
        let chineseStart = rotation(for: .chinese, in: settings, today: today)
            .absolutePosition(today: today, daily: settings.daily)
        let decks = settings.activeDecks
        func scheduledAdvanced(_ deck: Deck) -> [AdvancedWord] {
            guard decks.contains(deck) else { return [] }
            let round = advancedRound(deck, level: settings.level(for: deck), settings: settings)
            guard !round.isEmpty else { return [] }
            let start = rotation(for: deck, in: settings, today: today)
                .position(count: round.count, today: today, daily: settings.daily)
            // Bir yıllık kart yeter, widget dosyası büyümez.
            let length = settings.daily ? min(round.count, 366) : min(round.count, 3)
            return (0..<length).map { completed(round[(start + $0) % round.count]) }
        }

        let personal = (settings.chineseWords ?? []).reduce(into: [String: VocabularyEntry]()) { $0[$1.term] = $1 }
        let schedule = WidgetCards(
            start: calendar.startOfDay(for: now), daily: settings.daily, calendar: calendar,
            chinese: !decks.contains(.chinese) ? [] : chinese.compactMap { makeCard($0, language: state.language, personal: personal[$0.hanzi], in: settings) },
            english: scheduledAdvanced(.english),
            french: scheduledAdvanced(.french),
            chineseRotation: ChineseRotation(seed: settings.chineseSeed ?? 0, avoidFirst: settings.chineseAvoidFirst),
            chinesePosition: chineseStart,
            others: Dictionary(uniqueKeysWithValues: decks.filter { ![.chinese, .english, .french].contains($0) }
                .map { ($0.rawValue, scheduledAdvanced($0)) }),
            decks: decks,
            choices: Dictionary(uniqueKeysWithValues: Deck.catalog.map { ($0.deck.rawValue, settings.choice(for: $0.deck)) }))
        published = schedule
        display = schedule.display(on: now, strokes: strokes)
        fillMeanings()
        do {
            guard let file = widgetFile else { throw CocoaError(.fileNoSuchFile) }
            // The widget needs only the short meaning and example for advanced words.
            var preview = schedule
            preview.english = schedule.english.map(widgetPreview)
            preview.french = schedule.french.map(widgetPreview)
            preview.others = schedule.others?.mapValues { $0.map(widgetPreview) }
            try JSONEncoder().encode(preview).write(to: file, options: .atomic)
            widgetError = nil
        } catch {
            widgetError = String(localized: "Widget verisi yazılamadı. Uygulama ve widget’ın App Group imzasını kontrol et.")
        }
        WidgetCenter.shared.reloadTimelines(ofKind: HSK.widgetKind)
    }

    private func advancedRound(_ deck: Deck, level: String, settings: DeckPreferences) -> [AdvancedWord] {
        let lists = settings.lists?[deck] ?? [:]
        let picked = Deck.selection(level)
        var pool = advancedCatalog(for: deck, settings: settings).filter {
            (picked.isEmpty || picked.contains($0.level)) && lists[$0.term] != .known
        }
        if let seed = settings.advancedSeed {
            let key = (deck.rawValue + level).utf8.reduce(seed) { ($0 &* 1099511628211) ^ UInt64($1) }
            var random = RoundRandom(state: key)
            pool.shuffle(using: &random)
        }
        return PriorityRotation.round(pool) { lists[$0.term] == .important }
    }

    private func widgetPreview(_ word: AdvancedWord) -> AdvancedWord {
        var preview = word
        preview.notes = nil
        return preview
    }

    private func showScheduledCard(at date: Date) {
        fillMeanings()
        guard let published, published.daily else { return }
        if !published.calendar.isDate(published.start, inSameDayAs: date) {
            publish(preferences, at: date)
        }
    }

    private func makeCard(_ learned: CourseWord, language: MeaningLanguage, personal: VocabularyEntry?, in settings: DeckPreferences? = nil) -> Card? {
        let lesson = textbookLesson(for: learned.hanzi, level: learned.level, in: settings)
        if let personal = personal.map(localized) {
            let reading = Reading(pinyin: personal.pinyin ?? "", meanings: [personal.meaning])
            return Card(word: Word(hanzi: personal.term, level: learned.level, readings: [reading]),
                        courseLevel: learned.level, unit: 0, fullMeaning: personal.meaning,
                        shortMeaning: personal.meaning, meaningLanguage: .turkish, diagrams: [],
                        example: personal.example, notes: personal.notes, textbookLesson: lesson, list: personal.list ?? Deck.personalLevel)
        }
        guard let word = word(learned.hanzi) else { return nil }
        // Kullanıcının ders listesindeki Türkçe anlam önceliklidir.
        let usesCourse = preferences.meaningCode(for: .chinese) == "tr" && !learned.turkish.isEmpty
        let bundled = usesCourse ? nil : bundledMeaning(word.hanzi, in: .chinese, language: preferences.meaningCode(for: .chinese))
        let actualLanguage: MeaningLanguage = language == .turkish && !learned.turkish.isEmpty ? .turkish : .english
        return Card(
            word: word, courseLevel: learned.level, unit: learned.unit,
            fullMeaning: actualLanguage == .turkish ? learned.turkish : bundled ?? word.english,
            shortMeaning: actualLanguage == .turkish ? learned.turkish : bundled ?? word.shortEnglish,
            meaningLanguage: actualLanguage,
            diagrams: [], textbookLesson: lesson
        )
    }
}

private func saveBookmark(for folder: URL, key: String) throws {
    let bookmark = try folder.bookmarkData(options: .withSecurityScope,
                                           includingResourceValuesForKeys: nil, relativeTo: nil)
    UserDefaults.standard.set(bookmark, forKey: key)
}
