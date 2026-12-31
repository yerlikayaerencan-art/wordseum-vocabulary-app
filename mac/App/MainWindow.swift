import SwiftUI
import UniformTypeIdentifiers

enum Place: Hashable {
    case today, review, marked(CardList), deck(Deck)
}

struct MainWindow: View {
    @ObservedObject var store: StudyStore
    @State var place: Place? = .today
    @State private var capture: CaptureDraft?
    @State private var reading = false
    @State private var dropping = false

    var body: some View {
        NavigationSplitView {
            Sidebar(store: store, place: $place)
                .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 280)
        } detail: {
            VStack(spacing: 0) {
                CaptureBanner(store: store) { capture = $0 }
                switch place ?? .today {
                case .today: TodayView(store: store, place: $place)
                case .review: SmartReview(store: store)
                case .marked(let list): MarkedView(store: store, list: list)
                case .deck(let deck): DeckView(store: store, deck: deck).id(deck)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Görüntü Seç…", systemImage: "photo", action: chooseImage)
                        Button("Panodan Al", systemImage: "doc.on.clipboard", action: paste).keyboardShortcut("v", modifiers: [.command, .shift])
                        Divider()
                        Button("Elle Yaz…", systemImage: "square.and.pencil") { capture = CaptureDraft(deck: currentDeck) }
                            .keyboardShortcut("n")
                    } label: {
                        if reading { ProgressView().controlSize(.small) } else { Label("Kelime Ekle", systemImage: "plus") }
                    }
                    .help("Görüntüden veya elle kelime ekle")
                }
            }
        }
        .frame(minWidth: 780, minHeight: 500)
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 3).padding(6).allowsHitTesting(false)
            }
        }
        .onDrop(of: [.image, .fileURL], isTargeted: $dropping, perform: drop)
        .sheet(isPresented: Binding(get: { store.preferences.didSetUp != true && store.error == nil }, set: { _ in })) { SetupView(store: store) }
        .sheet(item: $capture) { draft in
            CaptureSheet(store: store, draft: draft)
        }
        .onAppear { store.updateLoginStatus(); store.collectInbox() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in store.collectInbox() }
        .onChange(of: store.decks) { _, decks in
            if case .deck(let deck) = place, !decks.contains(deck) { place = .today }
        }
        .onOpenURL { url in
            place = .today
            store.handleRefreshURL(url)
        }
        .alert("Wordseum", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.dismissError() } })) {
            Button("Tamam", role: .cancel) { store.dismissError() }
        } message: {
            Text(store.error ?? "")
        }
    }

    private var currentDeck: Deck? {
        if case .deck(let deck) = place { return deck }
        return store.decks.first
    }

    private func read(_ data: Data) {
        reading = true
        let decks = store.decks, choices = store.choices
        Task {
            defer { reading = false }
            do { capture = try await Task.detached { try await CaptureReader.read(data, decks: decks, choices: choices) }.value }
            catch { store.showError(error) }
        }
    }

    private func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.prompt = String(localized: "Oku")
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        read(data)
    }

    private func paste() {
        let board = NSPasteboard.general
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff) { read(data); return }
        guard let text = board.string(forType: .string), !text.isEmpty else {
            store.showError(ImportFailure.invalid("Panoda görüntü veya yazı yok.")); return
        }
        let decks = store.decks, choices = store.choices
        Task { capture = await CaptureReader.read(text: String(text.prefix(4000)), decks: decks, choices: choices) }
    }

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) ?? providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                if let data { Task { @MainActor in read(data) } }
            }
        } else {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url, let data = try? Data(contentsOf: url) { Task { @MainActor in read(data) } }
            }
        }
        return true
    }
}

struct Sidebar: View {
    @ObservedObject var store: StudyStore
    @Binding var place: Place?
    @State private var adding = false
    @State private var editing: Deck?

