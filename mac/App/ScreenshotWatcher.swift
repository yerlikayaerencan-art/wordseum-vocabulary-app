import AppKit
import Combine

/// Kullanıcının seçtiği klasöre düşen yeni ekran görüntülerini okur.
@MainActor
final class ScreenshotWatcher: ObservableObject {
    @Published private(set) var folder: URL?
    private let store: StudyStore
    private let key = "ScreenshotFolderBookmark"
    private var source: DispatchSourceFileSystemObject?
    private var seen = Set<String>()
    private var scanning: Task<Void, Never>?
    private var inbox: DispatchSourceFileSystemObject?

    init(store: StudyStore) {
        self.store = store
        if let data = UserDefaults.standard.data(forKey: key) {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale),
               url.startAccessingSecurityScopedResource() { watch(url) }
        }
        watchInbox()
    }

    /// Paylaş menüsünden eklenenler pencere açılmadan da listeye geçer.
    private func watchInbox() {
        guard let folder = CaptureInbox.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak store] in store?.collectInbox() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        inbox = source
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = String(localized: "İzle")
        panel.message = String(localized: "Ekran görüntülerinin kaydedildiği klasörü seç. macOS bunları genellikle Masaüstü’ne kaydeder.")
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            stop()
            UserDefaults.standard.set(data, forKey: key)
            _ = url.startAccessingSecurityScopedResource()
            watch(url)
        } catch { store.showError(error) }
    }

    func stop() {
        source?.cancel()
        source = nil
        scanning?.cancel()
        folder?.stopAccessingSecurityScopedResource()
        folder = nil
        UserDefaults.standard.removeObject(forKey: key)
    }

    private func watch(_ url: URL) {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { url.stopAccessingSecurityScopedResource(); return }
        // Yalnız bundan sonra çekilen görüntüler okunur.
        seen = Set(screenshots(in: url).map(\.lastPathComponent))
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in self?.scan() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
        folder = url
    }

    private func screenshots(in url: URL) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        return files.filter {
            ["png", "jpg", "jpeg", "heic"].contains($0.pathExtension.lowercased())
                && getxattr($0.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
        }
    }

    private func scan() {
        guard let folder else { return }
        scanning?.cancel()
        scanning = Task {
            // Dosyanın yazılması ve ekran görüntüsü işaretinin konması biraz sürer.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            for url in screenshots(in: folder) where seen.insert(url.lastPathComponent).inserted {
                guard let data = try? Data(contentsOf: url) else { continue }
                let decks = store.decks, choices = store.choices
                guard let draft = try? await Task.detached(operation: { try await CaptureReader.read(data, decks: decks, choices: choices) }).value else { continue }
                await route(draft)
            }
        }
    }

    /// Kelime kartına benzemeyen görüntüler sessizce atlanır.
    private func route(_ found: CaptureDraft) async {
        guard found.isSure, found.text.count < 700 else { return }
        var draft = found
        if draft.meaning.isEmpty, let deck = draft.deck, let choice = store.choices[deck.rawValue], choice.usesDictionary,
           let answer = try? await WordDictionary.shared.lookup(draft.term, code: deck.info.code, meaning: choice.meaning),
           answer.language == choice.meaning, let first = answer.items.first {
            draft.meaning = CaptureForm.short(first)
        }
        // Anlamı sözlükten gelen kelime onaya düşer.
        if !found.meaning.isEmpty, draft.entry != nil, draft.isArticleGuess != true, let deck = draft.deck, store.decks.contains(deck) {
            do { try store.accept(draft) } catch { store.showError(error) }
        } else {
            var waiting = draft
            waiting.isSure = false
            do { try CaptureInbox.add(waiting); store.collectInbox() } catch { store.showError(error) }
        }
    }
}
