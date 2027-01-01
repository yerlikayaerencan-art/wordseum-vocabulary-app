import SwiftUI

struct TodayView: View {
    /// macOS Latince ay ve gün adı bilmez, orada tarih rakamla yazılır.
    private static var today: String {
        let code = Bundle.main.preferredLocalizations.first ?? "tr"
        if code == "la" { return Date.now.formatted(.verbatim("\(day: .defaultDigits). \(month: .defaultDigits). \(year: .defaultDigits)", timeZone: .current, calendar: .current)) }
        return Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: code)))
    }

    @ObservedObject var store: StudyStore
    @Binding var place: Place?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270, maximum: 460), spacing: 18, alignment: .top)], spacing: 18) {
                ForEach(store.decks) { deck in
                    TodayCard(store: store, deck: deck) { place = .deck(deck) }
                }
            }
            .padding(24)
        }
        .navigationTitle("Bugün")
        .navigationSubtitle(Self.today)
        .toolbar {
            ToolbarItem {
                Button { store.refresh() } label: { Label("Sıradaki Kelimeler", systemImage: "arrow.clockwise") }
                    .help("Bütün dillerde sıradaki kelimeye geç").keyboardShortcut("r")
            }
        }
    }
}

struct TodayCard: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: open) {
                HStack(spacing: 9) {
                    DeckMark(deck: deck)
                    Text(deck.name).font(.headline)
                    Spacer()
                    LevelBadge(text: level)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("\(deck.name) listesini aç")
            if deck == .chinese, let card = store.card {
                Text(card.word.tonedHanzi).font(.system(size: 50, weight: .medium)).lineLimit(1).minimumScaleFactor(0.4)
                    .padding(.top, 4)
                Text(card.word.tonedPinyin).font(.title3.weight(.medium))
                Text(card.shortMeaning).font(.title3).lineLimit(4)
                example(card.example)
                Spacer(minLength: 0)
                if !card.diagrams.isEmpty { MenuStrokeOrder(card: card).id(card.word.id) }
                WordActions(store: store, deck: deck, term: card.word.hanzi, next: true)
            } else if let word = store.display.word(for: deck) {
                FrenchTerm(word: word) {
                    $0.font(.system(size: 32, weight: .semibold, design: .serif)).lineLimit(3).minimumScaleFactor(0.5)
                }
                .padding(.top, 4)
                if !word.grammar.isEmpty { Text(verbatim: NounGender.label(word.grammar)).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                MeaningText(store: store, deck: deck, term: word.term, meaning: word.meaning).font(.title3).lineLimit(5)
                example(word.example)
                Spacer(minLength: 0)
                WordActions(store: store, deck: deck, term: word.term, spoken: word.displayTerm, next: true)
            } else {
                Spacer(minLength: 0)
                Text(deck == .chinese ? "Dil ayarlarından bir liste veya HSK aralığı seç." : "İlk kelimeni ekle")
                    .font(.title3.weight(.medium))
                Text("Bir ekran görüntüsünü pencereye sürükle ya da + düğmesine bas.").foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .textSelection(.enabled)
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 330, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface()
    }

    private var level: String {
        deck == .chinese ? store.card?.levelLabel ?? "" : Deck.listName(store.display.word(for: deck)?.level ?? "")
    }

    @ViewBuilder private func example(_ text: String?) -> some View {
        if let text, !text.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(text).font(.system(.body, design: .serif)).italic().foregroundStyle(.secondary).lineLimit(4)
                ListenButton(text: text, deck: deck, title: "Örnek cümleyi dinle").font(.caption)
            }
        }
    }
}

/// Anlamı yoksa sözlükten getirir, gelene kadar durumu yazar.
struct MeaningText: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    let term: String
    let meaning: String

    var body: some View {
        Group {
            switch store.meaningState(term, meaning, in: deck) {
            case .ready: Text(meaning)
            case .loading: Text("Anlamı sözlükten alınıyor…").foregroundStyle(.secondary)
            case .missing: Text("Bu kelime sözlükte bulunamadı.").foregroundStyle(.secondary)
            case .offline: Text("Sözlüğe ulaşılamadı.").foregroundStyle(.secondary)
            case .off: Text("Anlam için dil ayarlarından sözlüğü aç.").foregroundStyle(.secondary)
            }
        }
        .task(id: "\(deck.rawValue)|\(term)|\(store.preferences.meaningCode(for: deck))") {
            if store.needsMeaning(term, meaning, in: deck) { await store.findMeaning(of: term, in: deck) }
        }
    }
}

struct WordActions: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    let term: String
    var spoken: String? = nil
    var next = false

    var body: some View {
        HStack(spacing: 16) {
            ListenButton(text: (spoken ?? term).components(separatedBy: .newlines)[0], deck: deck)
            toggle(.important)
            toggle(.known)
            Spacer()
            if next {
                Button { store.refresh(deck) } label: { Image(systemName: "arrow.forward") }
                    .buttonStyle(.borderless).help("Sıradaki kelime").accessibilityLabel("Sıradaki \(deck.name) kelimesi")
            }
        }
        .font(.title3)
    }

    private func toggle(_ list: CardList) -> some View {
        let isOn = store.list(of: term, in: deck) == list, title = list.action(isOn: isOn)
        return Button { store.toggle(term, in: deck, list) } label: { Image(systemName: isOn ? list.icon + ".fill" : list.icon) }
            .buttonStyle(.borderless).foregroundStyle(isOn ? AnyShapeStyle(list.tint) : AnyShapeStyle(.secondary))
            .help(title).accessibilityLabel(title).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Menü çubuğundan açılan küçük pencere.
struct MenuCard: View {
    @ObservedObject var store: StudyStore
    var launchedInWindow = false
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some View {
        let count = CGFloat(min(store.decks.count, CardColumns.limit))
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Bugün").font(.title3.weight(.semibold))
                Spacer()
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless).help("Sıradaki kelimeler").accessibilityLabel("Sıradaki kelimeler")
            }
            CardColumns(cards: store.display, chineseTerm: { card in
                AnyView(MenuStrokeOrder(card: card).id(card.word.id))
            }, listActions: { deck in
                AnyView(WordActions(store: store, deck: deck, term: store.term(for: deck) ?? "", spoken: store.display.title(for: deck), next: true).font(.body))
            }, missingMeaning: { deck, word in
                AnyView(MeaningText(store: store, deck: deck, term: word.term, meaning: "").font(.callout).lineLimit(4))
            })
            .frame(height: 225)
            Divider()
            HStack {
                Button("Wordseum’u Aç") {
                    openWindow(id: "study")
                    if launchedInWindow { dismissWindow(id: "launch-cards") }
                    NSApplication.shared.activate()
                }
                Spacer()
                SettingsButton()
                Button { NSApplication.shared.terminate(nil) } label: { Image(systemName: "power") }
                    .buttonStyle(.borderless).help("Tamamen Çık").accessibilityLabel("Tamamen Çık")
            }
        }
        .padding(18)
        .frame(width: max(300, 190 * count))
        .onAppear { store.collectInbox() }
    }
}
