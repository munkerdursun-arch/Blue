import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Capture du son du Mac (participants d'une visio Zoom, Teams, Meet, FaceTime…)
/// avec ScreenCaptureKit. Nécessite l'autorisation « Enregistrement de l'écran et
/// de l'audio système » (demandée par macOS au premier usage). Seul l'audio est
/// exploité ; le son de Résumo lui-même est exclu.
final class SystemAudioSource: NSObject, AudioSource, SCStreamOutput, SCStreamDelegate {
    let speaker: String
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onLevel: ((Float) -> Void)?
    var isPaused = false

    private var stream: SCStream?
    private var writer: AVAudioFile?
    private var fileURL: URL?
    private let converter = BufferConverter()
    private let queue = DispatchQueue(label: "resumo.system-audio")

    init(speaker: String) {
        self.speaker = speaker
    }

    func start(fileURL: URL) async throws {
        self.fileURL = fileURL
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw ResumoError.systemAudio("autorise Résumo dans Réglages Système › Confidentialité et sécurité › Enregistrement de l'écran et de l'audio système.")
        }
        guard let display = content.displays.first else { throw ResumoError.systemAudio("aucun écran trouvé.") }

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        // Vidéo réduite au minimum : on n'en fait rien.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        queue.sync { writer = nil }   // referme le fichier
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let pcm = sampleBuffer.pcmBuffer(),
              let mono = AudioFiles.monoFormat(sampleRate: pcm.format.sampleRate),
              let monoBuffer = try? converter.convert(pcm, to: mono) else { return }
        if isPaused { return }
        if writer == nil, let fileURL {
            writer = try? AudioFiles.makeWriter(url: fileURL, format: mono)
        }
        try? writer?.write(from: monoBuffer)
        onBuffer?(monoBuffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        print("Résumo : capture audio système arrêtée : \(error)")
    }
}

private extension CMSampleBuffer {
    /// Convertit un tampon CoreMedia en AVAudioPCMBuffer.
    func pcmBuffer() -> AVAudioPCMBuffer? {
        guard let description = formatDescription,
              var asbd = description.audioStreamBasicDescription,
              let format = AVAudioFormat(streamDescription: &asbd) else { return nil }
        let frames = AVAudioFrameCount(numSamples)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(self, at: 0, frameCount: Int32(frames),
                                                                  into: buffer.mutableAudioBufferList)
        return status == noErr ? buffer : nil
    }
}
