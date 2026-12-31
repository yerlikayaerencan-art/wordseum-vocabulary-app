import SwiftUI
import WidgetKit

struct HSKEntry: TimelineEntry {
    let date: Date
    var display = DisplayCard()
    var unavailable = false
    var card: Card? { display.chinese }
}

struct HSKProvider: TimelineProvider {
    private static let strokes = (try? HSK.resource("strokes", as: StrokeCatalog.self).characters) ?? [:]

    func placeholder(in context: Context) -> HSKEntry { preview }

    private var preview: HSKEntry {
        let word = Word(hanzi: "学习", level: 1, readings: [Reading(pinyin: "xué xí", meanings: ["to study"])])
        let chinese = Card(word: word, courseLevel: 1, unit: 0, fullMeaning: "Öğrenmek",
                           shortMeaning: "Öğrenmek", meaningLanguage: .turkish, diagrams: [])
        let french = AdvancedWord(deck: .french, level: "C1", term: "étayer", grammar: "fiil",
                                  meaning: "Kanıtla desteklemek", example: "")
        let english = AdvancedWord(deck: .english, level: "C2", term: "dovetail", grammar: "fiil",
                                   meaning: "Birbirine tam uymak", example: "")
        return HSKEntry(date: .now, display: DisplayCard(chinese: chinese, english: english, french: french))
    }

    func getSnapshot(in context: Context, completion: @escaping (HSKEntry) -> Void) {
        completion(context.isPreview ? preview : entries(starting: .now).0[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HSKEntry>) -> Void) {
        let (entries, policy) = entries(starting: .now)
        completion(Timeline(entries: entries, policy: policy))
    }

    private func entries(starting now: Date) -> ([HSKEntry], TimelineReloadPolicy) {
        guard let file = HSK.sharedFile, let data = try? Data(contentsOf: file),
              let schedule = try? JSONDecoder().decode(WidgetCards.self, from: data) else {
            return ([HSKEntry(date: now, unavailable: true)], .never)
        }
        let displays = schedule.displays(starting: now, length: schedule.daily ? 8 : 1, strokes: Self.strokes)
        let current = HSKEntry(date: now, display: displays[0])
        guard schedule.daily else { return ([current], .never) }
        let calendar = schedule.calendar
        let midnight = calendar.startOfDay(for: now)
        let upcoming = displays.dropFirst().enumerated().compactMap { index, display -> HSKEntry? in
            guard let date = calendar.date(byAdding: .day, value: index + 1, to: midnight) else { return nil }
            return HSKEntry(date: date, display: display)
        }
        let reload = calendar.date(byAdding: .day, value: 8, to: midnight) ?? now.addingTimeInterval(691_200)
        return ([current] + upcoming, .after(reload))
    }
}

struct WidgetCard: View {
    let entry: HSKEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Wordseum").font(.headline)
                Spacer()
                Link(destination: HSK.refreshURL) {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Sıradaki kelimeler")
            }
            if entry.unavailable {
                Text("Kartları masaüstüne göndermek için Wordseum’u aç.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
            } else {
                CardColumns(cards: entry.display, compact: true)
                if let card = entry.card, !card.diagrams.isEmpty {
                    let tones = card.diagramTones
                    Link(destination: HSK.appURL) {
                        HStack(spacing: 4) {
                            ForEach(Array(card.diagrams.enumerated()), id: \.offset) { index, diagram in
                                StrokeDiagram(diagram, numbered: true, tone: tones[index])
                                    .frame(width: 32, height: 32)
                            }
                            Image(systemName: "play.circle")
                        }
                    }
                    .accessibilityLabel("Çizgi sırasını oynat")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(HSK.appURL)
        .containerBackground(for: .widget) { Color(nsColor: .windowBackgroundColor) }
    }
}

@main
struct HSKKartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: HSK.widgetKind, provider: HSKProvider()) { entry in
            WidgetCard(entry: entry)
        }
        .configurationDisplayName("Wordseum")
        .description("Seçtiğin dillerin günlük kelimeleri, yan yana.")
        .supportedFamilies([.systemLarge])
    }
}
