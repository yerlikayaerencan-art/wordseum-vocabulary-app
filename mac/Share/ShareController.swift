import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Paylaş menüsünde açılan panel. Kelimeyi okur, onaylanınca uygulamanın gelen kutusuna bırakır.
@objc(ShareController)
final class ShareController: NSViewController {
    override func loadView() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        let host = NSHostingView(rootView: SharePanel(providers: items, finish: { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }, cancel: { [weak self] in
            self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }))
        host.frame = NSRect(x: 0, y: 0, width: 440, height: 540)
        view = host
        preferredContentSize = host.frame.size
    }
}

struct SharePanel: View {
    let providers: [NSItemProvider]
    let finish: () -> Void
    let cancel: () -> Void
    @State private var draft: CaptureDraft?
    @State private var problem: String?
    @State private var saved = false
    private let decks = ShareInput.saved()?.decks ?? Deck.defaults
    private let choices = ShareInput.saved()?.choices ?? [:]

    var body: some View {
        VStack(spacing: 0) {
            Text("Wordseum").font(.headline).padding(.top, 16)
            if saved {
                ContentUnavailableView("Eklendi", systemImage: "checkmark.circle.fill",
                                       description: Text("“\(draft?.term ?? "")” \(draft?.deck?.name ?? "") · \(Deck.listName(draft?.list ?? "")) listesine gidiyor."))
            } else if let draft {
                CaptureForm(draft: draft, decks: decks, choices: choices, problem: problem, cancel: cancel, save: save)
            } else if let problem {
                ContentUnavailableView("Kelime alınamadı", systemImage: "photo", description: Text(problem))
                Button("Kapat", action: cancel).keyboardShortcut(.cancelAction).padding(.bottom, 20)
            } else {
                ProgressView("Görüntü okunuyor…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 440, height: 540)
        .task {
            do { draft = try await ShareInput.read(providers, decks: decks, choices: choices) } catch { problem = error.localizedDescription }
        }
    }

    private func save(_ final: CaptureDraft) {
        var final = final
        // Kullanıcı onayladı: uygulama yeniden sormadan ekler.
        final.isSure = true
        do {
            try CaptureInbox.add(final)
            draft = final
            saved = true
            Task {
                try? await Task.sleep(for: .seconds(1))
                finish()
            }
        } catch { problem = String(localized: "Kaydedilemedi: \(error.localizedDescription)") }
    }
}

enum ShareInput {
    private struct Saved: Decodable { let decks: [Deck]?; let choices: [String: DeckChoice]? }

    /// Uygulamanın yazdığı diller, listeler ve anlam dilleri.
    static func saved() -> (decks: [Deck], choices: [String: DeckChoice])? {
        guard let file = HSK.sharedFile, let data = try? Data(contentsOf: file),
              let saved = try? JSONDecoder().decode(Saved.self, from: data), let decks = saved.decks, !decks.isEmpty else { return nil }
        return (decks, saved.choices ?? [:])
    }

    static func read(_ providers: [NSItemProvider], decks: [Deck], choices: [String: DeckChoice]) async throws -> CaptureDraft {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier), let data = await load(provider, .image) {
                return try await CaptureReader.read(data, decks: decks, choices: choices)
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let raw = await load(provider, .fileURL), let url = URL(dataRepresentation: raw, relativeTo: nil),
               let data = try? Data(contentsOf: url) {
                return try await CaptureReader.read(data, decks: decks, choices: choices)
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let raw = await load(provider, .plainText), let text = String(data: raw, encoding: .utf8) {
                return await CaptureReader.read(text: String(text.prefix(4000)), decks: decks, choices: choices)
            }
        }
        throw ImportFailure.invalid("Bu içerikte okunacak görüntü yok.")
    }

    private static func load(_ provider: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in continuation.resume(returning: data) }
        }
    }
}
