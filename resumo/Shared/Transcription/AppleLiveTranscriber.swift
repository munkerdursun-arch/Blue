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
        await SpeechSupport.applyVocabulary(to: analyzer)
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
                        let pieces = SpeechSupport.segments(from: result, speaker: speaker)
                        guard !pieces.isEmpty else { continue }
                        self.lock.withLock { self.collected.append(contentsOf: pieces) }
                        await MainActor.run {
                            self.onVolatile?("")
                            pieces.forEach { self.onFinal?($0) }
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
    /// Délai maximal : si le moteur ne rend pas la main (vu sur iPhone après un
    /// silence), on l'arrête et on garde les phrases déjà reçues.
    func finish(timeout: Double = 4) async -> [TranscriptSegment] {
        continuation?.finish()
        continuation = nil
        let analyzer = self.analyzer
        let finalized = await waitAtMost(timeout) {
            do { try await analyzer?.finalizeAndFinishThroughEndOfInput() }
            catch { print("Résumo : finalisation de la transcription : \(error)") }
        }
        if !finalized {
            print("Résumo : finalisation trop longue, arrêt forcé")
            _ = await waitAtMost(1) { await analyzer?.cancelAndFinishNow() }
        }
        let task = resultsTask
        if !(await waitAtMost(1.5) { await task?.value }) { task?.cancel() }
        self.analyzer = nil
        resultsTask = nil
        return lock.withLock { collected }
    }
}

/// Lance `operation` et attend au plus `seconds` secondes.
/// Renvoie true si elle s'est terminée à temps, false sinon (elle continue alors seule).
func waitAtMost(_ seconds: Double, _ operation: @escaping @Sendable () async -> Void) async -> Bool {
    let gate = OnceGate()
    return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
        Task {
            await operation()
            gate.fire { continuation.resume(returning: true) }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            gate.fire { continuation.resume(returning: false) }
        }
    }
}

/// N'exécute qu'une seule fois la première action reçue (course entre deux tâches).
private final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func fire(_ action: () -> Void) {
        let first = lock.withLock { () -> Bool in
            if done { return false }
            done = true
            return true
        }
        if first { action() }
    }
}
