import SwiftUI

private final class GlyphPaths {
    private static let cache: NSCache<NSString, GlyphPaths> = {
        let cache = NSCache<NSString, GlyphPaths>()
        cache.countLimit = 64
        return cache
    }()

    // Animated diagrams are recreated every frame. Parse each character's outline once.
    static func cached(_ diagram: CharacterDiagram) -> GlyphPaths {
        let key = diagram.hanzi as NSString
        if let paths = cache.object(forKey: key) { return paths }
        let paths = GlyphPaths(diagram.data)
        cache.setObject(paths, forKey: key)
        return paths
    }

    let outlines: [Path]
    let medians: [Path]
    let starts: [CGPoint]

    init(_ data: StrokeData) {
        outlines = data.strokes.map(Self.outline)
        medians = data.medians.map { points in
            Path { path in
                for (index, point) in points.enumerated() where point.count == 2 {
                    let position = Self.convert(point[0], point[1])
                    if index == 0 { path.move(to: position) } else { path.addLine(to: position) }
                }
            }
        }
        starts = data.medians.map {
            guard let point = $0.first, point.count == 2 else { return .zero }
            return Self.convert(point[0], point[1])
        }
    }

    private static func convert(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: x, y: 900 - y)
    }

    private static func outline(_ source: String) -> Path {
        let tokens = source.split(separator: " ")
        var index = 0
        func point() -> CGPoint? {
            guard index + 1 < tokens.count, let x = Double(tokens[index]),
                  let y = Double(tokens[index + 1]) else { return nil }
            index += 2
            return convert(x, y)
        }
        var path = Path()
        while index < tokens.count {
            let command = tokens[index]
            index += 1
            switch command {
            case "M":
                guard let end = point() else { return path }
                path.move(to: end)
            case "L":
                guard let end = point() else { return path }
                path.addLine(to: end)
            case "Q":
                guard let control = point(), let end = point() else { return path }
                path.addQuadCurve(to: end, control: control)
            case "C":
                guard let first = point(), let second = point(), let end = point() else { return path }
                path.addCurve(to: end, control1: first, control2: second)
            case "Z":
                path.closeSubpath()
            default:
                return path
            }
        }
        return path
    }
}

struct StrokeDiagram: View {
    let hanzi: String
    let numbered: Bool
    let progress: Double
    private let glyph: GlyphPaths
    private let ink: GraphicsContext.Shading

    init(_ diagram: CharacterDiagram, numbered: Bool = false, progress: Double = .infinity, tone: PinyinTone? = nil) {
        hanzi = diagram.hanzi
        self.numbered = numbered
        self.progress = progress
        glyph = GlyphPaths.cached(diagram)
        ink = tone.map { .color($0.color) } ?? .foreground
    }

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let scale = side / 1080
            let offset = CGPoint(x: (size.width - side) / 2 + 28 * scale,
                                 y: (size.height - side) / 2 + 28 * scale)
            let transform = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                              tx: offset.x, ty: offset.y)
            let grid = Path { path in
                path.addRect(CGRect(x: 0.5, y: 0.5, width: size.width - 1, height: size.height - 1))
                path.move(to: CGPoint(x: size.width / 2, y: 0))
                path.addLine(to: CGPoint(x: size.width / 2, y: size.height))
                path.move(to: CGPoint(x: 0, y: size.height / 2))
                path.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            }
            context.stroke(grid, with: .color(Color.primary.opacity(0.17)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
            for (index, outline) in glyph.outlines.enumerated() {
                let path = outline.applying(transform)
                let fraction = progress - Double(index)
                context.fill(path, with: .color(Color.primary.opacity(0.14)))
                if fraction >= 1 {
                    context.fill(path, with: ink)
                } else if fraction > 0, index < glyph.medians.count {
                    var clipped = context
                    clipped.clip(to: path)
                    let trace = glyph.medians[index].trimmedPath(from: 0, to: fraction)
                    clipped.stroke(trace.applying(transform), with: ink,
                                   style: StrokeStyle(lineWidth: 180 * scale, lineCap: .round, lineJoin: .round))
                }
            }
            if numbered {
                var occupied: [CGPoint] = []
                let radius: CGFloat = side < 56 ? 4 : 5.5
                for (index, start) in glyph.starts.enumerated() {
                    let anchor = start.applying(transform)
                    let position = labelPosition(anchor, occupied: occupied, size: size, radius: radius)
                    occupied.append(position)
                    if position != anchor {
                        let pointer = Path { path in
                            path.move(to: anchor)
                            path.addLine(to: position)
                        }
                        context.stroke(pointer, with: .color(.orange), lineWidth: 0.7)
                    }
                    let circle = CGRect(x: position.x - radius, y: position.y - radius,
                                        width: 2 * radius, height: 2 * radius)
                    context.fill(Path(ellipseIn: circle), with: .color(.orange))
                    context.draw(Text("\(index + 1)").font(.system(size: radius + 1, weight: .bold))
                        .foregroundStyle(.black), at: position)
                }
            }
        }
        .accessibilityLabel("\(hanzi), \(glyph.outlines.count) çizgi")
    }

    private func labelPosition(_ anchor: CGPoint, occupied: [CGPoint], size: CGSize, radius: CGFloat) -> CGPoint {
        let step = 2 * radius + 1
        let offsets: [CGPoint] = [
            .zero, CGPoint(x: step, y: 0), CGPoint(x: -step, y: 0),
            CGPoint(x: 0, y: step), CGPoint(x: 0, y: -step),
            CGPoint(x: step, y: step), CGPoint(x: -step, y: step),
            CGPoint(x: step, y: -step), CGPoint(x: -step, y: -step)
        ]
        for offset in offsets {
            let candidate = CGPoint(x: anchor.x + offset.x, y: anchor.y + offset.y)
            guard candidate.x >= radius, candidate.y >= radius,
                  candidate.x <= size.width - radius, candidate.y <= size.height - radius else { continue }
            if occupied.allSatisfy({ hypot($0.x - candidate.x, $0.y - candidate.y) >= step }) {
                return candidate
            }
        }
        return anchor
    }
}

