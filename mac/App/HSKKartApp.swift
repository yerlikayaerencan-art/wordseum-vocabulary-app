import SwiftUI
import Combine

@main
struct HSKKartApp: App {
    @StateObject private var store: StudyStore
    @StateObject private var pronunciation: Pronunciation
    @StateObject private var watcher: ScreenshotWatcher

    private let needsSetup: Bool

    init() {
        let store = StudyStore(useSavedLocation: true) { term, code, meaning in
            try await WordDictionary.shared.lookup(term, code: code, meaning: meaning).flatMap { $0.items.first.map(CaptureForm.short) }
        }
        _store = StateObject(wrappedValue: store)
        _pronunciation = StateObject(wrappedValue: Pronunciation(preferredEnglishVoice: store.preferences.rpVoice))
        _watcher = StateObject(wrappedValue: ScreenshotWatcher(store: store))
        needsSetup = store.preferences.didSetUp != true
        store.configureLoginOnFirstInstalledLaunch()
        store.collectInbox()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuCard(store: store)
                .modifier(PronunciationAlert())
                .environmentObject(pronunciation)
        } label: {
            MenuBarLabel(store: store)
        }
        .menuBarExtraStyle(.window)

        Window("Wordseum · Kartlar", id: "launch-cards") {
            MenuCard(store: store, launchedInWindow: true)
                .modifier(PronunciationAlert())
                .environmentObject(pronunciation)
                .onAppear { NSApplication.shared.activate(ignoringOtherApps: true) }
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(needsSetup ? .suppressed : .presented)

        Window("Wordseum", id: "study") {
            MainWindow(store: store)
                .modifier(PronunciationAlert())
                .environmentObject(pronunciation)
        }
        .defaultSize(width: 1020, height: 660)
        .defaultLaunchBehavior(needsSetup ? .presented : .suppressed)
        .handlesExternalEvents(matching: ["practice", "refresh"])
        .commands {
            // ⌘Q pencereleri kapatır, uygulama menü çubuğunda çalışmayı sürdürür.
            CommandGroup(replacing: .appTermination) {
                Button("Pencereleri Kapat, Yukarıda Kal") {
                    for window in NSApplication.shared.windows where window.isVisible && window.styleMask.contains(.titled) && !window.isSheet { window.close() }
                    NSApplication.shared.hide(nil)
                }
                .keyboardShortcut("q")
                Button("Tamamen Çık") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q", modifiers: [.command, .option])
            }
        }

        Settings {
            SettingsWindow(store: store, watcher: watcher)
        }
    }
}

// Owns the ticker so that each step redraws only the label, not every scene of the app.
private struct MenuBarLabel: View {
    @ObservedObject var store: StudyStore
    @StateObject private var ticker = MenuBarTicker()

    var body: some View {
        Text(ticker.text(for: store.display))
            .accessibilityLabel("Wordseum")
    }
}

@MainActor
private final class MenuBarTicker: ObservableObject {
    @Published private var tick = 0
    private var timer: AnyCancellable?
    private var subscriptions = Set<AnyCancellable>()
    private var screensAsleep = false
    private var sessionInactive = false

    init() {
        let center = NSWorkspace.shared.notificationCenter
        func observe(_ name: Notification.Name, _ change: @escaping (MenuBarTicker) -> Void) {
            center.publisher(for: name).receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    guard let self else { return }
                    change(self)
                    self.updateTimer()
                }.store(in: &subscriptions)
        }
        observe(NSWorkspace.screensDidSleepNotification) { $0.screensAsleep = true }
        observe(NSWorkspace.screensDidWakeNotification) { $0.screensAsleep = false }
        observe(NSWorkspace.sessionDidResignActiveNotification) { $0.sessionInactive = true }
        observe(NSWorkspace.sessionDidBecomeActiveNotification) { $0.sessionInactive = false }
        observe(NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { $0.objectWillChange.send() }
        updateTimer()
    }

    // The text only needs to move while someone can see it.
    private func updateTimer() {
        let paused = screensAsleep || sessionInactive || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if paused {
            timer = nil
        } else if timer == nil {
            timer = Timer.publish(every: 0.32, tolerance: 0.05, on: .main, in: .common).autoconnect()
                .sink { [weak self] _ in self?.tick += 1 }
        }
    }

    func text(for cards: DisplayCard) -> String {
        let terms = cards.decks.map { cards.title(for: $0) }
            .compactMap { $0?.split(whereSeparator: \.isNewline).first.map(String.init) }
        guard !terms.isEmpty else { return "Wordseum" }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return terms.map { String($0.prefix(8)) }.joined(separator: " · ")
        }
        let sequence = Array(terms.joined(separator: "   ·   ") + "   ·   ")
        let start = max(0, tick - 4) % sequence.count
        let width = min(17, sequence.count)
        // Keep a constant number of visible cells as the string crosses the wrap.
        let window = (0..<width).map { sequence[(start + $0) % sequence.count] }
        return String(window).replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}
