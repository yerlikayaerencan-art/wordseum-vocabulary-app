import AVFoundation
import SwiftUI

@MainActor
final class Pronunciation: ObservableObject {
    @Published var message: String?
    private let synthesizer = AVSpeechSynthesizer()
    @Published var preferredEnglishVoice: String?

    init(preferredEnglishVoice: String? = nil) {
        self.preferredEnglishVoice = preferredEnglishVoice
    }

    var britishMaleVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "en-GB" && $0.gender == .male }
            .sorted {
                if ($0.name == "Daniel") != ($1.name == "Daniel") { return $0.name == "Daniel" }
                if $0.name == $1.name && $0.quality != $1.quality { return $0.quality.rawValue > $1.quality.rawValue }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }

    var englishVoice: AVSpeechSynthesisVoice? {
        let voices = britishMaleVoices
        return voices.first { $0.identifier == preferredEnglishVoice } ?? voices.first ?? AVSpeechSynthesisVoice(language: "en-GB")
    }

    @discardableResult
    func speak(_ text: String, deck: Deck, slowly: Bool = false) -> Bool {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        let locale = deck.info.voice
        let selected = deck == .english ? englishVoice : AVSpeechSynthesisVoice(language: locale)
        guard let voice = selected, voice.language.prefix(2) == locale.prefix(2) else {
            message = String(localized: "\(deck.name) sesi bu Mac’te yok. Sistem Ayarları → Erişilebilirlik → Okuma ve Konuşma bölümünden ekleyebilirsin.")
            return false
        }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = slowly ? AVSpeechUtteranceDefaultSpeechRate * 0.72 : AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
        return true
    }
}

struct ListenButton: View {
    @EnvironmentObject private var pronunciation: Pronunciation
    let text: String
    let deck: Deck
    var title: LocalizedStringKey = "Kelimeyi dinle"

    var body: some View {
        Button { pronunciation.speak(text, deck: deck) } label: {
            Label(title, systemImage: "speaker.wave.2").labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel(title)
        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
}

struct PronunciationAlert: ViewModifier {
    @EnvironmentObject private var pronunciation: Pronunciation

    func body(content: Content) -> some View {
        content.alert("Telaffuz", isPresented: Binding(
            get: { pronunciation.message != nil },
            set: { if !$0 { pronunciation.message = nil } }
        )) {
            Button("Tamam", role: .cancel) { pronunciation.message = nil }
        } message: {
            Text(pronunciation.message ?? "")
        }
    }
}
