import AVFoundation
import Foundation
import Observation

/// « Dicter partout » : enregistre une courte dictée, la transcrit sur l'appareil,
/// la nettoie éventuellement avec l'IA, puis la remet au système :
/// - iPhone : copiée dans le presse-papiers (Apple interdit le micro aux claviers tiers) ;
/// - Mac : collée directement dans l'appli au premier plan (raccourci global ⌃⌥D).
@MainActor
@Observable
final class DictationController {
    static let shared = DictationController()

    private(set) var isRecording = false
    private(set) var isProcessing = false
    private(set) var liveText = ""
    private(set) var lastResult = ""
    var lastError: String?
    /// Que faire du texte final (défini par l'appli iPhone ou Mac).
    var onResult: ((String) -> Void)?

    private var mic: MicSource?
    private var transcriber: AppleLiveTranscriber?
    private var fileURL: URL?
    private var finals: [String] = []
    private var language: MeetingLanguage = .french

    private init() {}

    func toggle() async {
        if isRecording { await stop() } else { await start() }
    }

    func start() async {
        guard !isRecording, !isProcessing, !RecordingController.shared.isBusy else { return }
        lastError = nil
        guard await Permissions.microphone() else {
            lastError = ResumoError.microphoneDenied.localizedDescription
            return
        }
        language = AppSettings.dictationLanguage
        liveText = ""
        finals = []

        let mic = MicSource(speaker: "Moi")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("dictee-\(UUID().uuidString).m4a")

        if !AppSettings.forceWhisper, let locale = language.appleLocale, await SpeechSupport.appleSupports(locale) {
            let transcriber = AppleLiveTranscriber(speaker: "Moi")
            transcriber.onFinal = { [weak self] segment in
                guard let self else { return }
                self.finals.append(segment.text)
                self.liveText = self.finals.joined(separator: " ")
            }
            transcriber.onVolatile = { [weak self] text in
                guard let self else { return }
                self.liveText = (self.finals + (text.isEmpty ? [] : [text])).joined(separator: " ")
            }
            do {
                try await transcriber.start(locale: locale)
                mic.onBuffer = AppleLiveTranscriber.forwarder(to: transcriber)
                self.transcriber = transcriber
            } catch {
                self.transcriber = nil   // Whisper prendra le relais à la fin
            }
        }

        do {
            try await mic.start(fileURL: url)
        } catch {
            lastError = error.localizedDescription
            _ = await transcriber?.finish()
            transcriber = nil
            return
        }
        self.mic = mic
        fileURL = url
        isRecording = true
    }

    func stop() async {
        guard isRecording else { return }
        isRecording = false
        isProcessing = true
        await mic?.stop()
        if let fileURL { await ResilientAudioWriter.finalize(url: fileURL) }

        var text = ""
        do {
            if let transcriber {
                text = await transcriber.finish().map(\.text).joined(separator: " ")
            } else if let fileURL {
                text = try await WhisperEngine.shared.transcribe(url: fileURL, languageCode: language.whisperCode, speaker: "Moi")
                    .map(\.text).joined(separator: " ")
            }
            if AppSettings.dictationCleanup, !text.isEmpty {
                text = (try? await Summarizer.cleanDictation(text, language: language)) ?? text
            }
        } catch {
            lastError = error.localizedDescription
        }

        if let fileURL { try? FileManager.default.removeItem(at: fileURL) }
        mic = nil
        transcriber = nil
        fileURL = nil
        isProcessing = false

        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            if lastError == nil { lastError = "Aucune parole détectée." }
            return
        }
        lastResult = text
        liveText = text
        onResult?(text)
    }
}
