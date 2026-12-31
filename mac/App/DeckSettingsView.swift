import SwiftUI

/// Bir dilin bütün ayarları. Kenar çubuğunda dilin yanındaki düğmeyle açılır.
struct DeckSettingsView: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    @Environment(\.dismiss) private var dismiss
    @State private var newList = ""
    @State private var renaming: String?
    @State private var newName = ""
    @State private var deleting: String?
    @State private var problem: String?

    var body: some View {
        let settings = store.settings(for: deck)
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                DeckMark(deck: deck)
                Text(deck.name).font(.title3.weight(.semibold))
                Spacer()
                Text(deck.info.native).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24).padding(.top, 20)
            Form {
                Section {
                    MeaningPicker(store: store, deck: deck)
                    Toggle("Sözlük", isOn: Binding(get: { settings.usesDictionary }, set: { on in store.updateSettings(deck) { $0.usesDictionary = on } }))
                } footer: {
                    Text("Sözlük açıkken aranan kelime internetten Vikisözlük’e sorulur. Görüntüler Mac’inden çıkmaz.").font(.callout).foregroundStyle(.secondary)
                }
                Section { cards } header: { Text("Kartlar") } footer: {
                    Text("Kartlarda gösterilecek listeleri işaretle. Birden çok seçebilirsin.").font(.callout).foregroundStyle(.secondary)
                }
                if !deck.builtInLists.isEmpty {
                    Section {
                        ForEach(deck.builtInLists, id: \.self) { list in
                            HStack(spacing: 12) { box(list); Spacer(); counted(list) }.buttonStyle(.borderless)
                        }
                    } header: { Text("Seviye listeleri") } footer: {
                        if deck.builtInLists.allSatisfy({ store.count(of: $0, in: deck) == 0 }) {
                            Text("Bu dil için serbestçe kullanılabilen hazır liste yok. Seviyeleri kendi kelimelerinle doldurabilirsin.").font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Listelerim") {
                    ForEach(settings.lists, id: \.self) { list in row(list) }
                    HStack {
                        TextField("Yeni liste", text: $newList, prompt: Text("Yeni liste adı")).labelsHidden().onSubmit(create)
                        Button("Oluştur", action: create).disabled(newList.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    if let problem { Text(problem).foregroundStyle(.red) }
                }
                Section("İşaretlediklerim") {
                    ForEach(CardList.allCases, id: \.self) { list in
                        LabeledContent { Text(store.preferences.words(in: list, deck: deck).count.formatted()) } label: {
                            Label { Text(list.title); Text(list.hint) } icon: { Image(systemName: list.icon + ".fill").foregroundStyle(list.tint) }
                        }
                    }
                }
                Section {
                    Picker("Görüntüden gelen kelimeler", selection: Binding(get: { settings.intake }, set: { list in store.updateSettings(deck) { $0.intake = list } })) {
                        ForEach(settings.lists + deck.builtInLists, id: \.self) { Text(Deck.listName($0)).tag($0) }
                    }
                } footer: {
                    Text("Paylaş menüsünde her kelime için başka bir liste seçebilirsin.").font(.callout).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            HStack {
                Button("Dili Çıkar", role: .destructive) { store.removeDeck(deck); dismiss() }
                    .disabled(store.decks.count == 1).help("Kelimelerin silinmez, dili yeniden ekleyince geri gelir.")
                Spacer()
                Button("Bitti") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .frame(width: 460, height: 640)
        .alert("Listeyi Yeniden Adlandır", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Liste adı", text: $newName)
            Button("Vazgeç", role: .cancel) {}
            Button("Kaydet") {
                guard let old = renaming else { return }
                attempt { try store.renameList(old, to: newName, in: deck) }
            }
        }
        .confirmationDialog("“\(Deck.listName(deleting ?? ""))” silinsin mi?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { list in
            if let target = settings.lists.first(where: { $0 != list }) {
                Button("Kelimeleri “\(Deck.listName(target))” Listesine Taşı") { store.deleteList(list, in: deck, moveTo: target) }
            }
            Button("Kelimelerle Birlikte Sil", role: .destructive) { store.deleteList(list, in: deck, moveTo: nil) }
        }
    }

    /// Kartlarda gösterilip gösterilmeyeceğini seçen kutu.
    private func box(_ list: String) -> some View {
        let picked = store.shownLists(in: deck)
        return Toggle(isOn: Binding(get: { picked.contains(list) }, set: { store.show(list, $0, in: deck) })) { Text(Deck.listName(list)) }
            .toggleStyle(.checkbox).disabled(picked == [list])
    }

    @ViewBuilder private var cards: some View {
        Toggle("Bütün listeler", isOn: Binding(get: { store.shownLists(in: deck).count == store.selectable(in: deck).count }, set: { all in
            let lists = store.selectable(in: deck)
            store.setShown(all ? Set(lists) : [lists.first { store.count(of: $0, in: deck) > 0 } ?? lists[0]], in: deck)
        }))
        if deck == .chinese {
            box(Deck.hskList)
            if store.shownLists(in: deck).contains(Deck.hskList) {
                Picker("HSK sürümü", selection: Binding(get: { store.hskEdition }, set: store.setHSKEdition)) {
                    ForEach(HSKEdition.allCases, id: \.self) { Text(verbatim: "HSK \($0.rawValue)").tag($0) }
                }
                .pickerStyle(.segmented)
                if !store.state.course.isEmpty, store.hskEdition == .two {
                    Picker("Kelimeler", selection: Binding(get: { store.chineseCatalog }, set: store.setChineseCatalog)) {
                        Text("HSK aralığı").tag(true)
                        Text("Tamamladığım üniteler").tag(false)
                    }
                }
                Picker("Başlangıç", selection: Binding(get: { store.hasUnits ? store.selectedHSKBookRange.start : store.hskEdition.books(level: store.selectedHSKBookRange.start.level).first ?? .one }, set: { store.setHSKBookBoundary($0, isStart: true) })) {
                    ForEach(store.hskBooks, id: \.self) { Text(verbatim: store.hskName($0)).tag($0) }
                }
                Picker("Bitiş", selection: Binding(get: { store.hasUnits ? store.selectedHSKBookRange.end : store.hskEdition.books(level: store.selectedHSKBookRange.end.level).first ?? .one }, set: { store.setHSKBookBoundary($0, isStart: false) })) {
                    ForEach(store.hskBooks, id: \.self) { Text(verbatim: store.hskName($0)).tag($0) }
                }
                UnitPicker(store: store)
            }
            LabeledContent("Kelime sayısı", value: store.chineseCount.formatted())
        }
    }

    private func row(_ list: String) -> some View {
            HStack(spacing: 12) {
                box(list)
                Spacer()
                counted(list)
                Button { newName = Deck.listName(list); renaming = list } label: { Image(systemName: "pencil") }
                    .help("Yeniden adlandır").accessibilityLabel("Yeniden adlandır")
                Button {
                    if store.count(of: list, in: deck) == 0 { store.deleteList(list, in: deck, moveTo: nil) } else { deleting = list }
                } label: { Image(systemName: "trash") }
                    .disabled(store.settings(for: deck).lists.count == 1).help("Listeyi sil").accessibilityLabel("Listeyi sil")
            }
            .buttonStyle(.borderless)
    }

    /// Kelime sayısı ve listeyi toptan taşıma düğmesi.
    @ViewBuilder private func counted(_ list: String) -> some View {
        let count = store.count(of: list, in: deck)
        Text(count.formatted()).foregroundStyle(.secondary)
        Menu {
            Section("Bütün kelimeleri taşı") {
                ForEach((store.settings(for: deck).lists + deck.builtInLists).filter { $0 != list }, id: \.self) { target in
                    Button(Deck.listName(target)) { store.move(store.terms(of: list, in: deck), in: deck, to: target) }
                }
            }
        } label: { Image(systemName: "folder") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .disabled(count == 0).help("Kelimeleri başka listeye taşı").accessibilityLabel("Kelimeleri başka listeye taşı")
    }

    private func create() {
        attempt {
            try store.createList(newList, in: deck)
            newList = ""
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work(); problem = nil } catch { problem = error.localizedDescription }
    }
}

/// "İngilizce → İngilizce" veya "Almanca → Türkçe" seçimi.
struct MeaningPicker: View {
    @ObservedObject var store: StudyStore
    let deck: Deck
    var compact = false

    var body: some View {
        let picker = Picker("Anlam dili", selection: Binding(get: { store.settings(for: deck).meaning }, set: { code in store.updateSettings(deck) { $0.meaning = code } })) {
            Text("Sistem dili (\(Language.name(Language.systemCode) ?? ""))").tag(Language.system)
            Text("Kendi dilinde (\(deck.name))").tag(Language.own)
            Divider()
            ForEach(Self.codes.filter { $0 != deck.info.code }, id: \.self) { Text(Language.name($0) ?? $0).tag($0) }
        }
        if compact { picker.labelsHidden().fixedSize() } else { picker }
    }

    private static let codes = Deck.catalog.map(\.code).sorted { (Language.name($0) ?? $0).localizedStandardCompare(Language.name($1) ?? $1) == .orderedAscending }
}

/// İlk açılışta diller ve anlam dilleri.
struct SetupView: View {
    @ObservedObject var store: StudyStore
    @State private var adding = false
    @State private var editing: Deck?

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 72, height: 72).padding(.top, 28)
            Text("Dillerini Seç").font(.largeTitle.weight(.bold)).padding(.top, 10)
            Text("Her dil için anlamların hangi dilde olacağını belirle. Sonra istediğin zaman değiştirebilirsin.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 40).padding(.top, 4)
            Form {
                Section {
                    ForEach(store.decks) { deck in
                        HStack(spacing: 10) {
                            DeckMark(deck: deck)
                            Text(deck.name)
                            Spacer()
                            MeaningPicker(store: store, deck: deck, compact: true)
                            Button { editing = deck } label: { Image(systemName: "slider.horizontal.3") }.help("Bütün ayarlar").accessibilityLabel("Bütün ayarlar")
                            Button { store.removeDeck(deck) } label: { Image(systemName: "minus.circle") }
                                .disabled(store.decks.count == 1).help("Listeden çıkar").accessibilityLabel("Listeden çıkar")
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("Dil Ekle…") { adding = true }.popover(isPresented: $adding) { AddDeckList(store: store) }
                }
            }
            .formStyle(.grouped)
            Button { store.finishSetup() } label: { Text("Başla").frame(width: 180) }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).padding(.bottom, 24)
        }
        .frame(width: 540, height: 560)
        .interactiveDismissDisabled()
        .sheet(item: $editing) { DeckSettingsView(store: store, deck: $0) }
    }
}

/// Aralıktaki kitapların üniteleri. Hiçbiri seçilmezse hepsi gelir.
struct UnitPicker: View {
    @ObservedObject var store: StudyStore
    @State private var isOpen = false

    var body: some View {
        let range = store.selectedHSKBookRange
        let books = store.hskEdition.books.filter { range.start <= $0 && $0 <= range.end }
        let indexed = books.filter { !store.units(in: $0).isEmpty }
        let picked = Set(store.preferences.hskUnits ?? [])
        if !indexed.isEmpty {
            DisclosureGroup(isExpanded: $isOpen) {
                ForEach(indexed, id: \.self) { book in
                    HStack(alignment: .top, spacing: 12) {
                        Text(verbatim: "HSK \(book.rawValue)").foregroundStyle(.secondary).frame(width: 56, alignment: .leading).padding(.top, 3)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(store.units(in: book), id: \.self) { unit in
                                let lesson = HSKLesson(book: book, unit: unit)
                                let isOn = picked.contains(lesson)
                                Button { store.setHSKUnits(isOn ? picked.subtracting([lesson]) : picked.union([lesson])) } label: {
                                    Text(verbatim: "\(unit)").monospacedDigit().fontWeight(isOn ? .semibold : .regular)
                                        .foregroundStyle(isOn ? Color.white : .primary)
                                        .frame(maxWidth: .infinity).padding(.vertical, 4)
                                        .background(isOn ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: RoundedRectangle(cornerRadius: 6))
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityLabel(lesson.label).accessibilityAddTraits(isOn ? .isSelected : [])
                            }
                        }
                    }
                }
                HStack {
                    Text("Seçmezsen aralıktaki bütün üniteler gelir.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Bütün üniteler") { store.setHSKUnits([]) }.disabled(picked.isEmpty)
                }
                if indexed.count < books.count {
                    Text("HSK 5–9 için ünite bilgisi yok.").font(.callout).foregroundStyle(.secondary)
                }
            } label: {
                LabeledContent("Üniteler") { Text(picked.isEmpty ? "Bütün üniteler" : "\(picked.count) ünite seçili") }
            }
            .onAppear { isOpen = !picked.isEmpty }
        }
    }
}