    var body: some View {
        List(selection: $place) {
            Section {
                Label("Bugün", systemImage: "sun.max").tag(Place.today)
                Label("Tekrar", systemImage: "arrow.trianglehead.2.clockwise.rotate.90").tag(Place.review)
            }
            Section("İşaretlediklerim") {
                ForEach(CardList.allCases, id: \.self) { list in
                    Label { Text(list.title) } icon: { Image(systemName: list.icon + ".fill").foregroundStyle(list.tint) }
                        .badge(store.decks.reduce(0) { $0 + store.preferences.words(in: list, deck: $1).count })
                        .tag(Place.marked(list))
                }
            }
            Section("Diller") {
                ForEach(store.decks) { deck in
                    HStack {
                        Label { Text(deck.name) } icon: { DeckMark(deck: deck, size: 20) }
                        Spacer()
                        Button { editing = deck } label: { Image(systemName: "slider.horizontal.3") }
                            .buttonStyle(.borderless).help("\(deck.name) ayarları").accessibilityLabel("\(deck.name) ayarları")
                    }
                        .tag(Place.deck(deck))
                        .contextMenu {
                            Button("Ayarlar…", systemImage: "slider.horizontal.3") { editing = deck }
                            Button("Listeden Çıkar", systemImage: "minus.circle") { store.removeDeck(deck) }
                                .disabled(store.decks.count == 1)
                        }
                }
                .onMove { source, target in
                    var decks = store.decks
                    decks.move(fromOffsets: source, toOffset: target)
                    store.setDecks(decks)
                }
            }
        }
        .listStyle(.sidebar)
        .sheet(item: $editing) { DeckSettingsView(store: store, deck: $0) }
        .safeAreaInset(edge: .bottom) {
            HStack {
                Button { adding = true } label: { Label("Dil Ekle", systemImage: "plus.circle") }
                    .buttonStyle(.borderless)
                    .popover(isPresented: $adding, arrowEdge: .trailing) { AddDeckList(store: store) { place = .deck($0) } }
                Spacer()
                SettingsButton()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}

struct SettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button {
            openSettings()
            NSApplication.shared.activate()
        } label: { Label("Ayarlar", systemImage: "gearshape").labelStyle(.iconOnly) }
            .buttonStyle(.borderless).help("Ayarlar")
    }
}

struct AddDeckList: View {
    @ObservedObject var store: StudyStore
    var added: (Deck) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        VStack(spacing: 0) {
            TextField("Dil ara", text: $query).textFieldStyle(.roundedBorder).padding(12)
            List(Deck.catalog.filter { info in
                !store.decks.contains(info.deck) && (query.isEmpty || info.deck.name.localizedStandardContains(query) || info.native.localizedStandardContains(query))
            }, id: \.deck) { info in
                Button {
                    store.addDeck(info.deck)
                    added(info.deck)
                    dismiss()
                } label: {
                    HStack(spacing: 10) {
                        DeckMark(deck: info.deck)
                        Text(info.deck.name)
                        Spacer()
                        Text(info.native).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.vertical, 2)
            }
            .listStyle(.plain)
        }
        .frame(width: 290, height: 360)
    }
}

/// Paylaş menüsünden gelen veya onay bekleyen kelimeler.
struct CaptureBanner: View {
    @ObservedObject var store: StudyStore
    let open: (CaptureDraft) -> Void

    var body: some View {
        if let notice = store.captureNotice {
            row(DeckMark(deck: notice.deck, size: 22),
                notice.added ? "“\(notice.term)” eklendi: \(notice.deck.name) · \(Deck.listName(notice.list))" : "“\(notice.term)” zaten vardı: \(notice.deck.name) · \(Deck.listName(notice.list))") {
                if notice.added { Button("Geri Al", action: store.undoCapture) }
                Button { store.dismissCaptureNotice() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityLabel("Kapat")
            }
        } else if let draft = store.pending.first {
            row(Image(systemName: "photo.badge.checkmark").foregroundStyle(.tint),
                store.pending.count == 1 ? "Bir ekran görüntüsündeki kelime onayını bekliyor." : "\(store.pending.count) kelime onayını bekliyor.") {
                Button("Atla") { store.discard(draft) }
                Button("Bak") { open(draft) }.buttonStyle(.borderedProminent)
            }
        }
    }

    private func row(_ icon: some View, _ text: LocalizedStringKey, @ViewBuilder actions: () -> some View) -> some View {
        HStack(spacing: 10) {
            icon
            Text(text).lineLimit(2)
            Spacer()
            actions()
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .cardSurface(cornerRadius: 12)
        .padding(.horizontal, 24).padding(.top, 14)
    }
}

struct CaptureSheet: View {
    @ObservedObject var store: StudyStore
    let draft: CaptureDraft
    @Environment(\.dismiss) private var dismiss
    @State private var problem: String?

    var body: some View {
        CaptureForm(draft: draft, decks: store.decks, choices: store.choices, problem: problem, cancel: { dismiss() }) { final in
            do {
                try store.accept(final)
                store.discard(draft)
                dismiss()
            } catch { problem = error.localizedDescription }
        }
        .frame(width: 460, height: draft.term.isEmpty && !draft.text.isEmpty ? 620 : 540)
    }
}