/// Menü çubuğu ve widget için yan yana kısa kartlar.
struct CardColumns: View {
    static let limit = 3
    let cards: DisplayCard
    var compact = false
    var refresh: ((Deck) -> Void)? = nil
    var chineseTerm: ((Card) -> AnyView)? = nil
    var listActions: ((Deck) -> AnyView)? = nil
    /// Anlamı henüz olmayan kelimenin durumu.
    var missingMeaning: ((Deck, AdvancedWord) -> AnyView)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: compact ? 9 : 16) {
            let decks = Array(cards.decks.prefix(Self.limit))
            ForEach(decks) { deck in
                if deck != decks.first { Divider() }
                column(deck)
            }
        }
    }

    private func heading(_ deck: Deck, _ place: String, named: Bool) -> some View {
        HStack(spacing: 6) {
            if named { Text(deck.name).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1) }
            if refresh == nil { Spacer(minLength: 0) }
            LevelBadge(text: place, compact: compact)
        }
    }

    private func column(_ deck: Deck) -> some View {
        VStack(alignment: .leading, spacing: compact ? 5 : 8) {
            HStack(spacing: 6) {
                DeckMark(deck: deck, size: compact ? 16 : 20)
                // Yer daralınca önce dilin adı, sonra ünite düşer.
                ViewThatFits(in: .horizontal) {
                    heading(deck, cards.place(for: deck), named: true)
                    heading(deck, cards.place(for: deck), named: false)
                    heading(deck, cards.place(for: deck, short: true), named: false)
                }
                if let refresh {
                    Spacer(minLength: 0)
                    Button { refresh(deck) } label: { Image(systemName: "arrow.clockwise").font(.caption) }
                        .buttonStyle(.borderless)
                        .help("Sıradaki \(deck.name) kelimesi")
                        .accessibilityLabel("Sıradaki \(deck.name) kelimesi")
                }
            }
            if deck == .chinese {
                if let card = cards.chinese {
                    if let chineseTerm, !card.diagrams.isEmpty { chineseTerm(card) } else { term(Text(card.word.tonedHanzi)) }
                    Text(card.word.tonedPinyin)
                        .font(.system(size: compact ? 14 : 18, weight: .medium)).lineLimit(2).minimumScaleFactor(0.75)
                    meaning(card.shortMeaning)
                } else {
                    meaning(String(localized: "Dil ayarlarından bir liste veya HSK aralığı seç."))
                }
            } else if let word = cards.word(for: deck) {
                FrenchTerm(word: word) { term($0) }
                if !word.meaning.isEmpty { meaning(word.meaning) } else if let missingMeaning {
                    missingMeaning(deck, word)
                } else {
                    meaning(String(localized: "Anlamı sözlükten alınıyor…"))
                }
            } else {
                meaning(String(localized: "Bu listede henüz kelime yok."))
            }
            if let listActions {
                Spacer(minLength: 0)
                if cards.term(for: deck) != nil { listActions(deck) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: listActions == nil ? nil : .infinity, alignment: .topLeading)
    }

    private func term(_ text: Text) -> some View {
        text.font(.system(size: compact ? 18 : 24, weight: .semibold, design: .serif))
            .lineLimit(3).minimumScaleFactor(0.6)
    }

    private func meaning(_ text: String) -> some View {
        Text(text).font(compact ? .caption : .callout).foregroundStyle(.secondary).lineLimit(compact ? 5 : 4)
    }
}

/// Kelimenin seviyesi veya listesi.
struct LevelBadge: View {
    let text: String
    var compact = false

    var body: some View {
        if !text.isEmpty {
            Text(verbatim: text).font(.system(size: compact ? 9 : 11, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, compact ? 4 : 7).padding(.vertical, compact ? 1 : 2)
                .background(.quaternary, in: Capsule())
        }
    }
}

extension DisplayCard {
    func place(for deck: Deck, short: Bool = false) -> String {
        deck == .chinese ? (short ? chinese?.shortLabel : chinese?.placeLabel) ?? "" : word(for: deck).map { Deck.listName($0.level) } ?? ""
    }
}

/// Her dilin kısa işareti: yuvarlatılmış renkli kare, Ayarlar uygulamasındaki simgeler gibi.
struct DeckMark: View {
    let deck: Deck
    var size: CGFloat = 24

    var body: some View {
        Text(deck.info.mark)
            .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
            .minimumScaleFactor(0.5)
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(deck.tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension Deck {
    var tint: Color {
        let palette: [Color] = [.red, .indigo, .blue, .orange, .pink, .green, .teal, .purple, .cyan, .mint, .brown]
        let index = Deck.catalog.firstIndex { $0.deck == self } ?? 0
        return palette[index % palette.count]
    }
}

struct FrenchTerm<Content: View>: View {
    let word: AdvancedWord
    @ViewBuilder var content: (Text) -> Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content(Text(coloredTerm))
    }

    private var masculine: Color {
        colorScheme == .dark ? Color(red: 0.65, green: 0.82, blue: 0.98) : Color(red: 0.18, green: 0.43, blue: 0.62)
    }
    private var feminine: Color {
        colorScheme == .dark ? Color(red: 0.99, green: 0.67, blue: 0.80) : Color(red: 0.69, green: 0.26, blue: 0.44)
    }
    private var neuter: Color {
        colorScheme == .dark ? Color(red: 0.66, green: 0.88, blue: 0.68) : Color(red: 0.20, green: 0.49, blue: 0.27)
    }

    private var coloredTerm: AttributedString {
        if word.deck != .french {
            var text = AttributedString(word.term)
            if word.grammar.contains("eril") || word.grammar.contains("ortak") { text.foregroundColor = masculine }
            if word.grammar.contains("dişil") { text.foregroundColor = feminine }
            if word.grammar.contains("nötr") { text.foregroundColor = neuter }
            return text
        }
        var result = AttributedString()
        for part in word.frenchTermParts {
            var text = AttributedString(part.text)
            switch part.gender {
            case .masculine: text.foregroundColor = masculine
            case .feminine: text.foregroundColor = feminine
            case .both, nil:
                break
            }
            result += text
        }
        return result
    }
}

enum PinyinTone: Int {
    case first = 0xDC2626
    case second = 0x16A34A
    case third = 0x2563EB
    case fourth = 0x9333EA
    case neutral = 0x9CA3AF

    init(_ syllable: Substring) {
        let marks = syllable.decomposedStringWithCanonicalMapping.unicodeScalars
        if marks.contains("\u{0304}") { self = .first }
        else if marks.contains("\u{0301}") { self = .second }
        else if marks.contains("\u{030C}") { self = .third }
        else if marks.contains("\u{0300}") { self = .fourth }
        else { self = .neutral }
    }

    var color: Color {
        Color(.sRGB, red: Double(rawValue >> 16) / 255,
              green: Double((rawValue >> 8) & 0xFF) / 255,
              blue: Double(rawValue & 0xFF) / 255)
    }
}

extension Word {
    // The bundled dictionary separates syllables with spaces, except for this entry.
    func syllables(in reading: String) -> [Substring] {
        if hanzi == "致力于", reading == "zhìlìyú" { return ["zhì", "lì", "yú"] }
        return reading.split(whereSeparator: \.isWhitespace)
    }

    var tonedPinyin: AttributedString {
        var text = AttributedString()
        var seen = Set<String>()
        for reading in readings.map(\.pinyin) where seen.insert(reading).inserted {
            if !text.characters.isEmpty { text += AttributedString(" / ") }
            let syllables = syllables(in: reading)
            let separator = reading.contains(where: \.isWhitespace) ? " " : ""
            for (index, syllable) in syllables.enumerated() {
                if index > 0 { text += AttributedString(separator) }
                var fragment = AttributedString(String(syllable))
                fragment.foregroundColor = PinyinTone(syllable).color
                text += fragment
            }
        }
        return text
    }

    // Use the first listed pronunciation for the Hanzi. All readings retain their own colors.
    var characterTones: [PinyinTone?] {
        let syllables = readings.first.map { self.syllables(in: $0.pinyin) } ?? []
        let isHanzi = hanzi.map { character in
            character.unicodeScalars.first?.properties.isUnifiedIdeograph == true
        }
        guard isHanzi.filter({ $0 }).count == syllables.count else {
            return Array(repeating: nil, count: hanzi.count)
        }
        var tones = syllables.map(PinyinTone.init).makeIterator()
        return isHanzi.map { $0 ? tones.next() : nil }
    }

    var tonedHanzi: AttributedString {
        zip(hanzi, characterTones).reduce(into: AttributedString()) { text, pair in
            var character = AttributedString(String(pair.0))
            character.foregroundColor = pair.1?.color
            text += character
        }
    }
}

extension Card {
    var diagramTones: [PinyinTone?] {
        var characters = Array(zip(word.hanzi, word.characterTones))[...]
        return diagrams.map { diagram in
            guard let index = characters.firstIndex(where: { String($0.0) == diagram.hanzi }) else {
                return nil
            }
            let tone = characters[index].1
            characters = characters.suffix(from: characters.index(after: index))
            return tone
        }
    }
}
