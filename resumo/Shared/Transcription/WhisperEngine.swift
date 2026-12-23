import Foundation
import WhisperKit

/// Whisper sur l'appareil (WhisperKit, Core ML). Aucune donnée ne quitte l'appareil ;
/// seul le modèle est téléchargé une fois (plusieurs centaines de Mo).
///
/// Utilisé pour : les langues que le moteur Apple ne gère pas (ex. turc si absent),
/// le mode « Auto / plusieurs langues », ou si l'option « Toujours Whisper » est activée.
actor WhisperEngine {
    static let shared = WhisperEngine()

    /// Modèles proposés dans les réglages. Noms du dépôt argmaxinc/whisperkit-coreml.
    /// (À vérifier si WhisperKit renomme ses modèles : un nom inconnu provoque une
    /// erreur de téléchargement, visible dans l'appli.)
    static let models: [(id: String, label: String)] = [
        ("openai_whisper-large-v3-v20240930_turbo", "Large v3 Turbo — le plus précis (Mac)"),
        ("openai_whisper-large-v3-v20240930_turbo_632MB", "Large v3 Turbo compact — précis (iPhone)"),
        ("openai_whisper-small", "Small — rapide, moins précis"),
    ]

    static var defaultModel: String {
        #if os(macOS)
        return models[0].id
        #else
        return models[1].id
        #endif
    }

    private var pipe: WhisperKit?
    private var loadedModel: String?

    /// true si le modèle choisi est déjà chargé en mémoire (pas de préparation à attendre).
    var isLoaded: Bool { pipe != nil && loadedModel == AppSettings.whisperModel }

    func transcribe(url: URL, languageCode: String?, speaker: String) async throws -> [TranscriptSegment] {
        let model = AppSettings.whisperModel
        if pipe == nil || loadedModel != model {
            pipe = try await WhisperKit(WhisperKitConfig(model: model))
            loadedModel = model
        }
        guard let pipe else { throw ResumoError.speechUnavailable("Whisper n'a pas pu être chargé.") }

        var options = DecodingOptions()
        options.task = .transcribe
        options.language = languageCode
        options.detectLanguage = (languageCode == nil)
        options.skipSpecialTokens = true
        options.chunkingStrategy = .vad   // découpe sur les silences : fichiers longs OK
        // Vocabulaire personnel : donné à Whisper comme « contexte » pour l'orthographe des noms.
        let vocabulary = AppSettings.vocabulary
        if !vocabulary.isEmpty, let tokenizer = pipe.tokenizer {
            options.promptTokens = tokenizer.encode(text: " " + vocabulary.joined(separator: ", "))
                .filter { $0 < tokenizer.specialTokens.specialTokenBegin }
        }

        let results = try await pipe.transcribe(audioPath: url.path, decodeOptions: options)
        return results
            .flatMap { $0.segments }
            .compactMap { seg -> TranscriptSegment? in
                let text = Self.clean(seg.text)
                guard !text.isEmpty else { return nil }
                var segment = TranscriptSegment(start: Double(seg.start), end: Double(seg.end), text: text, speaker: speaker)
                segment.confidence = min(1, max(0, exp(Double(seg.avgLogprob))))
                return segment
            }
    }

    /// Retire les jetons spéciaux résiduels du type <|fr|> ou <|0.00|>.
    private static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: "<\\|[^|]*\\|>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
