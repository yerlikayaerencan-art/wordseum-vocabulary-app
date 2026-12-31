import SwiftUI

/// Kelimeleri unutmaya yakın gösteren çalışma ekranı.
struct SmartReview: View {
    @ObservedObject var store: StudyStore
    @State private var chosen: Deck?
    @State private var reveal = false

    var body: some View {
        let deck = chosen.flatMap { store.decks.contains($0) ? $0 : nil } ?? store.decks[0]
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let entry = store.nextReview(for: deck, at: context.date)
            VStack(spacing: 24) {
                if let entry {
                    Spacer(minLength: 0)
                    card(entry)
                        .onChange(of: entry.key) { _, _ in reveal = false }
                    actions(entry)
                    Spacer(minLength: 0)
                    let due = (store.preferences.vocabularyReviews ?? [:]).values.filter { $0.deck == deck && $0.due <= context.date }.count
                    Text(due == 0 ? "Yeni kelime" : "\(due) kelimenin tekrar zamanı geldi")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    ContentUnavailableView("Bugünlük bu kadar", systemImage: "checkmark.circle",
                                           description: Text("\(deck.name) için bekleyen kelime yok."))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(28)
        }
        .navigationTitle("Tekrar")
        .toolbar {
            ToolbarItem {
                Picker("Dil", selection: Binding(get: { deck }, set: { chosen = $0; reveal = false })) {
                    ForEach(store.decks) { Text($0.name).tag($0) }
                }
            }
        }
    }

    private func card(_ entry: VocabularyEntry) -> some View {
        VStack(spacing: 14) {
            LevelBadge(text: store.place(of: entry))
            FrenchTerm(word: entry.word) {
                $0.font(.system(size: 46, weight: .semibold, design: .serif)).minimumScaleFactor(0.5)
            }
            .multilineTextAlignment(.center)
            ListenButton(text: entry.title, deck: entry.deck).font(.title3)
            if reveal {
                Divider().frame(width: 60)
                if let pinyin = entry.pinyin, !pinyin.isEmpty { Text(pinyin).font(.title3).foregroundStyle(.secondary) }
                MeaningText(store: store, deck: entry.deck, term: entry.term, meaning: entry.meaning)
                    .font(.title3).multilineTextAlignment(.center).lineLimit(6)
                if let example = entry.example, !example.isEmpty {
                    Text(example).font(.system(.body, design: .serif)).italic().foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
        }
        .padding(32)
        .frame(maxWidth: 520, minHeight: 270)
        .cardSurface()
    }

    @ViewBuilder private func actions(_ entry: VocabularyEntry) -> some View {
        HStack(spacing: 12) {
            if reveal {
                Button { grade(entry, remembered: false) } label: { Text("Tekrar göster").frame(width: 130) }
                Button { grade(entry, remembered: true) } label: { Text("Hatırladım").frame(width: 130) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            } else {
                Button { reveal = true } label: { Text("Anlamını göster").frame(width: 180) }
                    .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        }
        .controlSize(.large)
    }

    private func grade(_ entry: VocabularyEntry, remembered: Bool) {
        do {
            try store.gradeReview(entry, remembered: remembered)
            reveal = false
        } catch { store.showError(error) }
    }
}
