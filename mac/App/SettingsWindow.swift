import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsWindow: View {
    @ObservedObject var store: StudyStore
    @ObservedObject var watcher: ScreenshotWatcher

    var body: some View {
        TabView {
            Tab("Genel", systemImage: "gearshape") { GeneralSettings(store: store, watcher: watcher) }
            Tab("Diller", systemImage: "globe") { DecksTab(store: store) }
            Tab("Arşiv", systemImage: "externaldrive") { ArchiveSettings(store: store) }
        }
        .frame(width: 520, height: 430)
        .onAppear { store.updateLoginStatus() }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var store: StudyStore
    @ObservedObject var watcher: ScreenshotWatcher
    @State private var language = UserDefaults.standard.string(forKey: "InterfaceLanguage") ?? ""
    @State private var changed = false

    private func change(_ code: String) {
        language = code
        changed = true
        UserDefaults.standard.set(code, forKey: "InterfaceLanguage")
        if code.isEmpty { UserDefaults.standard.removeObject(forKey: "AppleLanguages") } else { UserDefaults.standard.set([code], forKey: "AppleLanguages") }
        // Arapça arayüz sağdan sola akar.
        for key in ["AppleTextDirection", "NSForceRightToLeftWritingDirection"] {
            if code == "ar" { UserDefaults.standard.set(true, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    private func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, _ in
            if app != nil { DispatchQueue.main.async { NSApplication.shared.terminate(nil) } }
        }
    }

    var body: some View {
        Form {
            Section {
                Toggle("Her gün yeni kelime göster", isOn: Binding(get: { store.preferences.daily }, set: store.setDaily))
                Toggle("Oturum açıldığında başlat", isOn: Binding(
                    get: { store.loginStatus == .enabled || store.loginStatus == .requiresApproval }, set: store.setLaunchAtLogin))
                if store.loginStatus == .requiresApproval {
                    Button("Sistem Ayarları’nda İzin Ver") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            Section {
                Toggle("Ekran görüntülerinden kelime al", isOn: Binding(get: { watcher.folder != nil }, set: { $0 ? watcher.choose() : watcher.stop() }))
                if let folder = watcher.folder { LabeledContent("İzlenen klasör", value: folder.lastPathComponent) }
            } footer: {
                Text("Yeni bir ekran görüntüsünde kelime ve anlamı varsa doğru dile eklenir. Emin olunamazsa sana sorulur. Görüntüler Mac’inden çıkmaz.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Section {
                Picker("Uygulama dili", selection: Binding(get: { language }, set: change)) {
                    Text("Sistem dili").tag("")
                    ForEach(Language.interface, id: \.0) { Text(verbatim: $0.1).tag($0.0) }
                }
                if changed { Button("Uygulamayı Yeniden Aç", action: relaunch) }
            }
            if let error = store.widgetError {
                Section("Widget") {
                    Label(error, systemImage: "exclamationmark.triangle")
                    Button("Yeniden Dene", action: store.retryWidget)
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct DecksTab: View {
    @ObservedObject var store: StudyStore
    @State private var adding = false
    @State private var editing: Deck?

    var body: some View {
        Form {
            Section {
                List {
                    ForEach(store.decks) { deck in
                        HStack(spacing: 10) {
                            DeckMark(deck: deck)
                            Text(deck.name)
                            Spacer()
                            Button { editing = deck } label: { Image(systemName: "slider.horizontal.3") }
                                .buttonStyle(.borderless).help("\(deck.name) ayarları").accessibilityLabel("\(deck.name) ayarları")
                            Button { store.removeDeck(deck) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).disabled(store.decks.count == 1).help("Listeden çıkar")
                                .accessibilityLabel("\(deck.name) dilini çıkar")
                        }
                    }
                    .onMove { source, target in
                        var decks = store.decks
                        decks.move(fromOffsets: source, toOffset: target)
                        store.setDecks(decks)
                    }
                }
                Button("Dil Ekle…") { adding = true }
                    .popover(isPresented: $adding) { AddDeckList(store: store) }
            } footer: {
                Text("Sıralamak için sürükle. Menü çubuğunda ve widget’ta ilk üç dil görünür. Çıkardığın dilin kelimeleri silinmez.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { DeckSettingsView(store: store, deck: $0) }
    }
}

private struct ArchiveSettings: View {
    @ObservedObject var store: StudyStore
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                Button("Dosyadan Kelime Al…", action: importWords)
                Button("Excel’e Aktar…", action: exportExcel)
                Button("Yedekle…", action: export)
                Button("Arşiv Klasörünü Seç…", action: selectArchive)
                if let text = message ?? store.archiveNotice { Text(text).foregroundStyle(.secondary) }
                if let error = store.backupError { Text(error).foregroundStyle(.red) }
            } footer: {
                Text("Kelimelerin yalnız bu Mac’te durur: \(store.archiveFile.path(percentEncoded: false))")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section("Kaynaklar") {
                Link("Vikisözlük · CC BY-SA 4.0", destination: URL(string: "https://www.wiktionary.org")!)
                Link("Complete HSK Vocabulary", destination: URL(string: "https://github.com/drkameleon/complete-hsk-vocabulary")!)
                Link("CC-CEDICT · CC BY-SA 4.0", destination: URL(string: "https://www.mdbg.net/chinese/dictionary?page=cc-cedict")!)
                Link("Make Me a Hanzi · Arphic Public License", destination: URL(string: "https://github.com/skishore/makemeahanzi")!)
                Link(destination: URL(string: "https://cental.uclouvain.be/cefrlex/")!) { Text(verbatim: "FLELex, ELELex, DAFlex · CEFRLex, UCLouvain · CC BY-NC-SA 4.0") }
                Link(destination: URL(string: "https://github.com/openlanguageprofiles/olp-en-cefrj")!) { Text(verbatim: "CEFR-J Wordlist 1.5 (Yukio Tono) · Octanove C1/C2 · CC BY-SA 4.0") }
                Link(destination: URL(string: "https://ssharoff.github.io/kelly/")!) { Text(verbatim: "Kelly Project, University of Leeds · CC BY-NC-SA 2.0") }
            }
        }
        .formStyle(.grouped)
        .alert("Wordseum", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.dismissError() } })) {
            Button("Tamam", role: .cancel) { store.dismissError() }
        } message: { Text(store.error ?? "") }
    }

    private func importWords() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .commaSeparatedText]
        panel.prompt = String(localized: "İçe Al")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let result = try store.importVocabulary(url)
            message = String(localized: "\(result.added) kelime eklendi, \(result.skipped) tekrar atlandı.")
        } catch { store.showError(error) }
    }

    private func folder(_ prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func export() {
        guard let folder = folder(String(localized: "Yedekle")) else { return }
        do { try store.exportBackup(to: folder); message = String(localized: "Yedek oluşturuldu.") } catch { store.showError(error) }
    }

    private func exportExcel() {
        do {
            if try ExcelPanel.save(named: "Wordseum", store.excelFile) { message = String(localized: "Excel dosyası kaydedildi.") }
        } catch { store.showError(error) }
    }

    private func selectArchive() {
        guard let folder = folder(String(localized: "Seç")) else { return }
        do { try store.useArchiveFolderOnRestart(folder) } catch { store.showError(error) }
    }
}
