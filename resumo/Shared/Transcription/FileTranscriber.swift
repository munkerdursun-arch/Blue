import AVFoundation
import Foundation
import Speech

/// Transcription d'un fichier audio déjà enregistré ou importé.
enum FileTranscriber {
    /// Choisit le moteur : Apple si la langue est gérée sur l'appareil (et que
    /// Whisper n'est pas forcé), sinon Whisper.
    static func transcribe(url: URL, language: MeetingLanguage, speaker: String) async throws -> (segments: [TranscriptSegment], engine: String) {
        if !AppSettings.forceWhisper, let locale = language.appleLocale, await SpeechSupport.appleSupports(locale) {
            let segments = try await transcribeWithApple(url: url, locale: locale, speaker: speaker)
            return (segments, "Apple (sur l'appareil)")
        }
        let segments = try await WhisperEngine.shared.transcribe(url: url, languageCode: language.whisperCode, speaker: speaker)
        return (segments, "Whisper (sur l'appareil)")
    }

    /// true si la transcription de cette langue passera par Whisper (plus lent).
    static func willUseWhisper(_ language: MeetingLanguage) async -> Bool {
        if AppSettings.forceWhisper { return true }
        guard let locale = language.appleLocale else { return true }
        return !(await SpeechSupport.appleSupports(locale))
    }

    static func transcribeWithApple(url: URL, locale: Locale, speaker: String) async throws -> [TranscriptSegment] {
        let resolved = await SpeechSupport.resolvedLocale(locale)
        let transcriber = SpeechSupport.makeTranscriber(locale: resolved, live: false)
        try await SpeechSupport.ensureInstalled(transcriber)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        await SpeechSupport.applyVocabulary(to: analyzer)
        let file = try AVAudioFile(forReading: url)

        async let segments = collect(transcriber, speaker: speaker)
        if let lastSample = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: lastSample)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await segments
    }

    private static func collect(_ transcriber: SpeechTranscriber, speaker: String) async throws -> [TranscriptSegment] {
        var out: [TranscriptSegment] = []
        for try await result in transcriber.results where result.isFinal {
            out += SpeechSupport.segments(from: result, speaker: speaker)
        }
        return out
    }
}
