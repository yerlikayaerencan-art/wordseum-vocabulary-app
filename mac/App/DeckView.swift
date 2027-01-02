import SwiftUI
import UniformTypeIdentifiers

/// Tek dilin kendi listesi.
struct DeckView: View {
    enum Filter: CaseIterable {
        case all, mine, important, known
        var title: LocalizedStringKey {
            switch self {
            case .all: return "Tümü"
            case .mine: return "Eklediklerim"
            case .important: return "★ Yıldızlılar"
            case .known: return "✕ Kara Liste"
            }
        }
    }

    @ObservedObject var store: StudyStore
    let deck: Deck
    @State private var filter = Filter.all
    @State private var collection = Deck.everything
    @State private var unit: HSKLesson?
    @State private var editing = false
    @State private var query = ""
    @State private var selection = Set<String>()

    var body: some View {
        let entries = visible
        Group {
            if entries.isEmpty {
                ContentUnavailableView {
                    Label(query.isEmpty ? "Henüz kelime yok" : "Sonuç yok", systemImage: query.isEmpty ? "text.book.closed" : "magnifyingglass")
                } description: {
                    Text(query.isEmpty ? "Bir ekran görüntüsünü pencereye sürükle ya da + düğmesine bas." : "“\(query)” bulunamadı.")
                }
            } else {
                List(entries, id: \.term, selection: $selection) { entry in
                    WordRow(entry: entry, place: store.place(of: entry), list: store.list(of: entry.term, in: deck)).tag(entry.term)
                }
                .contextMenu(forSelectionType: String.self) { terms in
                    if terms.count == 1, let entry = entries.first(where: { terms.contains($0.term) }) {
                        Button(CardList.important.action(isOn: store.list(of: entry.term, in: deck) == .important), systemImage: "star") { store.toggle(entry.term, in: deck, .important) }
                        Button(CardList.known.action(isOn: store.list(of: entry.term, in: deck) == .known), systemImage: "xmark.circle") { store.toggle(entry.term, in: deck, .known) }
                    }
                    if !terms.isEmpty { Menu("Listeye Taşı") { ListButtons(store: store, deck: deck, terms: terms) } }
                    if terms.count == 1, let term = terms.first, store.isPersonal(term, in: deck) {
                        Divider()
                        DeleteButton(store: store, deck: deck, term: term)
                    }
                }
                .listStyle(.inset)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack(spacing: 14) {
            Picker("Liste", selection: $collection) {
                Text(Deck.listName(Deck.everything)).tag(Deck.everything)
                if deck == .chinese {
                    ForEach(Array(store.hskEdition.levels), id: \.self) { Text(verbatim: HSKEdition.name(level: $0)).tag(HSKEdition.name(level: $0)) }
                } else {
                    ForEach(deck.builtInLists, id: \.self) { Text(verbatim: $0).tag($0) }
                }
                Divider()
                ForEach(store.settings(for: deck).lists, id: \.self) { Text(Deck.listName($0)).tag($0) }
            }
            .labelsHidden().fixedSize()
            if !lessons.isEmpty {
                Picker("Üniteler", selection: $unit) {
                    Text("Bütün üniteler").tag(HSKLesson?.none)
                    ForEach(lessons, id: \.self) { Text($0.label).tag(HSKLesson?.some($0)) }
                }
                .labelsHidden().fixedSize()
            }
            Picker("Göster", selection: $filter) {
                ForEach(Filter.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 480)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10).frame(maxWidth: .infinity)
            .background(.bar)
        }
        .searchable(text: $query, prompt: "\(deck.name) kelimelerinde ara")
        .navigationTitle(deck.name)
        .toolbar {
            ToolbarItem {
                Menu { ListButtons(store: store, deck: deck, terms: selection) } label: { Label("Listeye Taşı", systemImage: "folder") }
                    .disabled(selection.isEmpty).help("Seçili kelimeleri başka listeye taşı")
            }
            ToolbarItem {
                Button(action: export) { Label("Excel’e Aktar…", systemImage: "square.and.arrow.up") }
                    .disabled(entries.isEmpty).help("Görünen kelimeleri Excel’e aktar")
            }
            ToolbarItem { Button { editing = true } label: { Label("Dil Ayarları", systemImage: "slider.horizontal.3") }.help("\(deck.name) ayarları") }
        }
        .sheet(isPresented: $editing) { DeckSettingsView(store: store, deck: deck) }
        .onChange(of: store.preferences.collections(for: deck)) { _, all in
            if collection != Deck.everything, !collection.hasPrefix("HSK "), !all.contains(collection) { collection = Deck.everything }
        }
        .navigationSubtitle(selection.count > 1 ? "\(selection.count.formatted()) kelime seçili" : "\(entries.count.formatted()) kelime")
        .onChange(of: collection) { _, _ in selection = []; unit = nil }
        .onChange(of: unit) { _, _ in selection = [] }
        .onChange(of: store.hskEdition) { _, _ in if deck == .chinese { collection = Deck.everything; unit = nil } }
        .inspector(isPresented: Binding(get: { selected != nil }, set: { if !$0 { selection = [] } })) {
            if let entry = selected { WordDetail(store: store, entry: entry).inspectorColumnWidth(min: 240, ideal: 290, max: 380) }
        }
    }

    private func export() {
        let name = collection == Deck.everything ? deck.name : Deck.listName(collection)
        let file = collection == Deck.everything ? deck.name : "\(deck.name) - \(name)"
        do { _ = try ExcelPanel.save(named: file) { Excel.data([store.excelSheet(visible, in: deck, name: name)]) } } catch { store.showError(error) }
    }

    private var selected: VocabularyEntry? {
        guard selection.count == 1, let term = selection.first else { return nil }
        return store.entries(for: deck).first { $0.term == term }
    }

    /// Seçili HSK seviyesinin üniteleri.
    private var lessons: [HSKLesson] {
        guard deck == .chinese, collection.hasPrefix("HSK ") else { return [] }
        return store.hskEdition.books.filter { HSKEdition.name(level: $0.level) == collection }
            .flatMap { book in store.units(in: book).map { HSKLesson(book: book, unit: $0) } }
    }

    private var visible: [VocabularyEntry] {
        let all = store.entries(for: deck)
        let lists = store.preferences.lists?[deck] ?? [:]
        let mine = filter == .mine ? store.personalTerms(in: deck) : []
        let own = deck != .chinese ? nil : (store.preferences.chineseWords ?? []).reduce(into: [String: String]()) { $0[$1.term] = $1.list ?? Deck.personalLevel }
        return all.filter { entry in
            if collection != Deck.everything {
                if collection.hasPrefix("HSK "), deck == .chinese {
                    if let unit { if !store.isIn(unit, term: entry.term) { return false } }
                    else if HSKEdition.name(level: Int(entry.level ?? "") ?? 0) != collection { return false }
                } else if (own?[entry.term] ?? (deck == .chinese ? nil : entry.level)) != collection { return false }
            }
            switch filter {
            case .all: break
            case .mine: if !mine.contains(entry.term) { return false }
            case .important: if lists[entry.term] != .important { return false }
            case .known: if lists[entry.term] != .known { return false }
            }
            return query.isEmpty || entry.term.localizedStandardContains(query) || entry.meaning.localizedStandardContains(query)
                || (entry.pinyin ?? "").localizedStandardContains(query)
        }
    }
}

/// Excel dosyasının nereye kaydedileceğini sorar.
enum ExcelPanel {
    @MainActor static func save(named name: String, _ data: () -> Data) throws -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "xlsx") ?? .data]
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") + ".xlsx"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        try data().write(to: url, options: .atomic)
        return true
    }
}

