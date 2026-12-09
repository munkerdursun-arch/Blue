import AVFoundation
import Foundation

/// Capture du micro avec AVAudioEngine : écrit un fichier AAC et émet des tampons mono.
final class MicSource: AudioSource {
    let speaker: String
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onLevel: ((Float) -> Void)?
    var isPaused = false

    private let engine = AVAudioEngine()
    private let converter = BufferConverter()
    private var writer: AVAudioFile?
    private var interruptionObserver: NSObjectProtocol?

    init(speaker: String) {
        self.speaker = speaker
    }

    func start(fileURL: URL) async throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default,
                                options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
        observeInterruptions()
        #endif

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw ResumoError.noMicrophone }
        guard let mono = AudioFiles.monoFormat(sampleRate: inputFormat.sampleRate) else { throw ResumoError.audioFormat }

        writer = try AudioFiles.makeWriter(url: fileURL, format: mono)

        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            guard let self, let monoBuffer = try? self.converter.convert(buffer, to: mono) else { return }
            if self.isPaused {
                self.onLevel?(0)
                return
            }
            try? self.writer?.write(from: monoBuffer)
            self.onLevel?(AudioLevel.of(monoBuffer))
            self.onBuffer?(monoBuffer)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        writer = nil   // libérer le fichier le referme proprement
        #if os(iOS)
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    #if os(iOS)
    /// Après un appel téléphonique ou une alarme, l'enregistrement reprend tout seul.
    private func observeInterruptions() {
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            if !self.engine.isRunning { try? self.engine.start() }
        }
    }
    #endif
}
