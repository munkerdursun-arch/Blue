import AVFoundation
import Foundation
import Speech

/// Transcription en direct avec le moteur Apple, pendant l'enregistrement.
/// Une instance par source audio (le micro, et le son des visios sur Mac), ce qui
/// permet d'attribuer chaque phrase à « Moi » ou « Participants ».
final class AppleLiveTranscriber {
    let speaker: String
    /// Phrase définitive (appelé sur le thread principal).
    var onFinal: ((TranscriptSegment) -> Void)?
    /// Texte provisoire en cours de reconnaissance (appelé sur le thread principal).
    var onVolatile: ((String) -> Void)?

    private var analyzer: SpeechAnalyzer?
    private var analyzerFormat: AVAudioFormat?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private let converter = BufferConverter()
    private let lock = NSLock()
    private var collected: [TranscriptSegment] = []

    init(speaker: String) {
        self.speaker = speaker
    }

    func start(locale: Locale) async throws {
        let resolved = await SpeechSupport.resolvedLocale(locale)
        let transcriber = SpeechSupport.makeTranscriber(locale: resolved, live: true)
        try await SpeechSupport.ensureInstalled(transcriber)

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        analyzerFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.continuation = continuation
        self.analyzer = analyzer

        let speaker = self.speaker
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    if result.isFinal {
                        guard let segment = SpeechSupport.segment(from: result, speaker: speaker) else { continue }
                        self.lock.withLock { self.collected.append(segment) }
                        await MainActor.run {
                            self.onVolatile?("")
                            self.onFinal?(segment)
                        }
                    } else {
                        let text = String(result.text.characters)
                        await MainActor.run { self.onVolatile?(text) }
                    }
                }
            } catch {
                print("Résumo : transcription interrompue (\(speaker)) : \(error)")
            }
        }

        try await analyzer.start(inputSequence: stream)
    }

    /// Fermeture à donner à une source audio. Créée ici, hors de tout acteur, car elle
    /// est appelée depuis le thread audio (et non depuis le thread principal).
    static func forwarder(to transcriber: AppleLiveTranscriber) -> (AVAudioPCMBuffer) -> Void {
        { [weak transcriber] buffer in transcriber?.append(buffer) }
    }

    /// Appelé depuis le thread audio pour chaque tampon capturé.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let format = analyzerFormat, let continuation else { return }
        guard let converted = try? converter.convert(buffer, to: format) else { return }
        continuation.yield(AnalyzerInput(buffer: converted))
    }

    /// Termine la transcription et renvoie toutes les phrases définitives.
    func finish() async -> [TranscriptSegment] {
        continuation?.finish()
        continuation = nil
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            print("Résumo : finalisation de la transcription : \(error)")
        }
        await resultsTask?.value
        return lock.withLock { collected }
    }
}
