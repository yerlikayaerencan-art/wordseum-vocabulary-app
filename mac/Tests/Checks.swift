import Foundation
import NaturalLanguage

@main
struct Checks {
    @MainActor static func main() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        // Bağımsız iki parça: "levels" ve geri kalanı. İkisi aynı anda çalıştırılabilir.
        StudyStore.usesBundledMeanings = false
        let part = ProcessInfo.processInfo.environment["HSK_CHECKS"]
        if part != "base" { try await checkMeanings(); try await checkLevels() }
        if part == "levels" { return }
        StudyStore.includesLevelLists = false
        if let archive = ProcessInfo.processInfo.environment["HSK_RANGE_TEST_ARCHIVE"] {
            try checkHSKRange(archive: URL(fileURLWithPath: archive))
        }
        try checkWholeLevels()
        let catalog = try HSK.resource("hsk2", as: [Word].self)
        let strokes = try HSK.resource("strokes", as: StrokeCatalog.self).characters
        let rotation = ChineseRotation(seed: 21439, avoidFirst: "你")
        let asCard: (Word) -> Card = {
            Card(word: $0, courseLevel: $0.level, unit: 0, fullMeaning: "",
                 shortMeaning: "", meaningLanguage: .english, diagrams: [])
        }
        for level in 1...6 {
            let pool = catalog.filter { $0.level <= level }.map(asCard)
            let count = pool.count
            let rounds = rotation.window(pool, start: 0, length: count * 3)
            for start in stride(from: 0, to: rounds.count, by: count) {
                let round = rounds[start..<start + count]
                precondition(Set(round.map(\.word.id)) == Set(pool.map(\.word.id)))
                if start > 0 { precondition(round.first != rounds[start - 1]) }
                precondition(rotation.window(pool, start: start + count - 3, length: 3) == Array(round.suffix(3)))
            }
            precondition(Array(rounds.prefix(count)) != Array(rounds.dropFirst(count).prefix(count)))
        }
        for size in 0...8 {
            let pool = catalog.prefix(size).map(asCard)
            for seed in 0..<100 {
                let rotation = ChineseRotation(seed: UInt64(seed), avoidFirst: pool.first?.word.id)
                let cards = rotation.window(pool, start: 0, length: size * 10)
                if size > 1 {
                    precondition(cards.first != pool.first)
                    precondition(zip(cards, cards.dropFirst()).allSatisfy { $0.0 != $0.1 })
                }
                if size > 0 {
                    for start in stride(from: 0, to: cards.count, by: size) {
                        let round = cards[start..<start + size]
                        precondition(Set(round.map(\.word.id)).count == size)
                        precondition(rotation.window(pool, start: start, length: size) == Array(round))
                    }
                }
            }
        }
        print("PASS  Six HSK catalog scopes, independent lookups, round boundaries, and pools of zero to eight cards")

        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let widget = dir.appending(path: "cards-v3.json")
        let preferencesFile = dir.appending(path: "decks.json")
        var legacy = try JSONSerialization.jsonObject(with: JSONEncoder().encode(DeckPreferences())) as! [String: Any]
        legacy["chineseSeed"] = 123
        legacy["chineseScope"] = "catalog:1"
        try JSONSerialization.data(withJSONObject: legacy).write(to: preferencesFile)

        let store = StudyStore(stateDirectory: dir, widgetFile: widget)
        precondition(store.error == nil && store.widgetError == nil)
        func readSchedule() throws -> WidgetCards {
            try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
        }
        func terms(_ display: DisplayCard) -> [String?] {
            [display.chinese?.word.id, display.english?.term, display.french?.term]
        }
        let initial = try readSchedule()
        let date = Date.now
        precondition(terms(initial.display(on: date, strokes: strokes)) == terms(store.display))
        precondition(initial.display(on: date, strokes: strokes).chinese == store.card)
        let later = initial.calendar.date(byAdding: .day, value: 90, to: initial.start)!
        let timeline = initial.displays(starting: later, length: 8, strokes: strokes)
        precondition(Set(timeline.compactMap { $0.chinese?.word.id }).count == 8)
        for (offset, entry) in timeline.enumerated() {
            let day = initial.calendar.date(byAdding: .day, value: offset, to: later)!
            precondition(initial.display(on: day, strokes: strokes) == entry)
        }
        let old = WidgetCards(start: initial.start, daily: true, calendar: initial.calendar,
                              chinese: [store.card!], english: [], french: [])
        let decodedOld = try JSONDecoder().decode(WidgetCards.self, from: JSONEncoder().encode(old))
        precondition(decodedOld.display(on: later).chinese == store.card)
        store.setDaily(false)
        precondition(terms(store.display) == terms(initial.display(on: date)))
        store.setDaily(true)
        precondition(terms(store.display) == terms(initial.display(on: date)))
        store.setDaily(false)
        print("PASS  Legacy preferences and widget payload, daily/manual toggle, shared snapshot and day-90 timeline")

        for deck in Deck.defaults {
            let term = store.term(for: deck)!
            let otherDecks = Deck.defaults.filter { $0 != deck }
            let others = otherDecks.map(store.term(for:))
            store.mark(deck, as: .important)
            precondition(store.preferences.words(in: .important, deck: deck) == [term])
            precondition(store.term(for: deck) == term)
            precondition(otherDecks.map(store.term(for:)) == others)
            store.remove(term, from: deck)
            precondition(store.preferences.words(in: .important, deck: deck).isEmpty)

            let known = store.term(for: deck)!
            store.mark(deck, as: .known)
            precondition(store.preferences.words(in: .known, deck: deck) == [known])
            for _ in 0..<5 {
                precondition(store.term(for: deck) != known)
                store.refresh(deck)
                precondition(otherDecks.map(store.term(for:)) == others)
                let snapshot = try readSchedule()
                precondition(terms(snapshot.display(on: .now)) == terms(store.display))
            }
            store.remove(known, from: deck)
            precondition(store.preferences.words(in: .known, deck: deck).isEmpty)
            let reset = store.term(for: deck)!
            store.mark(deck, as: .known)
            let important = store.term(for: deck)!
            store.mark(deck, as: .important)
            store.clearKnown(in: deck)
            precondition(store.preferences.words(in: .known, deck: deck).isEmpty)
            precondition(store.preferences.words(in: .important, deck: deck) == [important])
            precondition(store.preferences.lists?[deck]?[reset] == nil)
        }
        let reopened = StudyStore(stateDirectory: dir, widgetFile: widget)
        precondition(reopened.display == store.display)
        for deck in Deck.defaults {
            precondition(reopened.preferences.words(in: .important, deck: deck)
                         == store.preferences.words(in: .important, deck: deck))
        }
        print("PASS  All three decks: important, known, remove, reset, per-language refresh, isolation and restart")

        for level in Deck.english.builtInLists where reopened.advancedCatalog(for: .english).contains(where: { $0.level == level }) {
            reopened.setDeckLevel(level, for: .english)
            precondition(reopened.display.english?.level == level)
        }
        for level in Deck.french.builtInLists where reopened.advancedCatalog(for: .french).contains(where: { $0.level == level }) {
            reopened.setDeckLevel(level, for: .french)
            precondition(reopened.display.french?.level == level)
        }
        let before = terms(reopened.display)
        reopened.handleRefreshURL(HSK.appURL)
        precondition(terms(reopened.display) == before)
        reopened.handleRefreshURL(HSK.refreshURL)
        precondition(zip(before, terms(reopened.display)).allSatisfy { $0.0 != $0.1 })
        let afterWidget = terms(reopened.display)
        reopened.refresh()
        precondition(zip(afterWidget, terms(reopened.display)).allSatisfy { $0.0 != $0.1 })
        reopened.retryWidget()
        let snapshot = try readSchedule()
        precondition(terms(snapshot.display(on: .now)) == terms(reopened.display))
        precondition(StudyStore(stateDirectory: dir, widgetFile: widget).display == reopened.display)
        print("PASS  All English/French levels, global and widget URL refresh, widget resend and restart")

