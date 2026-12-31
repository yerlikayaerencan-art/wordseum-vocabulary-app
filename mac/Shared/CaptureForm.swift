import NaturalLanguage
import SwiftUI
import Translation

/// Görüntüden okunan kelimeyi eklemeden önce gösteren form. Uygulama ve Paylaş menüsü aynısını kullanır.
struct CaptureForm: View {
    @State var draft: CaptureDraft
    let decks: [Deck]
    var choices: [String: DeckChoice] = [:]
    var problem: String? = nil
    let cancel: () -> Void
    let save: (CaptureDraft) -> Void
    @State private var translation: TranslationSession.Configuration?
    @State private var translating = false
    @State private var pickedArticle = false
    @State private var namingList = false
    @State private var newList = ""

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    Picker("Dil", selection: $draft.deck) {
                        if draft.deck == nil { Text("Seç").tag(nil as Deck?) }
                        ForEach(decks) { Text($0.name).tag(Optional($0)) }
                        Divider()
                        ForEach(Deck.catalog.map(\.deck).filter { !decks.contains($0) }) { Text($0.name).tag(Optional($0)) }
                    }
                    if let deck = draft.deck, !decks.contains(deck) {
                        Label("\(deck.name), dillerine yeni eklenecek.", systemImage: "plus.circle").font(.callout).foregroundStyle(.secondary)
                    }
                    if draft.deck != nil {
                        Picker("Liste", selection: listSelection) {
                            let ready = draft.deck?.builtInLists ?? []
                            Section("Listelerim") {
                                ForEach(choice.lists.filter { !ready.contains($0) }, id: \.self) { Text(Deck.listName($0)).tag(ListPick.list($0)) }
                                Text("Yeni liste…").tag(ListPick.new)
                            }
                            if !ready.isEmpty {
                                Section("Seviye listeleri") { ForEach(ready, id: \.self) { Text(verbatim: $0).tag(ListPick.list($0)) } }
                            }
                        }
                        if namingList { TextField("Liste adı", text: $newList) }
                    }
                    LabeledContent("Kelime") {
                        TextField("Kelime", text: $draft.term, axis: .vertical).labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .font(.system(.title2, design: .serif).weight(.semibold))
                    }
                    if !articleChoices.isEmpty, !draft.term.isEmpty {
                        Picker("Artikel", selection: articleSelection) {
                            ForEach(articleChoices, id: \.self) { Text($0.label).tag(Optional(ArticlePick.gender($0.gender))) }
                            Text("İsim değil").tag(Optional(ArticlePick.none))
                        }
                        .pickerStyle(.segmented)
                        if draft.needsArticle {
                            Label("Artikeli görüntüde bulamadım, sen seç.", systemImage: "questionmark.circle").font(.callout).foregroundStyle(.orange)
                        } else if draft.isArticleGuess == true {
                            Label("“\(draft.title)” bir tahmin, kontrol et.", systemImage: "exclamationmark.circle").font(.callout).foregroundStyle(.orange)
                        } else if draft.isNoun != false {
                            Text("“\(draft.title)” olarak eklenecek.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        TextField("Anlam", text: $draft.meaning, axis: .vertical)
                        if translating { ProgressView().controlSize(.small) }
                    }
                    TextField("Örnek", text: $draft.example, axis: .vertical).lineLimit(1...4)
                }
                if let deck = draft.deck, choice.usesDictionary, !draft.term.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section {
                        DictionarySection(term: draft.term, deck: deck, meaning: choice.meaning, use: { draft.meaning = Self.short($0) }, found: fill)
                    }
                }
                if draft.term.isEmpty, !words.isEmpty {
                    Section("Hangi kelime?") {
                        FlowRow(items: words) { word in
                            Button(word) { choose(word) }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                        }
                    }
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Vazgeç", role: .cancel, action: cancel).keyboardShortcut(.cancelAction)
                Button("Ekle") { save(final) }
                    .keyboardShortcut(.defaultAction).disabled(draft.entry == nil || (namingList && newName.isEmpty))
            }
            .padding([.horizontal, .bottom], 20)
        }
        .onAppear {
            if draft.gender == nil, draft.isNoun == nil { Articles.fill(&draft) }
            if draft.list == nil { draft.list = choice.intake }
            if !choice.usesDictionary { translateIfNeeded() }
        }
        .onChange(of: draft.deck) { _, _ in
            draft.list = choice.intake
            namingList = false
            pickedArticle = false
            Articles.fill(&draft)
            if !choice.usesDictionary { translateIfNeeded() }
        }
        .onChange(of: draft.term) { _, term in
            // Artikeli yazarken ayırmak imleci oynatır, o yüzden kelime olduğu gibi kalır.
            guard !pickedArticle else { return }
            var next = draft
            Articles.fill(&next)
            draft.gender = next.gender
            draft.isNoun = next.isNoun
            draft.isArticleGuess = next.isArticleGuess
        }
        .translationTask(translation) { session in
            let term = draft.term
            translating = true
            defer { translating = false }
            guard !term.isEmpty, let result = try? await session.translate(term) else { return }
            if draft.meaning.isEmpty, draft.term == term { draft.meaning = result.targetText }
        }
    }

    private var choice: DeckChoice { draft.deck.flatMap { choices[$0.rawValue] } ?? DeckChoice() }
    private var newName: String { newList.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var final: CaptureDraft {
        var draft = draft
        if namingList { draft.list = newName }
        return draft
    }

    private enum ListPick: Hashable { case list(String), new }
    private var listSelection: Binding<ListPick> {
        Binding(get: { namingList ? .new : .list(draft.list ?? choice.intake) }, set: { pick in
            switch pick {
            case .new: namingList = true
            case .list(let name): namingList = false; draft.list = name
            }
        })
    }

    /// Anlam boşsa sözlükteki ilk anlam yazılır. İstenen dilde yoksa macOS çevirisi denenir.
    private func fill(_ answer: Definitions?) {
        guard draft.meaning.isEmpty else { return }
        if let answer, answer.language == choice.meaning, let first = answer.items.first { draft.meaning = Self.short(first) } else { translateIfNeeded() }
    }

    static func short(_ text: String) -> String { text.count > 160 ? String(text.prefix(157)) + "…" : text }

    private enum ArticlePick: Hashable { case gender(NounGender), none }
    private var articleChoices: [Articles.Choice] { Articles.choices(for: draft.deck) }
    private var articleSelection: Binding<ArticlePick?> {
        Binding(get: { draft.isNoun == false ? ArticlePick.none : draft.gender.map(ArticlePick.gender) }, set: { pick in
            pickedArticle = true
            draft.isArticleGuess = nil
            if let deck = draft.deck { draft.term = Articles.split(draft.term, deck: deck).noun }
            switch pick {
            case .gender(let gender): draft.gender = gender; draft.isNoun = true
            case ArticlePick.none?: draft.gender = nil; draft.isNoun = false
            case nil: draft.gender = nil; draft.isNoun = nil
            }
        })
    }

    private var words: [String] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = draft.text
        var seen = Set<String>()
        return tokenizer.tokens(for: draft.text.startIndex..<draft.text.endIndex).map { String(draft.text[$0]) }
            .filter { $0.contains(where: \.isLetter) && seen.insert($0.lowercased()).inserted }.prefix(40).map { $0 }
    }

    private func choose(_ word: String) {
        pickedArticle = false
        draft.term = word
        if !draft.example.contains(word) {
            draft.example = draft.text.components(separatedBy: .newlines).first { $0.contains(word) && CaptureReader.isSentence($0) } ?? ""
        }
        if !choice.usesDictionary { translateIfNeeded() }
    }

    /// Anlam görüntüde yoksa macOS'un çevirisini ister. İlk kullanımda macOS dil paketini indirmeyi sorabilir.
    private func translateIfNeeded() {
        guard draft.meaning.isEmpty, !draft.term.isEmpty, let code = draft.deck?.info.code, !code.isEmpty,
              code != choice.meaning, ![code, choice.meaning].contains("la") else { return }
        let source = Locale.Language(identifier: Language.general(code))
        if translation?.source == source { translation?.invalidate() } else {
            translation = .init(source: source, target: Locale.Language(identifier: Language.general(choice.meaning)))
        }
    }
}

/// Düğmeleri satırlara yayar.
struct FlowRow<Content: View>: View {
    let items: [String]
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        FlowLayout { ForEach(items, id: \.self) { content($0) } }
    }
}

private struct FlowLayout: Layout {
    private let spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? 400)
        return CGSize(width: proposal.width ?? 400, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, arrange(subviews, width: bounds.width)) {
            view.place(at: CGPoint(x: bounds.minX + spot.x, y: bounds.minY + spot.y), proposal: .unspecified)
        }
    }

    private func arrange(_ views: Subviews, width: CGFloat) -> [(x: CGFloat, y: CGFloat, height: CGFloat)] {
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        return views.map { view in
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += height + spacing; height = 0 }
            defer { x += size.width + spacing }
            height = max(height, size.height)
            return (x, y, height)
        }
    }
}

extension View {
    /// Kartların ortak zemini.
    func cardSurface(cornerRadius: CGFloat = 18) -> some View {
        background(.background.secondary, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
    }
}