struct WordRow: View {
    let entry: VocabularyEntry
    let place: String
    let list: CardList?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FrenchTerm(word: entry.word) { $0.font(.system(.title3, design: .serif).weight(.medium)).lineLimit(1) }
                    if let pinyin = entry.pinyin, !pinyin.isEmpty { Text(pinyin).foregroundStyle(.secondary) }
                }
                if !entry.meaning.isEmpty { Text(entry.meaning).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if let list {
                Image(systemName: list.icon + ".fill").foregroundStyle(list.tint).accessibilityLabel(Text(list.title))
            }
            LevelBadge(text: place)
        }
        .padding(.vertical, 5)
    }
}

private struct WordDetail: View {
    @ObservedObject var store: StudyStore
    let entry: VocabularyEntry
    @State private var deleting = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                FrenchTerm(word: entry.word) { $0.font(.system(size: 30, weight: .semibold, design: .serif)).minimumScaleFactor(0.5) }
                if let pinyin = entry.pinyin, !pinyin.isEmpty { Text(pinyin).font(.title3).foregroundStyle(.secondary) }
                if let grammar = entry.grammar, !grammar.isEmpty { Text(verbatim: NounGender.label(grammar)).foregroundStyle(.secondary) }
                LevelBadge(text: store.place(of: entry))
                WordActions(store: store, deck: entry.deck, term: entry.term, spoken: entry.title)
                Divider()
                MeaningText(store: store, deck: entry.deck, term: entry.term, meaning: entry.meaning).font(.title3)
                if let example = entry.example, !example.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        Text(example).font(.system(.body, design: .serif)).italic().foregroundStyle(.secondary)
                        ListenButton(text: example, deck: entry.deck, title: "Örnek cümleyi dinle").font(.caption)
                    }
                }
                if let notes = entry.notes, !notes.isEmpty { Text(notes).foregroundStyle(.secondary) }
                let choice = store.preferences.choice(for: entry.deck)
                if choice.usesDictionary {
                    Divider()
                    DictionarySection(term: entry.title, deck: entry.deck, meaning: choice.meaning, use: { store.setMeaning(CaptureForm.short($0), for: entry) })
                }
                Menu("Listeye Taşı") { ListButtons(store: store, deck: entry.deck, terms: [entry.term]) }.fixedSize()
                if store.isPersonal(entry.term, in: entry.deck) {
                    if store.isBundled(entry.term, in: entry.deck) {
                        DeleteButton(store: store, deck: entry.deck, term: entry.term).buttonStyle(.borderless).padding(.top, 8)
                    } else {
                        Button("Kelimeyi Sil…", role: .destructive) { deleting = true }.buttonStyle(.borderless).padding(.top, 8)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(18)
        }
        .confirmationDialog("“\(entry.term)” silinsin mi?", isPresented: $deleting) {
            Button("Sil", role: .destructive) { store.deleteWord(entry.term, from: entry.deck) }
        }
    }
}

/// Hazır kelimenin kullanıcıdaki kopyası silinince hazır hali geri gelir.
private struct DeleteButton: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    let term: String

    var body: some View {
        if store.isBundled(term, in: deck) {
            Button("Hazır Haline Döndür") { store.deleteWord(term, from: deck) }
        } else {
            Button("Sil", role: .destructive) { store.deleteWord(term, from: deck) }
        }
    }
}

/// Kelimelerin taşınabileceği bütün listeler.
struct ListButtons: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    let terms: Set<String>

    var body: some View {
        let current = terms.count == 1 ? store.list(holding: terms.first!, in: deck) : nil
        ForEach(store.settings(for: deck).lists, id: \.self) { button($0, current) }
        if !deck.builtInLists.isEmpty {
            Divider()
            ForEach(deck.builtInLists, id: \.self) { button($0, current) }
        }
    }

    private func button(_ list: String, _ current: String?) -> some View {
        Button { store.move(terms, in: deck, to: list) } label: {
            if current == list { Label(Deck.listName(list), systemImage: "checkmark") } else { Text(Deck.listName(list)) }
        }
        .disabled(current == list)
    }
}