        let bundled = try HSK.resource("advanced", as: [AdvancedWord].self)
        let additions: [(Deck, String, String)] = [
            (.english, "C2", "Test English Card"),
            (.french, "C1", "Carte d’essai ajoutée")
        ]
        var stored = reopened
        for (deck, level, term) in additions {
            stored.setDeckLevel(level, for: deck)
            stored.setDaily(true)
            let before = terms(stored.display)
            let listsBefore = stored.preferences.lists
            try stored.addWord(deck: deck, level: level, term: "  \(term)  ",
                               meaning: " Test anlamı ", example: " Örnek. ")
            precondition(terms(stored.display) == before && stored.preferences.lists == listsBefore)
            let added = stored.advancedCatalog(for: deck).first { $0.term == term }!
            precondition(added.meaning == "Test anlamı" && added.example == "Örnek.")
            let original = bundled.filter { $0.deck == deck && $0.level == level }
            let published = try readSchedule()
            let pool = deck == .english ? published.english : published.french
            let known = stored.preferences.words(in: .known, deck: deck)
            let expected = Set(original.map(\.term) + [term]).subtracting(known)
            precondition(Set(pool.map(\.term)) == expected)
            precondition(pool.allSatisfy { $0.deck == deck && $0.level == level })
            precondition(pool.map(\.term).filter { !stored.preferences.words(in: .important, deck: deck).contains($0) }
                         != original.map(\.term).filter { !known.contains($0) && !stored.preferences.words(in: .important, deck: deck).contains($0) } + [term])
            for index in pool.indices {
                precondition(pool[index].term != pool[(index + 1) % pool.count].term)
            }

            stored.setDaily(false)
            var seen = Set<String>()
            for _ in pool {
                seen.insert(stored.term(for: deck)!)
                stored.refresh(deck)
            }
            precondition(seen == expected && seen.contains(term))
            let afterRefresh = stored.display
            stored = StudyStore(stateDirectory: dir, widgetFile: widget)
            precondition(stored.display == afterRefresh)
            precondition(stored.advancedCatalog(for: deck).contains(added))

            for invalid in [(deck, level, term.uppercased(), "anlam"), (deck, level, " ", "anlam"),
                            (deck, level, "Geçersiz kayıt", " "), (deck, "HSK 1", "Geçersiz kayıt", "anlam"),
                            (Deck.chinese, level, "Geçersiz kayıt", "anlam")] {
                let before = try Data(contentsOf: stored.archiveFile)
                do {
                    try stored.addWord(deck: invalid.0, level: invalid.1, term: invalid.2, meaning: invalid.3, example: "")
                    preconditionFailure("Invalid word saved")
                } catch {}
                let after = try Data(contentsOf: stored.archiveFile)
                precondition(before == after)
            }
        }
        precondition(stored.preferences.customWords?.count == 2)
        for deck in [Deck.english, .french] {
            let bundledDeck = bundled.filter { $0.deck == deck }
            precondition(stored.advancedCatalog(for: deck).filter { bundledDeck.contains($0) } == bundledDeck)
        }
        print("PASS  English and French additions, input validation, shuffled and isolated pools, widget schedule, and restart")

        let course = Array(catalog.filter { $0.level == 1 }.prefix(6)).map(\.hanzi)
            + Array(catalog.filter { $0.level == 2 }.prefix(3)).map(\.hanzi)
        let csv = dir.appending(path: "course.csv")
        try ("level,unit,hanzi,tr\n" + course.enumerated().map { index, term in
            "\(index < 6 ? 1 : 2),\(index < 3 || index >= 6 ? 1 : 2),\(term),Türkçe"
        }.joined(separator: "\n")).write(to: csv, atomically: true, encoding: .utf8)
        stored.loadCourse(csv)
        precondition(!stored.chineseCatalog && stored.chineseCount == 0 && stored.card == nil)
        precondition(stored.units == [0, 1, 2])
        stored.setLanguage(.turkish)
        stored.setUnit(1)
        let expected = Set(course.prefix(3))
        precondition(stored.chineseCount == expected.count)
        let marked = stored.term(for: .chinese)!
        stored.mark(.chinese, as: .important)
        precondition(stored.preferences.words(in: .important, deck: .chinese).contains(marked))
        var firstRound = Set<String>()
        for _ in expected {
            precondition(stored.card?.shortMeaning == "Türkçe")
            firstRound.insert(stored.term(for: .chinese)!)
            stored.refresh(.chinese)
        }
        precondition(firstRound == expected)
        stored.mark(.chinese, as: .known)
        let remaining = stored.preferences.words(in: .known, deck: .chinese)
        precondition(remaining.count == 1 && stored.chineseCount == 2)
        let twoCard = stored.term(for: .chinese)
        stored.refresh(.chinese)
        precondition(stored.term(for: .chinese) != twoCard)
        stored.refresh(.chinese)
        precondition(stored.term(for: .chinese) == twoCard)
        stored.setUnit(2)
        precondition(stored.chineseCount == 5)
        stored.setLevel(2)
        precondition(stored.units == [0, 1] && stored.chineseCount == 5)
        stored.setUnit(1)
        precondition(stored.chineseCount == 8)
        stored.clearKnown(in: .chinese)
        precondition(stored.chineseCount == 9)
        stored.setChineseCatalog(true)
        for level in 1...6 {
            stored.setLevel(level)
            precondition(stored.chineseCount == catalog.filter { $0.level <= level }.count)
            precondition(stored.card!.word.level <= level)
        }
        stored.setChineseCatalog(false)
        precondition(stored.chineseCount == 9)
        print("PASS  Chinese catalog/unit selection, per-level progress, known exclusion/reset, priority tagging, and translated course cards")
        try stored.exportBackup(to: dir)
        let folders = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        let backup = folders.first { $0.lastPathComponent.hasPrefix("Wordseum Yedek-") }!
        let exportedArchive = try JSONDecoder().decode(LocalArchive.self, from: Data(contentsOf: backup.appending(path: "Diller-Cemberi.json")))
        precondition(exportedArchive.advanced == bundled)
        precondition(exportedArchive.hsk == catalog)
        precondition(exportedArchive.preferences.customWords == stored.preferences.customWords)
        let exportedVocabulary = try VocabularyEntry.parseCSV(Data(contentsOf: backup.appending(path: "kelimeler.csv")))
        precondition(exportedVocabulary.count == bundled.count + catalog.count + 2)
        let exportedCSV = try String(contentsOf: backup.appending(path: "dersler.csv"), encoding: .utf8)
        let reparsed = try CourseImport.parse(exportedCSV, catalog: Dictionary(uniqueKeysWithValues: catalog.map { ($0.hanzi, $0) }))
        precondition(reparsed.map(\.hanzi) == stored.state.course.map(\.hanzi))
        precondition(reparsed.map(\.turkish) == stored.state.course.map(\.turkish))
        let english = VocabularyEntry(deck: .english, term: "RP-test phrase", meaning: "sınama, \"not\"", example: "Example.", notes: "line one\nline two")
        let french = VocabularyEntry(deck: .french, term: "RP-test-français", meaning: "örnek")
        let chinese = VocabularyEntry(deck: .chinese, term: "测试卡甲乙", pinyin: "cèshì kǎ jiǎyǐ", meaning: "deneme kartı", example: "这是一个测试。")
        let imported = [english, french, chinese]
        let updateFile = dir.appending(path: "update.json")
        try JSONEncoder().encode(VocabularyUpdate(version: 1, entries: imported)).write(to: updateFile)
        let outcome = try stored.importVocabulary(updateFile)
        precondition(outcome.added == 3 && outcome.skipped == 0)
        let updateCSV = dir.appending(path: "update.csv")
        try VocabularyEntry.csv(imported).write(to: updateCSV)
        let repeatOutcome = try stored.importVocabulary(updateCSV)
        precondition(repeatOutcome.added == 0 && repeatOutcome.skipped == 3)
        let caseRepeat = try stored.merge([VocabularyEntry(deck: .english, term: " RP-TEST PHRASE ", meaning: "farklı")])
        precondition(caseRepeat.skipped == 1)
        let beforeInvalid = try Data(contentsOf: stored.archiveFile)
        do {
            _ = try stored.merge([
                VocabularyEntry(deck: .english, term: "valid-first", meaning: "anlam"),
                VocabularyEntry(deck: .chinese, term: "缺拼音甲", meaning: "anlam")
            ])
            preconditionFailure("Partial import should fail")
        } catch {}
        let afterInvalid = try Data(contentsOf: stored.archiveFile)
        precondition(afterInvalid == beforeInvalid)
        stored.recordRPAnswer(lesson: "front-vowels", correct: true)
        stored.recordRPAnswer(lesson: "front-vowels", correct: false)
        let replay = StudyStore(stateDirectory: dir, widgetFile: widget)
        precondition(replay.preferences.rpResults?["front-vowels"]?.attempts == 2)
        precondition(replay.preferences.rpResults?["front-vowels"]?.correct == 1)
        precondition(replay.preferences.chineseWords?.first?.example == chinese.example)
        precondition(replay.advancedCatalog(for: .english).contains { $0.term == english.term && $0.notes == english.notes })
        let reviewDate = Date.now
        let firstReview = replay.nextReview(for: .english, at: reviewDate)!
        try replay.gradeReview(firstReview, remembered: false, at: reviewDate)
        precondition(replay.nextReview(for: .english, at: reviewDate)?.key != firstReview.key)
        precondition(replay.nextReview(for: .english, at: reviewDate.addingTimeInterval(601))?.key == firstReview.key)
        try replay.gradeReview(firstReview, remembered: true, at: reviewDate.addingTimeInterval(601))
        precondition(replay.preferences.vocabularyReviews?[firstReview.key]?.interval == 1)
        let afterReviewRestart = StudyStore(stateDirectory: dir, widgetFile: widget)
        precondition(afterReviewRestart.preferences.vocabularyReviews?[firstReview.key]?.attempts == 2)
        print("PASS  Spaced review scheduling, recall intervals and reopen")
        let snapshots = try FileManager.default.contentsOfDirectory(at: dir.appending(path: "Diller-Cemberi-Yedekler"), includingPropertiesForKeys: nil)
        let automaticBackup = try JSONDecoder().decode(LocalArchive.self, from: Data(contentsOf: snapshots.last!))
        precondition(automaticBackup.preferences.rpResults?["front-vowels"]?.attempts == 2)
        print("PASS  Three-language JSON and CSV, deduplication, atomic validation, daily backup and RP tracking")
        print("PASS  JSON backup and CSV reimport")

