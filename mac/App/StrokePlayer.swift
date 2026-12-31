import SwiftUI

/// Plays the stroke animation once. The timeline is removed when the run ends or the window
/// closes, because even an idle timeline keeps laying out a hidden window on every frame.
struct StrokePlayer<Content: View>: View {
    @Binding var started: Date?
    let strokes: Int
    @ViewBuilder var content: (Double) -> Content
    @State private var stop: Task<Void, Never>?

    var body: some View {
        Group {
            if let started {
                TimelineView(.animation) { context in
                    content(max(0, context.date.timeIntervalSince(started)) / 0.40)
                }
            } else {
                content(.infinity)
            }
        }
        .onChange(of: started, initial: true) { _, run in
            // Every new run cancels the previous stop, so only the latest one takes effect.
            stop?.cancel()
            guard run != nil else { return }
            // Not tied to the view's lifetime: a closed window must not cancel the stop.
            stop = Task { @MainActor in
                try? await Task.sleep(for: .seconds(Double(strokes) * 0.40 + 0.6))
                if !Task.isCancelled { started = nil }
            }
        }
        .onDisappear { started = nil }
    }
}

struct MenuStrokeOrder: View {
    let card: Card
    @State private var started: Date?
    @State private var hasAutoplayed = false
    private var strokeCount: Int {
        card.diagrams.reduce(0) { $0 + $1.data.strokes.count }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let tones = card.diagramTones
            StrokePlayer(started: $started, strokes: strokeCount) { progress in
                HStack(spacing: 4) {
                    ForEach(Array(card.diagrams.enumerated()), id: \.offset) { index, diagram in
                        let preceding = card.diagrams.prefix(index).reduce(0) { $0 + $1.data.strokes.count }
                        StrokeDiagram(diagram, numbered: false, progress: progress - Double(preceding), tone: tones[index])
                            .aspectRatio(1, contentMode: .fit)
                    }
                }
            }
            .frame(height: 68)
            Button { started = .now } label: {
                Label("Tekrar oynat", systemImage: "arrow.counterclockwise").font(.caption)
            }
            .buttonStyle(.borderless)
        }
        .onAppear {
            guard !hasAutoplayed else { return }
            hasAutoplayed = true
            started = .now
        }
    }
}
