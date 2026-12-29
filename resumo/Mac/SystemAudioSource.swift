import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Capture du son du Mac (participants d'une visio Zoom, Teams, Meet, FaceTime…)
/// avec ScreenCaptureKit. Nécessite l'autorisation « Enregistrement de l'écran et
/// de l'audio système » (demandée par macOS au premier usage). Seul l'audio est
/// exploité ; le son de Résumo lui-même est exclu.
final class SystemAudioSource: NSObject, AudioSource, SCStreamOutput, SCStreamDelegate, SCRecordingOutputDelegate {
    let speaker: String
    /// true : enregistre aussi une vidéo de l'écran (avec le son du Mac et le micro).
    let recordScreen: Bool
    /// Vidéo de l'écran en cours ou terminée (dossier Vidéos › Résumo).
    private(set) var videoURL: URL?
    var onBuffer: ((AVAudioPCMBuffer) -> Void)?
    var onLevel: ((Float) -> Void)?
    var isPaused = false

    private var stream: SCStream?
    private var recording: SCRecordingOutput?
    private var videoDone = false
    private var writer: ResilientAudioWriter?
    private var fileURL: URL?
    private let converter = BufferConverter()
    private let queue = DispatchQueue(label: "resumo.system-audio")

    init(speaker: String, recordScreen: Bool = false) {
        self.speaker = speaker
        self.recordScreen = recordScreen
    }

    /// true si macOS autorise Résumo à enregistrer l'écran et le son du Mac.
    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// Affiche la demande d'autorisation de macOS (et ajoute Résumo à la liste des Réglages).
    @discardableResult
    static func requestPermission() -> Bool { CGRequestScreenCaptureAccess() }

    static let permissionHelp = "active Résumo dans Réglages Système › Confidentialité et sécurité › Enregistrement de l'écran et de l'audio système, puis quitte et rouvre Résumo (macOS l'exige)."

    func start(fileURL: URL) async throws {
        self.fileURL = fileURL
        guard Self.hasPermission else {
            Self.requestPermission()
            throw ResumoError.systemAudio(Self.permissionHelp)
        }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw ResumoError.systemAudio(Self.permissionHelp)
        }
        guard let display = content.displays.first else { throw ResumoError.systemAudio("aucun écran trouvé.") }

        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        if recordScreen {
            // Vidéo lisible mais légère : 1920 px de large au plus, 10 images/s.
            let pixelWidth = Double(display.width) * 2
            let scale = min(1, 1920 / max(pixelWidth, 1))
            config.width = Int(pixelWidth * scale) / 2 * 2
            config.height = Int(Double(display.height) * 2 * scale) / 2 * 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
            config.showsCursor = true
            // Pas de micro ici (il contiendrait l'écho des haut-parleurs) : ta voix, sans
            // écho, est ajoutée à la vidéo après l'enregistrement.
        } else {
            // Pas de vidéo : image réduite au minimum, on n'en fait rien.
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        if recordScreen { addRecording(to: stream) }
        try await stream.startCapture()
        self.stream = stream
    }

    /// Ajoute l'enregistrement vidéo (fichier MP4 dans Vidéos › Résumo).
    private func addRecording(to stream: SCStream) {
        do {
            let folder = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Résumo", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "fr_FR")
            formatter.dateFormat = "yyyy-MM-dd 'à' HH'h'mm'm'ss"
            let url = folder.appendingPathComponent("Réunion du \(formatter.string(from: Date())).mp4")

            let configuration = SCRecordingOutputConfiguration()
            configuration.outputURL = url
            configuration.outputFileType = .mp4
            configuration.videoCodecType = .h264
            let output = SCRecordingOutput(configuration: configuration, delegate: self)
            try stream.addRecordingOutput(output)
            recording = output
            videoURL = url
        } catch {
            print("Résumo : vidéo de l'écran impossible : \(error)")
            videoURL = nil
        }
    }

    // MARK: SCRecordingOutputDelegate

    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        print("Résumo : enregistrement vidéo interrompu : \(error)")
        videoDone = true
    }

    func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        videoDone = true
    }

    /// Attend que le fichier vidéo soit refermé (15 s au plus).
    func waitForVideo() async {
        for _ in 0..<75 where !videoDone {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    func stop() async {
        try? await stream?.stopCapture()   // referme aussi la vidéo
        stream = nil
        recording = nil
        queue.sync {
            writer?.close()   // referme le fichier
            writer = nil
        }
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let pcm = sampleBuffer.pcmBuffer(),
              let mono = AudioFiles.monoFormat(sampleRate: pcm.format.sampleRate),
              let monoBuffer = try? converter.convert(pcm, to: mono) else { return }
        if isPaused { return }
        if writer == nil, let fileURL {
            writer = try? ResilientAudioWriter(url: fileURL, format: mono)
        }
        writer?.write(monoBuffer)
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