        try checkLists()
        try checkUpgradeKeepsLists()
        checkReader()
        let german = Deck(rawValue: "Almanca")
        let frenchBefore = replay.preferences.words(in: .important, deck: .french)
        replay.addDeck(german)
        precondition(replay.decks == Deck.defaults + [german] && replay.term(for: german) == nil)
        try replay.addWord(deck: german, level: Deck.personalLevel, term: "die Sehnsucht", meaning: "özlem", example: "Sie spürt Sehnsucht.")
        _ = try replay.merge([VocabularyEntry(deck: german, term: "das Gift", meaning: "zehir"),
                              VocabularyEntry(deck: .english, term: "das Gift", meaning: "ayrı liste")])
        precondition(Set(replay.advancedCatalog(for: german).map(\.term)) == ["die Sehnsucht", "das Gift"])
        precondition(replay.advancedCatalog(for: .french).allSatisfy { $0.deck == .french })
        replay.mark(german, as: .important)
        replay.removeDeck(.chinese)
        replay.removeDeck(german)
        precondition(replay.decks == [.french, .english] && replay.card == nil && replay.term(for: german) == nil)
        let hidden = try readSchedule().display(on: .now)
        precondition(hidden.decks == [.french, .english] && hidden.chinese == nil && hidden.others.isEmpty)
        replay.setDecks([german, .chinese, german, Deck(rawValue: "Marsça")])
        precondition(replay.decks == [german, .chinese] && replay.card != nil)
        precondition(replay.advancedCatalog(for: german).count == 2)
        precondition(replay.preferences.words(in: .important, deck: german).count == 1)
        precondition(replay.preferences.words(in: .important, deck: .french) == frenchBefore)
        let shown = try readSchedule().display(on: .now)
        precondition(shown.others[german.rawValue]?.term == replay.term(for: german))
        let germanTerm = replay.term(for: german)
        replay.setDaily(false)
        replay.mark(german, as: .known)
        precondition(replay.term(for: german) != nil && replay.term(for: german) != germanTerm)
        precondition(replay.nextReview(for: german) != nil)
        replay.setDecks([])
        replay.removeDeck(german)
        replay.removeDeck(.chinese)
        precondition(replay.decks == [.chinese])
        precondition(StudyStore(stateDirectory: dir, widgetFile: widget).decks == [.chinese])
        do {
            _ = try replay.merge([VocabularyEntry(deck: Deck(rawValue: "Marsça"), term: "x", meaning: "y")])
            preconditionFailure("Unknown language accepted")
        } catch {}
        print("PASS  Adding, removing and reordering languages keeps every list separate and stored")

