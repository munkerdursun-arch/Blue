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
            attributeOptions: [.audioTimeRange, .transcriptionConfidence]
        )
    }

    /// Vocabulaire personnel (noms de produits, de personnes, jargon) : aide la reconnaissance.
    static func applyVocabulary(to analyzer: SpeechAnalyzer) async {
        let words = AppSettings.vocabulary
        guard !words.isEmpty else { return }
        let context = AnalysisContext()
        context.contextualStrings = [.general: words]
        try? await analyzer.setContext(context)
    }

    /// Découpe un résultat en morceaux courts, d'après l'horodatage de chaque mot : à chaque
    /// pause de plus de 0,4 s et à chaque fin de phrase. Sans cela, une courte intervention
    /// d'une autre personne resterait noyée dans une longue phrase attribuée à une seule voix.
    /// Les morceaux consécutifs d'une même voix sont recollés après la reconnaissance des voix.
    static func segments(from result: SpeechTranscriber.Result, speaker: String) -> [TranscriptSegment] {
        var pieces: [TranscriptSegment] = []
        var text = ""
        var start: Double?
        var end = 0.0
        var confidences: [Double] = []

        func flush() {
            let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, let s = start {
                var piece = TranscriptSegment(start: s, end: max(end, s), text: clean, speaker: speaker)
                if !confidences.isEmpty { piece.confidence = confidences.reduce(0, +) / Double(confidences.count) }
                pieces.append(piece)
            }
            text = ""
            start = nil
            confidences = []
        }

        for run in result.text.runs {
            let piece = String(result.text[run.range].characters)
            if let range = run.audioTimeRange {
                let s = range.start.seconds
                let e = (range.start + range.duration).seconds
                if s.isFinite, e.isFinite {
                    if start != nil, s - end > 0.4 { flush() }
                    if start == nil { start = s }
                    end = max(end, e)
                }
            }
            if let confidence = run.transcriptionConfidence,
               !piece.trimmingCharacters(in: .whitespaces).isEmpty { confidences.append(confidence) }
            text += piece
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            if let last = trimmed.last, ".?!…".contains(last), start != nil { flush() }
        }
        flush()

        // Sans horodatage par mot : une seule phrase, comme avant.
        if pieces.isEmpty, let whole = segment(from: result, speaker: speaker) { return [whole] }
        return pieces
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
