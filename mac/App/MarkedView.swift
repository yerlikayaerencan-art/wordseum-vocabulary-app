import SwiftUI

extension CardList {
    var title: LocalizedStringKey { self == .important ? "Yıldızlılar" : "Kara Liste" }
    var icon: String { self == .important ? "star" : "xmark.circle" }
    var tint: Color { self == .important ? .yellow : .red }
    var hint: LocalizedStringKey {
        self == .important ? "Yıldızlı kelimeler kartlarda daha sık çıkar." : "Kara listedeki kelimeler kartlarda çıkmaz."
    }
    func action(isOn: Bool) -> LocalizedStringKey {
        self == .important ? (isOn ? "Yıldızı Kaldır" : "Yıldızla") : (isOn ? "Kara Listeden Çıkar" : "Kara Listeye Al")
    }
}

/// Bütün dillerdeki yıldızlı veya kara listedeki kelimeler.
struct MarkedView: View {
    @ObservedObject var store: StudyStore
    let list: CardList

    var body: some View {
        let groups = store.decks.map { ($0, store.marked(list, in: $0)) }.filter { !$0.1.isEmpty }
        Group {
            if groups.isEmpty {
                ContentUnavailableView { Label("Henüz kelime yok", systemImage: list.icon) } description: { Text(list.hint) }
            } else {
                List {
                    ForEach(groups, id: \.0) { deck, entries in
                        Section {
                            ForEach(entries, id: \.term) { entry in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Button { store.toggle(entry.term, in: deck, list) } label: { Image(systemName: list.icon + ".fill").foregroundStyle(list.tint) }
                                        .buttonStyle(.borderless).help(list.action(isOn: true)).accessibilityLabel(list.action(isOn: true))
                                    WordRow(entry: entry, place: store.place(of: entry), list: nil)
                                }
                            }
                        } header: {
                            HStack(spacing: 8) { DeckMark(deck: deck, size: 18); Text(deck.name); Spacer(); Text(entries.count.formatted()) }
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .navigationTitle(Text(list.title))
        .navigationSubtitle(Text(list.hint))
    }
}
