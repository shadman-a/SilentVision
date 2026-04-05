//
//  SpeechService.swift
//  SilentVision
//

import AVFAudio
import Combine
import Foundation

@MainActor
final class SpeechService: NSObject, ObservableObject {
    @Published private(set) var isSpeaking = false

    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ text: String) {
        let cleaned = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleaned.isEmpty else { return }

        stop()
        configureAudioSession()

        let utterance = AVSpeechUtterance(string: cleaned)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.88
        utterance.pitchMultiplier = 1.0
        utterance.voice = preferredVoice(for: Locale.current.identifier)

        if #available(iOS 17.0, *) {
            utterance.prefersAssistiveTechnologySettings = true
        }

        synthesizer.speak(utterance)
    }

    func stop() {
        guard synthesizer.isSpeaking else { return }
        synthesizer.stopSpeaking(at: .immediate)
    }

    private func configureAudioSession() {
        let audioSession = AVAudioSession.sharedInstance()
        try? audioSession.setCategory(
            .playback,
            mode: .spokenAudio,
            options: [.duckOthers, .allowAirPlay, .allowBluetoothHFP, .allowBluetoothA2DP]
        )
        try? audioSession.setActive(true)
    }

    private func preferredVoice(for localeIdentifier: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices()
        guard !voices.isEmpty else {
            return AVSpeechSynthesisVoice(language: localeIdentifier)
        }

        let normalizedLocale = localeIdentifier.replacingOccurrences(of: "_", with: "-").lowercased()
        let languageCode = normalizedLocale.split(separator: "-").first.map(String.init) ?? normalizedLocale

        return voices.max { lhs, rhs in
            voiceScore(lhs, locale: normalizedLocale, languageCode: languageCode) <
                voiceScore(rhs, locale: normalizedLocale, languageCode: languageCode)
        } ?? AVSpeechSynthesisVoice(language: localeIdentifier)
    }

    private func voiceScore(_ voice: AVSpeechSynthesisVoice, locale: String, languageCode: String) -> Int {
        let normalizedVoiceLanguage = voice.language.replacingOccurrences(of: "_", with: "-").lowercased()
        let voiceLanguageCode = normalizedVoiceLanguage.split(separator: "-").first.map(String.init) ?? normalizedVoiceLanguage

        var score = 0

        if normalizedVoiceLanguage == locale {
            score += 120
        } else if voiceLanguageCode == languageCode {
            score += 80
        }

        switch voice.quality {
        case .premium:
            score += 30
        case .enhanced:
            score += 20
        default:
            break
        }

        return score
    }
}

extension SpeechService: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = true
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isSpeaking = false
        }
    }
}