        let box = dir.appending(path: "Gelen")
        var shared = CaptureDraft(deck: german, term: "der Zeitgeist", meaning: "çağın ruhu", isSure: true)
        try CaptureInbox.add(shared, to: box)
        try CaptureInbox.add(CaptureDraft(deck: .french, term: "lénifiant"), to: box)
        replay.collectInbox(in: box)
        precondition(replay.decks == [.chinese, german] && replay.captureNotice?.added == true)
        precondition(replay.entries(for: german).first?.term == "der Zeitgeist" && replay.isPersonal("der Zeitgeist", in: german))
        precondition(replay.pending.map(\.term) == ["lénifiant"] && CaptureInbox.items(in: box).count == 1)
        replay.discard(replay.pending[0], in: box)
        precondition(replay.pending.isEmpty && CaptureInbox.items(in: box).isEmpty)
        shared.id = UUID()
        try CaptureInbox.add(shared, to: box)
        replay.collectInbox(in: box)
        precondition(replay.captureNotice?.added == false && replay.entries(for: german).filter { $0.term == "der Zeitgeist" }.count == 1)
        replay.undoCapture()
        precondition(replay.isPersonal("der Zeitgeist", in: german))
        replay.deleteWord("der Zeitgeist", from: german)
        precondition(!replay.isPersonal("der Zeitgeist", in: german) && replay.entries(for: german).count == 2)
        let bundledTerm = bundled.first { $0.deck == .french }!.term
        replay.deleteWord(bundledTerm, from: .french)
        precondition(replay.entries(for: .french).contains { $0.term == bundledTerm })
        try replay.accept(CaptureDraft(deck: .chinese, term: "测试词乙", meaning: "deneme"))
        precondition(replay.entries(for: .chinese).first?.pinyin?.isEmpty == false)
        replay.undoCapture()
        precondition(!replay.isPersonal("测试词乙", in: .chinese))
        print("PASS  Share inbox, duplicate capture, undo and deleting only personal words")
        try checkArticles(store: replay)
    }

    @MainActor private static func checkArticles(store: StudyStore) throws {
        // Görüntüdeki yazı → beklenen kayıt. nil: artikel kullanıcıya sorulmalı.
        let cases: [([String], String?)] = [
            (["Sehnsucht", "Substantiv, f", "Sie hat Sehnsucht nach dem Meer und nach der Heimat."], "die Sehnsucht"),
            (["Sehnsucht", "Sie spürte eine tiefe Sehnsucht nach dem Meer."], "die Sehnsucht"),
            (["Tisch", "Der Tisch steht in der Küche neben dem Fenster."], "der Tisch"),
            (["Tisch", "Ich habe gestern einen neuen Tisch gekauft."], "der Tisch"),
            (["Haus", "Wir haben das alte Haus im letzten Jahr verkauft."], "das Haus"),
            (["Tisch", "Das ist ein Tisch und kein Stuhl, mein Freund."], nil),
            (["Frau", "Ich habe das Buch mit der Frau gelesen."], nil),
            (["laufen", "Wir laufen jeden Tag zusammen durch den Park."], "laufen"),
            (["die Katze", "Die Katze schläft den ganzen Tag auf dem Sofa."], "die Katze"),
            (["Freiheit", "Freiheit bedeutet für mich, jeden Tag selbst zu entscheiden."], "die Freiheit"),
            (["dépaysement", "Le dépaysement m'a fait beaucoup de bien cet été."], "le dépaysement"),
            (["odeur", "Il y avait une odeur étrange dans toute la maison."], "l’odeur"),
            (["étayer", "Il faut étayer cet argument avec des chiffres précis."], "étayer"),
            (["madrugada", "La madrugada es el momento más tranquilo del día."], "la madrugada"),
            (["agua", "El agua de este río está muy fría en invierno."], "el agua"),
            (["studente", "Lo studente ha studiato tutta la notte per l'esame."], "lo studente"),
            (["amica", "Maria è una amica di mia sorella da molti anni."], "l’amica")
        ]
        let sentence = "Il mange une pomme dans la cuisine."
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        tagger.string = sentence
        tagger.setLanguage(.french, range: sentence.startIndex..<sentence.endIndex)
        let knowsFrench = tagger.tag(at: sentence.range(of: "mange")!.lowerBound, unit: .word, scheme: .lexicalClass).0 == .verb
        var failures: [String] = []
        for (lines, expected) in cases {
            let draft = CaptureReader.draft(from: lines.enumerated().map { CaptureLine(text: $1, height: $0 == 0 ? 2 : 1, top: Double($0) * 3) }, decks: Deck.defaults)
            let actual = draft.needsArticle || draft.isArticleGuess == true ? nil : draft.title
            // macOS'un Fransızca dilbilgisi verisi yoksa fiil tanınmaz, uygulama kullanıcıya sorar.
            if expected == "étayer", actual == nil, !knowsFrench { print("      SKIP  no French grammar data on this Mac: étayer is asked"); continue }
            if actual != expected { failures.append("\(lines) → \(actual ?? "sor") (\(draft.deck?.rawValue ?? "-"), \(draft.title)), beklenen \(expected ?? "sor")") }
        }
        failures.forEach { print("FAIL  \($0)") }
        precondition(failures.isEmpty)

        let german = Deck(rawValue: "Almanca")
        var tisch = CaptureDraft(deck: german, term: "Tisch", meaning: "masa")
        precondition(tisch.needsArticle && tisch.entry == nil)
        do { try store.accept(tisch); preconditionFailure("Noun saved without its article") } catch {}
        tisch.gender = .masculine
        precondition(tisch.entry?.term == "der Tisch" && tisch.entry?.grammar == "isim, eril")
        let first = try store.accept(tisch), again = try store.accept(CaptureDraft(deck: german, term: "der Tisch", meaning: "masa"))
        precondition(first && !again)
        let lake = try store.accept(CaptureDraft(deck: german, term: "der See", meaning: "göl"))
        let sea = try store.accept(CaptureDraft(deck: german, term: "die See", meaning: "deniz"))
        precondition(lake && sea)
        // "essen" ile "das Essen" ayrı kelimedir, hazır listedeki benzeri yerine geçmez.
        var verb = CaptureDraft(deck: german, term: "essen", meaning: "yemek yemek")
        verb.isNoun = false
        try store.accept(verb)
        try store.accept(CaptureDraft(deck: german, term: "das Essen", meaning: "yemek"))
        precondition(["essen", "das Essen"].allSatisfy { term in store.entries(for: german).contains { $0.term == term && $0.level == store.settings(for: german).intake } })
        let bundled = store.advancedCatalog(for: .french).first { $0.term == "désinvolture" }!
        precondition(VocabularyEntry(deck: .french, term: bundled.term, grammar: bundled.grammar, meaning: "x").title == "la désinvolture")
        let repeated = try store.accept(CaptureDraft(deck: .french, term: "la désinvolture", meaning: "x"))
        precondition(!repeated)
        // Hazır listede isim olarak işaretli her kelime artikelle görünür.
        let bare = store.advancedCatalog(for: .french).filter { word in
            word.grammar.range(of: "^(isim|nom |n\\. ?[mf])", options: .regularExpression) != nil && !Articles.split(word.displayTerm, deck: .french).hadArticle
        }
        precondition(bare.isEmpty, bare.map(\.term).joined(separator: ", "))
        print("PASS  Articles found, asked when unclear, never dropped, and shown on every noun")
    }

    @MainActor private static func checkHSKRange(archive: URL) throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: archive, to: directory.appending(path: "Diller-Cemberi.json"))
        let widget = directory.appending(path: "cards-v3.json")
        let store = StudyStore(stateDirectory: directory, widgetFile: widget)
        precondition(store.error == nil && store.widgetError == nil)
        let original = try JSONDecoder().decode(LocalArchive.self, from: Data(contentsOf: archive))
        let custom = original.preferences.customWords ?? []
        precondition(!custom.isEmpty && Set(store.preferences.customWords!.map(\.term)) == Set(custom.map(\.term)))
        precondition(store.preferences.chineseWords == original.preferences.chineseWords && store.preferences.lists == original.preferences.lists)
        // Eski arşivde her kişisel kelime bir listede kalır, anlam dili Türkçe olur, kişisel sözlük gider.
        for word in store.preferences.customWords! {
            let lists = store.preferences.collections(for: word.deck)
            precondition(lists.contains(word.level), word.term)
        }
        precondition(Deck.catalog.allSatisfy { store.settings(for: $0.deck).meaning == "tr" })
        for deck in [Deck.english, .french] {
            precondition(store.preferences.level(for: deck) == (deck == .english ? "C1" : "B2") && store.term(for: deck) != nil)
            precondition(!store.entries(for: deck).contains { $0.level == "Altın Sözlük" })
        }
        precondition(store.advancedCatalog(for: .english).contains { $0.level == "C1" && $0.term == "thorough" })
        precondition(store.advancedCatalog(for: .french).contains { $0.level == "B2" && $0.term == "pourtant" })
        let english = store.display.english
        let french = store.display.french
        store.setChineseCatalog(true)
        store.setHSKBoundary(1, isStart: true)
        store.setHSKBoundary(3, isStart: false)
        let old = store.nextReview(for: .chinese)!
        try store.gradeReview(old, remembered: false)
        let three = try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
        precondition(!three.chinese.isEmpty && three.chinese.allSatisfy { (1...3).contains($0.courseLevel) })
        store.setHSKBoundary(4, isStart: true)
        precondition(store.selectedHSKRange == HSKRange(start: 4, end: 4))
        let four = try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
        precondition(!four.chinese.isEmpty && four.chinese.allSatisfy { $0.courseLevel == 4 })
        for _ in 0..<10 {
            store.refresh(.chinese)
            precondition(store.card?.courseLevel == 4)
        }
        let next = store.nextReview(for: .chinese, at: .now.addingTimeInterval(900))
        precondition(next?.level == "4" && next?.key != old.key)
        precondition(store.preferences.vocabularyReviews?[old.key] != nil)
        precondition(store.display.english == english && store.display.french == french)
        let reopened = StudyStore(stateDirectory: directory, widgetFile: widget)
        precondition(reopened.selectedHSKRange == HSKRange(start: 4, end: 4))
        if Bundle.main.url(forResource: "textbook-lessons", withExtension: "json") != nil {
            for book in HSKEdition.two.books {
                let cards = store.textbookCards(in: book, query: "")
                precondition(!cards.isEmpty && cards.allSatisfy { $0.textbookLesson?.book == book })
            }
            precondition(store.textbookLesson(for: "启示", level: 6) == HSKLesson(book: .sixA, unit: 1))
            store.setHSKBookBoundary(.fourA, isStart: true)
            store.setHSKBookBoundary(.fourA, isStart: false)
            let firstBook = try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
            precondition(!firstBook.chinese.isEmpty && firstBook.chinese.allSatisfy { $0.textbookLesson?.book == .fourA })
            let review = store.nextReview(for: .chinese)
            let reviewBook: HSKBook? = review.flatMap { store.textbookLesson(for: $0.term, level: 4)?.book }
            precondition(reviewBook == .fourA)
            store.setHSKBookBoundary(.fourB, isStart: true)
            let secondBook = try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
            precondition(!secondBook.chinese.isEmpty && secondBook.chinese.allSatisfy { $0.textbookLesson?.book == .fourB })
            precondition(Set(firstBook.chinese.map(\.word.id)).isDisjoint(with: secondBook.chinese.map(\.word.id)))
            let bookReopened = StudyStore(stateDirectory: directory, widgetFile: widget)
            precondition(bookReopened.selectedHSKBookRange == HSKBookRange(start: .fourB, end: .fourB))
            try checkUnits(bookReopened, directory: directory, widget: widget)
            print("PASS  All nine books, real lesson reference, separate 4A and 4B pools, reviews and saved selection")
        }
        print("PASS  Real Mac archive, HSK ranges, Chinese rotation and due review, other languages and reopen")
    }

    /// Boş kurulumda HSK sürümleri. Ünite dizini yoksa yalnız tam seviyeler sunulur.
    @MainActor private static func checkWholeLevels() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let widget = directory.appending(path: "cards-v3.json")
        let store = StudyStore(stateDirectory: directory, widgetFile: widget)
        precondition(store.error == nil)
        func cards() throws -> [Card] { try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget)).chinese }
        for edition in HSKEdition.allCases {
            store.setHSKEdition(edition)
            precondition(store.hskEdition == edition)
            if store.hasUnits { precondition(store.hskBooks == edition.books); continue }
            precondition(store.hskBooks.count == edition.levels.count && Set(store.hskBooks.map(store.hskName)).count == edition.levels.count)
            for book in store.hskBooks {
                store.setHSKBookBoundary(book, isStart: false)
                store.setHSKBookBoundary(book, isStart: true)
                precondition(store.selectedHSKRange == HSKRange(start: book.level, end: book.level) && store.units(in: book).isEmpty)
                let shown = try cards()
                precondition(!shown.isEmpty && shown.allSatisfy { $0.courseLevel == book.level && $0.placeLabel == store.hskName(book) })
            }
        }
        // Türkçe açıklama yalnız anlam dili Türkçeyken görünür.
        for (code, isTurkish) in [("tr", true), ("en", false), ("tr", true)] {
            store.updateSettings(.english) { $0.meaning = code }
            precondition(store.advancedCatalog(for: .english).first { $0.term == "invidious" }!.meaning.isEmpty != isTurkish)
        }
        print("PASS  Fresh install, both HSK editions, whole levels without a unit index, Turkish glosses only in Turkish")
    }

    /// Ünite seçimi ve HSK 2.0 / 3.0 arasında geçiş.
    @MainActor private static func checkUnits(_ store: StudyStore, directory: URL, widget: URL) throws {
        func cards() throws -> [Card] { try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget)).chinese }
        func check(_ ok: Bool, line: UInt = #line) { precondition(ok, line: line) }
        let own = Set((store.preferences.chineseWords ?? []).map(\.term))
        func bundled() throws -> [Card] { try cards().filter { !own.contains($0.word.hanzi) } }
        let marks = store.preferences.lists?[.chinese] ?? [:]
        let second = HSKLesson(book: .fourB, unit: store.units(in: .fourB)[1])
        store.setHSKUnits([second])
        try check(!bundled().isEmpty && bundled().allSatisfy { $0.textbookLesson == second && $0.placeLabel == second.label })
        // Seçili ünite kart etiketinde ve listede aynıdır.
        let entry = store.entries(for: .chinese).first { $0.term == (try? bundled().first?.word.hanzi) }!
        precondition(store.place(of: entry) == second.label)
        store.setHSKEdition(.three)
        precondition(store.hskEdition == .three && store.selectedHSKBookRange == HSKBookRange(start: .fourA, end: .fourB))
        precondition(store.preferences.hskUnits == nil && store.preferences.lists?[.chinese] ?? [:] == marks)
        store.setHSKBookBoundary(.one, isStart: true)
        store.setHSKBookBoundary(.one, isStart: false)
        try check(!bundled().isEmpty && bundled().allSatisfy { $0.textbookLesson?.book == .one })
        precondition(store.units(in: .one) == Array(1...15) && store.units(in: .three).count == 18 && store.units(in: .five).isEmpty)
        let picked: Set = [HSKLesson(book: .one, unit: 3), HSKLesson(book: .one, unit: 5)]
        store.setHSKUnits(picked)
        try check(!bundled().isEmpty && Set(bundled().compactMap(\.textbookLesson)) == picked)
        let reopened = StudyStore(stateDirectory: directory, widgetFile: widget)
        precondition(reopened.hskEdition == .three && Set(reopened.preferences.hskUnits ?? []) == picked)
        // Aralık dışına düşen ünite seçimden çıkar.
        store.setHSKBookBoundary(.seven, isStart: false)
        store.setHSKBookBoundary(.seven, isStart: true)
        try check(store.preferences.hskUnits?.isEmpty != false && bundled().allSatisfy { $0.courseLevel == 7 && $0.placeLabel == "HSK 7–9" })
        let many = try bundled().count
        precondition(many > 4000)
        for list in [CardList.important, .known] {
            precondition(store.marked(list, in: .chinese).count == Set(store.preferences.words(in: list, deck: .chinese)).count)
        }
        store.setHSKEdition(.two)
        precondition(store.selectedHSKBookRange == HSKBookRange(start: .fourB, end: .fourB) && store.preferences.hskUnits == [second])
        store.setHSKEdition(.three)
        precondition(store.selectedHSKBookRange == HSKBookRange(start: .seven, end: .seven))
        store.setHSKEdition(.two)
        store.setHSKUnits([])
        print("PASS  HSK 2.0 and 3.0, unit selection, labels, saved choices of both editions, marked words")
    }

    /// Kullanıcı listeleri, dil başına ayarlar ve hazır kelimeyi listeye alma.
    /// Eski sürümün listeleri, işaretleri ve kelimeleri dokuz dilde de kalır. Excel dosyası hepsini taşır.
    @MainActor static func checkUpgradeKeepsLists() throws {
        let manager = FileManager.default, dir = manager.temporaryDirectory.appending(path: UUID().uuidString)
        try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        let widget = dir.appending(path: "w.json"), file = dir.appending(path: "Diller-Cemberi.json"), backups = dir.appending(path: "Diller-Cemberi-Yedekler")
        let all = Deck.catalog.map(\.deck)
        precondition(all.count == 9)
        func term(_ deck: Deck) -> String { deck == .chinese ? "测试旅" : "Zzword" }
        func open() -> StudyStore { StudyStore(stateDirectory: dir, widgetFile: widget) }
        var store = open()
        for deck in all {
            try store.createList("Gezi", in: deck)
            let added = try store.accept(CaptureDraft(deck: deck, term: term(deck), meaning: "a<b & \"c\"", isSure: true, isNoun: false, list: "Gezi"))
            precondition(added)
            store.toggle(term(deck), in: deck, .known)
        }
        // 3.5 arşivi: sürüm alanı yok, liste adı ayarlardan düşmüş, yıldızlı kelime de yeni listelerde yok.
        var archive = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        precondition(archive.removeValue(forKey: "app") as? String == StudyStore.version)
        var preferences = archive["preferences"] as! [String: Any], settings = preferences["deckSettings"] as! [String: [String: Any]]
        for key in settings.keys { settings[key]!["lists"] = [Deck.personalLevel] }
        preferences["deckSettings"] = settings
        var typed = try JSONDecoder().decode(DeckPreferences.self, from: JSONSerialization.data(withJSONObject: preferences))
        for deck in all { typed.lists![deck]!["eskikelime"] = .important }
        archive["preferences"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(typed))
        let old = try JSONSerialization.data(withJSONObject: archive)
        try old.write(to: file)
        store = open()
        let copy = backups.appending(path: "surum-oncesi-\(StudyStore.version).json")
        func same(_ url: URL, _ data: Data) throws -> Bool { try Data(contentsOf: url) == data }
        do { let kept = try same(copy, old); precondition(store.error == nil && store.backupError == nil && kept) }
        for deck in all {
            precondition(store.settings(for: deck).lists.contains("Gezi") && store.personalList(of: term(deck), in: deck) == "Gezi", deck.rawValue)
            precondition(store.list(of: term(deck), in: deck) == .known && store.marked(.important, in: deck).map(\.term) == ["eskikelime"], deck.rawValue)
        }
        // Daha sonraki kayıtlar ve açılışlar o kopyaya dokunmaz.
        store.setDaily(false); store = open()
        do { let kept = try same(copy, old); precondition(kept) }

        // Excel: geçerli ZIP, her dil ayrı sayfa, özel işaretler bozulmaz.
        let excel = dir.appending(path: "liste.xlsx")
        try store.excelFile().write(to: excel)
        func unzip(_ arguments: [String]) throws -> (Int32, String) {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); process.arguments = arguments; process.standardOutput = pipe
            try process.run()
            let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            process.waitUntilExit()
            return (process.terminationStatus, text)
        }
        do { let test = try unzip(["-tq", excel.path]); precondition(test.0 == 0, test.1) }
        for (index, _) in store.excelDecks.enumerated() {
            let sheet = try unzip(["-p", excel.path, "xl/worksheets/sheet\(index + 1).xml"]).1
            let cells = try XMLDocument(xmlString: sheet).nodes(forXPath: "//*[local-name()='t']").compactMap(\.stringValue)
            precondition(["a<b & \"c\"", "Gezi", "eskikelime"].allSatisfy(cells.contains), "Excel sayfası \(index + 1)")
        }
        precondition(Set(store.excelDecks) == Set(all))
        let names = Excel.names(["a/b", "A b", String(repeating: "x", count: 40), String(repeating: "x", count: 40), ""])
        precondition(Set(names).count == 5 && names.allSatisfy { !$0.isEmpty && $0.utf16.count <= 31 })

        // Bozuk arşivde son yedek açılır, daha yeni sürümün arşivine dokunulmaz.
        try Data("{bozuk".utf8).write(to: file)
        store = open()
        precondition(store.error != nil && all.allSatisfy { store.personalList(of: term($0), in: $0) == "Gezi" })
        let broken = try manager.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("bozuk-") }!
        do { let kept = try same(broken, Data("{bozuk".utf8)); precondition(kept) }
        store = open()
        precondition(store.error == nil && store.personalList(of: term(.english), in: .english) == "Gezi")
        let newer = Data(#"{"version":2}"#.utf8)
        try newer.write(to: file)
        store = open(); store.setDaily(true)
        do { let kept = try same(file, newer); precondition(store.error != nil && kept) }
        try manager.removeItem(at: backups)
        try Data("{bozuk".utf8).write(to: file)
        store = open(); store.setDaily(true)
        do { let kept = try same(file, Data("{bozuk".utf8)); precondition(store.error != nil && kept) }
        print("PASS  Lists, marks and words of all nine languages survive an upgrade, recovery from backup, Excel export")
    }

    @MainActor static func checkLists() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let widget = dir.appending(path: "w.json")
        var store = StudyStore(stateDirectory: dir, widgetFile: widget)
        func reopen() { store = StudyStore(stateDirectory: dir, widgetFile: widget); precondition(store.error == nil) }
        let latin = Deck(rawValue: "Latince"), egyptian = Deck(rawValue: "Mısır Arapçası")
        precondition(latin.isSupported && egyptian.isSupported && egyptian.info.code == "arz")
        precondition(!store.advancedCatalog(for: .english).contains { $0.level == "Altın Sözlük" })
        precondition(store.settings(for: .english).meaning == Language.system)
        reopen()
        precondition(store.settings(for: .english).meaning == Language.system, "Yeni kurulum eski arşiv sanıldı")

        for deck in [Deck.chinese, .english, latin, egyptian] {
            try store.createList("  Seyahat ", in: deck)
            precondition(store.settings(for: deck).lists == [Deck.personalLevel, "Seyahat"])
            for bad in ["seyahat", "  ", Deck.everything, Deck.personalLevel] {
                do { try store.createList(bad, in: deck); preconditionFailure("Geçersiz liste açıldı") } catch {}
            }
            store.updateSettings(deck) { $0.intake = "Seyahat"; $0.meaning = Language.own }
            precondition(store.choices[deck.rawValue] == DeckChoice(lists: deck.builtInLists + [Deck.personalLevel, "Seyahat"], intake: "Seyahat", meaning: deck.info.code))
            let term = deck == .chinese ? "测试旅" : "Zzword"
            // Liste seçilmezse dilin varsayılanına, seçilirse oraya gider.
            do { let added = try store.accept(CaptureDraft(deck: deck, term: term, meaning: "anlam", isSure: true, isNoun: false)); precondition(added) }
            precondition(store.personalList(of: term, in: deck) == "Seyahat")
            let other = deck == .chinese ? "测试家" : "Yyword"
            do { let added = try store.accept(CaptureDraft(deck: deck, term: other, meaning: "anlam", isNoun: false, list: Deck.personalLevel)); precondition(added) }
            precondition(store.personalList(of: other, in: deck) == Deck.personalLevel)
            // Paylaş panelinde yazılan yeni liste kendiliğinden açılır.
            let third = deck == .chinese ? "测试新" : "Xxword"
            do { let added = try store.accept(CaptureDraft(deck: deck, term: third, meaning: "anlam", isNoun: false, list: "Yepyeni")); precondition(added) }
            precondition(store.settings(for: deck).lists.contains("Yepyeni"))
            // Aynı kelime yeniden gelirse çoğalmaz, seçilen listeye taşınır.
            do { let added = try store.accept(CaptureDraft(deck: deck, term: third, meaning: "başka", isNoun: false, list: "Seyahat")); precondition(!added) }
            precondition(store.personalList(of: third, in: deck) == "Seyahat")
            precondition(store.entries(for: deck).filter { $0.term == third }.count == 1)
            precondition(store.entries(for: deck).first { $0.term == third }?.meaning == "anlam")

            if deck == .chinese { store.updateSettings(deck) { $0.shown = "Seyahat" } } else { store.setDeckLevel("Seyahat", for: deck) }
            var seen = Set<String>()
            store.setDaily(false)
            for _ in 0..<4 { seen.insert(store.term(for: deck)!); store.refresh(deck) }
            precondition(seen == [term, third], "\(deck.rawValue) \(seen)")
            // Aynı anda birden çok liste gösterilir, ad değişince seçim bozulmaz.
            let ready = deck == .chinese ? Deck.hskList : "A1"
            store.setShown([ready, "Seyahat"], in: deck)
            precondition(store.shownLists(in: deck) == [ready, "Seyahat"])
            store.show("Seyahat", false, in: deck)
            precondition(store.shownLists(in: deck) == [ready])
            store.show(ready, false, in: deck)
            precondition(store.shownLists(in: deck) == [ready], "Son liste kapanmamalı")
            store.show("Seyahat", true, in: deck)
            store.setShown(["Seyahat", "Yepyeni"], in: deck)
            try store.renameList("Seyahat", to: "Yol", in: deck)
            precondition(store.shownLists(in: deck) == ["Yol", "Yepyeni"])
            precondition(store.settings(for: deck).intake == "Yol" && store.count(of: "Yol", in: deck) == 2)
            precondition([term, third].contains(store.term(for: deck)!))
            reopen()
            precondition(store.count(of: "Yol", in: deck) == 2 && store.settings(for: deck).intake == "Yol")
            store.mark(term, in: deck, as: .important)
            store.deleteList("Yol", in: deck, moveTo: Deck.personalLevel)
            precondition(store.count(of: Deck.personalLevel, in: deck) == 3 && store.settings(for: deck).intake == Deck.personalLevel)
            precondition(store.list(of: term, in: deck) == .important)
            store.deleteList(Deck.personalLevel, in: deck, moveTo: nil)
            precondition(store.count(of: Deck.personalLevel, in: deck) == 0 && store.list(of: term, in: deck) == nil)
            precondition(!store.settings(for: deck).lists.isEmpty)
            store.setDecks(store.decks + [deck])
            precondition(store.error == nil)
        }

        // Hazır kelime listeye alınır, anlamı değişir, silinince hazır hali döner.
        for deck in [Deck.english, .chinese] {
            let word = store.entries(for: deck).last!
            let total = store.entries(for: deck).count
            let own = store.settings(for: deck).lists[0]
            store.file(word, in: own)
            store.setMeaning("yeni anlam", for: store.entries(for: deck).first { $0.term == word.term }!)
            let changed = store.entries(for: deck).filter { $0.term == word.term }
            precondition(changed.count == 1 && changed[0].meaning == "yeni anlam" && store.personalList(of: word.term, in: deck) == own)
            precondition(store.entries(for: deck).count == total)
            store.deleteWord(word.term, from: deck)
            precondition(store.entries(for: deck).first { $0.term == word.term }?.meaning == word.meaning)
            precondition(store.entries(for: deck).count == total)
        }
        print("PASS  User lists: create, validate, intake, share target, move, rename, delete, cards and restart in four languages")
    }

    /// Kaynak dil | kelime | anlam dili | anlamda geçmesi gereken. Aynı liste Windows denemesinde de var.
    static let meaningPairs: [(String, String, String, String)] = [
        ("en", "house", "tr", "ev"),
        ("en", "house", "fr", "maison"),
        ("en", "house", "de", "Haus"),
        ("en", "house", "es", "casa"),
        ("en", "house", "it", "casa"),
        ("en", "house", "zh", "房子"),
        ("en", "house", "arz", "بَيْت"),
        ("en", "house", "la", "domus"),
        ("en", "induction", "tr", "tümevarım"),
        ("en", "edifice", "tr", "bina"),
        ("en", "truck", "tr", "kamyon"),
        ("fr", "déterminer", "tr", "belirlemek"),
        ("fr", "déterminer", "en", "determine"),
        ("fr", "table", "tr", "masa"),
        ("fr", "table", "en", "table"),
        ("fr", "table", "de", "Tisch"),
        ("fr", "table", "es", "mesa"),
        ("fr", "table", "it", "tavolo"),
        ("fr", "table", "zh", "桌子"),
        ("fr", "table", "arz", "طَاوِلَة"),
        ("fr", "table", "la", "mensa"),
        ("fr", "être", "tr", "olmak"),
        ("de", "Haus", "tr", "ev"),
        ("de", "Haus", "en", "house"),
        ("de", "Haus", "fr", "Maison"),
        ("de", "Haus", "es", "casa"),
        ("de", "Haus", "it", "casa"),
        ("de", "Haus", "zh", "房子"),
        ("de", "Haus", "arz", "بَيْت"),
        ("de", "Haus", "la", "domus"),
        ("es", "perro", "tr", "köpek"),
        ("es", "perro", "en", "dog"),
        ("es", "perro", "fr", "Chien"),
        ("es", "perro", "de", "Hund"),
        ("es", "perro", "it", "cane"),
        ("es", "perro", "zh", "狗"),
        ("es", "perro", "arz", "كَلْب"),
        ("es", "perro", "la", "canis"),
        ("it", "libro", "tr", "kitap"),
        ("it", "libro", "en", "book"),
        ("it", "libro", "fr", "Livre"),
        ("it", "libro", "de", "Buch"),
        ("it", "libro", "es", "libro"),
        ("it", "libro", "zh", "书"),
        ("it", "libro", "arz", "كِتَاب"),
        ("it", "libro", "la", "liber"),
        ("zh", "桌子", "tr", "masa"),
        ("zh", "桌子", "en", "table"),
        ("zh", "桌子", "fr", "Table"),
        ("zh", "桌子", "de", "Tisch"),
        ("zh", "桌子", "es", "mesa"),
        ("zh", "桌子", "it", "tavola"),
        ("zh", "桌子", "arz", "طَاوِلَة"),
        ("zh", "桌子", "la", "mensa"),
        ("zh", "发展", "tr", "gelişme"),
        ("arz", "سلاح", "tr", "silah"),
        ("arz", "سلاح", "en", "weapon"),
        ("arz", "سلاح", "fr", "Arme"),
        ("arz", "سلاح", "de", "Waffe"),
        ("arz", "سلاح", "es", "arma"),
        ("arz", "سلاح", "it", "arma"),
        ("arz", "سلاح", "zh", "武器"),
        ("arz", "سلاح", "la", "arma"),
    ]

    /// Yerleşik sözlük: her dilin hazır kelimeleri dokuz anlam dilinde, internete çıkmadan.
    @MainActor static func checkMeanings() async throws {
        StudyStore.includesLevelLists = true
        StudyStore.usesBundledMeanings = true
        defer { StudyStore.includesLevelLists = false; StudyStore.usesBundledMeanings = false }
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StudyStore(stateDirectory: dir, widgetFile: dir.appending(path: "w.json")) { _, _, _ in throw URLError(.notConnectedToInternet) }
        for deck in Deck.catalog.map(\.deck) where !["la", "tr"].contains(deck.info.code) {
            for target in Deck.catalog.map(\.code) where target != deck.info.code {
                store.updateSettings(deck) { $0.meaning = target }
                let all = store.entries(for: deck), shown = all.filter { !$0.meaning.isEmpty }.count
                precondition(shown * 10 >= all.count * 9, "\(deck.info.code) → \(target): \(shown)/\(all.count)")
            }
        }
        for pair in meaningPairs {
            let deck = Deck.catalog.first { $0.code == pair.0 }!.deck
            store.updateSettings(deck) { $0.meaning = pair.2 }
            let entry = store.entries(for: deck).first { Articles.split($0.term, deck: deck).noun == pair.1 }!
            precondition(entry.meaning.contains(pair.3), "\(pair) → \(entry.meaning)")
            precondition(!store.needsMeaning(entry.term, entry.meaning, in: deck))
        }
        // Kartlar internet yokken de anlamla gelir ve Çince kart anlam diline uyar.
        store.setDecks([.chinese, .french, .english])
        for deck in [Deck.chinese, .french, .english] { store.updateSettings(deck) { $0.meaning = "tr" } }
        for _ in 0..<60 {
            store.refresh()
            precondition(store.display.chinese?.shortMeaning.isEmpty == false)
        }
        // Taşınan Çince kelime İngilizcesine dönmez.
        store.move(["桌子"], in: .chinese, to: Deck.personalLevel)
        precondition(store.entries(for: .chinese).first { $0.term == "桌子" }?.meaning.contains("masa") == true)
        store.updateSettings(.chinese) { $0.meaning = "de" }
        precondition(store.entries(for: .chinese).first { $0.term == "桌子" }?.meaning.contains("Tisch") == true)
        print("PASS  Bundled meanings for seven languages in nine meaning languages without internet")
    }

    /// A1–C2 listeleri, listeler arası toplu taşıma ve sözlükten gelen anlamlar.
    @MainActor static func checkLevels() async throws {
        StudyStore.includesLevelLists = true
        defer { StudyStore.includesLevelLists = false }
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let widget = dir.appending(path: "w.json")
        var asked: [String] = []
        var offline = false
        func open() -> StudyStore {
            StudyStore(stateDirectory: dir, widgetFile: widget) { term, code, meaning in
                asked.append(term)
                if offline { throw URLError(.notConnectedToInternet) }
                return term == "Tisch" ? nil : "\(term) · \(meaning)"
            }
        }
        var store = open()
        precondition(store.error == nil && Deck.catalog.count == 9)
        let german = Deck(rawValue: "Almanca"), latin = Deck(rawValue: "Latince"), turkish = Deck(rawValue: "Türkçe")
        for deck in Deck.catalog.map(\.deck) where deck != .chinese {
            precondition(store.preferences.collections(for: deck) == Deck.levels + [Deck.personalLevel])
            let words = store.advancedCatalog(for: deck)
            precondition(Set(words.map(\.term)).count == words.count, "\(deck.rawValue): aynı kelime iki kez")
            let counts = Deck.levels.map { store.count(of: $0, in: deck) }
            print("      \(deck.rawValue): \(counts)")
            if [latin, turkish].contains(deck) { precondition(words.isEmpty) } else {
                precondition(counts.dropLast(deck.info.code == "es" ? 1 : 0).allSatisfy { $0 > 100 })
            }
            guard !Articles.choices(for: deck).isEmpty else { continue }
            // Cinsiyeti bilinen her isim artikelle görünür ve artikel ayrılınca kelimenin kendisi kalır.
            for word in words where word.grammar.hasPrefix("isim, ") {
                let parts = Articles.split(word.displayTerm, deck: deck)
                precondition(parts.hadArticle && !parts.noun.isEmpty && !parts.noun.contains(" / "), "\(word.displayTerm)")
            }
        }

        // Toplu taşıma: hazır listeden kullanıcının listesine, oradan başka seviyeye ve geri.
        store.setDecks([german, .english, .chinese])
        try store.createList("Seyahat", in: german)
        let chosen = Set(store.terms(of: "A1", in: german).sorted().prefix(40))
        let before = Deck.levels.map { store.count(of: $0, in: german) }
        let total = store.advancedCatalog(for: german).count
        precondition(store.move(chosen, in: german, to: "Yok") == 0)
        precondition(store.move(chosen, in: german, to: "Seyahat") == 40 && store.move(chosen, in: german, to: "Seyahat") == 0)
        precondition(store.terms(of: "Seyahat", in: german) == chosen && store.count(of: "A1", in: german) == before[0] - 40)
        precondition(store.advancedCatalog(for: german).count == total && store.entries(for: german).count == total)
        let shownOrder = store.entries(for: german).prefix(40).map { Articles.split($0.term, deck: german).noun }
        precondition(shownOrder == shownOrder.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        store = open()
        precondition(store.terms(of: "Seyahat", in: german) == chosen)
        precondition(store.move(chosen, in: german, to: "C1") == 40 && store.count(of: "C1", in: german) == before[4] + 40)
        for term in chosen { precondition(store.list(holding: term, in: german) == "C1"); store.deleteWord(term, from: german) }
        precondition(Deck.levels.map { store.count(of: $0, in: german) } == before && store.list(holding: chosen.first!, in: german) == "A1")
        store.move(["爱", "八"], in: .chinese, to: Deck.personalLevel)
        precondition(store.terms(of: Deck.personalLevel, in: .chinese) == ["爱", "八"] && store.entries(for: .chinese).filter { $0.term == "爱" }.count == 1)

        // Anlam sözlükten gelir, saklanır, anlam dili değişince yenilenir. Bulunmayan kelime bir kez sorulur.
        func settle() async { for _ in 0..<40 { try? await Task.sleep(for: .milliseconds(5)) } }
        for deck in [german, .english] { store.updateSettings(deck) { $0.meaning = "tr" } }
        await settle()
        store.setDeckLevel("A1", for: german)
        await settle()
        let shown = store.display.word(for: german)!
        precondition(shown.meaning.hasSuffix("· tr") && !shown.meaning.contains("der "), shown.meaning)
        let published = try JSONDecoder().decode(WidgetCards.self, from: Data(contentsOf: widget))
        precondition(published.words(for: german).count <= 366 && published.display(on: .now).word(for: german) == shown)
        store.updateSettings(german) { $0.meaning = "fr" }
        await settle()
        precondition(store.display.word(for: german)?.meaning.hasSuffix("· fr") == true)
        store.updateSettings(german) { $0.meaning = "tr" }
        asked = []
        precondition(store.display.word(for: german)?.meaning == shown.meaning && !asked.contains(shown.term))
        let table = store.advancedCatalog(for: german).first { Articles.split($0.term, deck: german).noun == "Tisch" }!.term
        await store.findMeaning(of: table, in: german)
        await store.findMeaning(of: table, in: german)
        precondition(asked.filter { $0 == "Tisch" }.count == 1 && store.meaningState(table, "", in: german) == .missing)
        offline = true
        let other = store.entries(for: german).first { $0.meaning.isEmpty && $0.term != table }!.term
        await store.findMeaning(of: other, in: german)
        precondition(store.meaningState(other, "", in: german) == .offline && store.error == nil)
        offline = false
        // Taşınan kelimenin sözlük anlamı kopyaya yazılmaz.
        store.file(store.entries(for: german).first { $0.term == shown.term }!, in: Deck.personalLevel)
        precondition(store.preferences.customWords!.first { $0.term == shown.term }!.meaning.isEmpty)

        // Seviye listesindeki kelime kullanıcının anlamıyla eklenebilir.
        let added = try store.accept(CaptureDraft(deck: german, term: "der Tisch", meaning: "masa"))
        precondition(added && store.entries(for: german).filter { Articles.split($0.title, deck: german).noun == "Tisch" }.count == 1)
        precondition(store.entries(for: german).first { $0.term == table }?.meaning == "masa")
        store.undoCapture()
        precondition(store.list(holding: table, in: german) != Deck.personalLevel)

        // Yedek, anlamı boş taşınmış kelimeyi de geri getirir.
        store.move(chosen, in: german, to: "Seyahat")
        try store.exportBackup(to: dir)
        let folder = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).first { $0.lastPathComponent.hasPrefix("Wordseum Yedek-") }!
        let fresh = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fresh) }
        let copy = StudyStore(stateDirectory: fresh, widgetFile: fresh.appending(path: "w.json"))
        _ = try copy.importVocabulary(folder.appending(path: "kelimeler.csv"))
        precondition(copy.terms(of: "Seyahat", in: german) == chosen, "\(copy.terms(of: "Seyahat", in: german).count)")

        let clock = ContinuousClock()
        store.setDecks(Deck.catalog.map(\.deck))
        let refresh = clock.measure { for _ in 0..<5 { store.refresh() } } / 5
        let listing = clock.measure { _ = store.entries(for: .french) }
        let size = try Data(contentsOf: store.archiveFile).count
        print("      Dokuz dilde yenileme \(refresh), liste \(listing), arşiv \(size / 1000) KB")
        #if !DEBUG
        precondition(refresh < .milliseconds(400))
        #endif
        print("PASS  A1–C2 lists in every language, bulk transfer, dictionary meanings, offline and backup")
    }

    /// Anlam dili Türkçe olmayan, kendi dilinde olan ve Latince metinler.
    static func checkReader() {
        func read(_ lines: [String], _ decks: [Deck], _ meanings: [Deck: String]) -> CaptureDraft {
            let choices = Dictionary(uniqueKeysWithValues: meanings.map { ($0.key.rawValue, DeckChoice(meaning: $0.value)) })
            return CaptureReader.draft(from: lines.enumerated().map { CaptureLine(text: $1, height: $0 == 0 ? 2 : 1, top: Double($0) * 3) }, decks: decks, choices: choices)
        }
        let latin = Deck(rawValue: "Latince"), german = Deck(rawValue: "Almanca"), turkish = Deck(rawValue: "Türkçe")
        let own = read(["reluctant", "Not willing to do something and therefore slow to do it.", "She was reluctant to admit that she was wrong."], [.english, .french], [.english: "en", .french: "tr"])
        precondition(own.deck == .english && own.term == "reluctant" && own.meaning.hasPrefix("Not willing") && own.example.hasPrefix("She was"), "\(own)")
        let french = read(["Sehnsucht", "Un désir profond et douloureux de quelque chose.", "Sie spürte eine tiefe Sehnsucht nach dem Meer."], [german, .french], [german: "fr", .french: "tr"])
        precondition(french.deck == german && french.term == "Sehnsucht" && french.meaning.hasPrefix("Un désir"), "\(french)")
        let old = read(["amor", "aşk, sevgi ve tutku duygusu", "Omnia vincit amor et nos cedamus amori."], [latin, .english], [latin: "tr", .english: "tr"])
        precondition(old.deck == latin && old.term == "amor" && old.meaning.hasPrefix("aşk"), "\(old)")
        let arabic = read(["كويس", "iyi, güzel, hoş bir durum", "الأكل في المطعم ده كويس قوي يا صاحبي"], [Deck(rawValue: "Mısır Arapçası")], [:])
        precondition(arabic.deck?.rawValue == "Mısır Arapçası" && arabic.term == "كويس" && arabic.meaning.hasPrefix("iyi"), "\(arabic)")
        let learner = read(["özlem", "un sentiment de manque et de désir profond", "Memleketine duyduğu özlem her geçen gün artıyordu."], [turkish], [turkish: "fr"])
        precondition(learner.deck == turkish && learner.term == "özlem" && learner.meaning.hasPrefix("un sentiment"), "\(learner)")
        for text in ["Il est tard et elle est encore dans la maison", "La casa es grande y bonita para todos", "Et pourtant, il est parti sans nous", "Cet amour est aussi grand que rare", "Lui et moi sommes amis depuis longtemps"] {
            precondition(!CaptureReader.isLatin(text), text)
        }
        for text in ["Omnia vincit amor et nos cedamus amori", "Gallia est omnis divisa in partes tres", "Carpe diem quam minimum credula postero", "Alea iacta est"] {
            precondition(CaptureReader.isLatin(text), text)
        }
        print("PASS  Reading with own-language, French and Turkish meanings, Latin and Egyptian Arabic")
    }
}
