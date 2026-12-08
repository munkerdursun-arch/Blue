import Foundation
import Speech

/// Vérifie ce que le moteur de transcription d'Apple (SpeechAnalyzer, iOS/macOS 26)
/// gère sur CET appareil, et télécharge le modèle de langue si besoin.
///
/// Apple ne publie pas de liste figée des langues : on interroge le système au
/// moment de l'utilisation. Si une langue n'est pas gérée (le turc n'est pas
/// confirmé), Résumo bascule automatiquement sur Whisper.
enum SpeechSupport {
    private static var cache: [String: Bool] = [:]

    static func appleSupports(_ locale: Locale) async -> Bool {
        if let cached = cache[locale.identifier] { return cached }
        guard SpeechTranscriber.isAvailable else {
            cache[locale.identifier] = false
            return false
        }
        let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) != nil
        cache[locale.identifier] = supported
        return supported
    }

    /// Locale exacte attendue par le moteur (ex. fr-FR), ou la locale d'origine.
    static func resolvedLocale(_ locale: Locale) async -> Locale {
        await SpeechTranscriber.supportedLocale(equivalentTo: locale) ?? locale
    }

    /// Télécharge et installe le modèle de langue (une seule fois, hors ligne ensuite).
    static func ensureInstalled(_ transcriber: SpeechTranscriber) async throws {
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
    }

    static func makeTranscriber(locale: Locale, live: Bool) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale,
            transcriptionOptions: [],
            reportingOptions: live ? [.volatileResults] : [],
            attributeOptions: [.audioTimeRange]
        )
    }

    static func segment(from result: SpeechTranscriber.Result, speaker: String) -> TranscriptSegment? {
        let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let start = result.range.start.seconds
        let end = (result.range.start + result.range.duration).seconds
        return TranscriptSegment(start: start.isFinite ? start : 0,
                                 end: end.isFinite ? end : 0,
                                 text: text, speaker: speaker)
    }
}
