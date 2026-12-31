import SwiftUI

/// Bir kelimenin sözlük anlamlarını getirir ve gösterir.
struct DictionarySection: View {
    let term: String
    let deck: Deck
    let meaning: String
    /// Satırdaki düğme. Boşsa anlamlar yalnız okunur.
    var use: ((String) -> Void)? = nil
    var found: (Definitions?) -> Void = { _ in }
    @State private var result: Definitions?
    @State private var state = Phase.loading
    @State private var attempt = 0

    private enum Phase { case loading, ready, missing, offline }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sözlük · \(Language.name(result?.language ?? meaning) ?? meaning)").font(.headline)
                Spacer()
                if state == .loading { ProgressView().controlSize(.small) }
                if let result { Link("Vikisözlük", destination: result.url).font(.caption) }
            }
            switch state {
            case .loading: EmptyView()
            case .missing: Text("Bu kelime sözlükte bulunamadı.").foregroundStyle(.secondary)
            case .offline:
                HStack {
                    Text("Sözlüğe ulaşılamadı.").foregroundStyle(.secondary)
                    Button("Yeniden Dene") { attempt += 1 }.buttonStyle(.borderless)
                }
            case .ready:
                if let result, result.language != meaning {
                    Text("\(Language.name(meaning) ?? meaning) anlamı yok, \(Language.name(result.language) ?? result.language) gösteriliyor.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array((result?.items ?? []).enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                        Text(item).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if let use {
                            Button { use(item) } label: { Image(systemName: "arrow.up.circle") }
                                .buttonStyle(.borderless).help("Kelimenin anlamı yap").accessibilityLabel("Kelimenin anlamı yap")
                        }
                    }
                }
            }
        }
        .task(id: "\(term)|\(deck.rawValue)|\(meaning)|\(attempt)") {
            state = .loading
            result = nil
            // Yazarken her harfte sorulmaz.
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            do {
                let noun = Articles.split(term.components(separatedBy: .newlines)[0], deck: deck).noun
                let answer = try await WordDictionary.shared.lookup(noun, code: deck.info.code, meaning: meaning)
                guard !Task.isCancelled else { return }
                result = answer
                state = answer == nil ? .missing : .ready
                found(answer)
            } catch {
                guard !Task.isCancelled else { return }
                state = .offline
                found(nil)
            }
        }
    }
}
