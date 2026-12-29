import AVFoundation
import Foundation

/// Une source audio (micro, ou son système sur Mac) qui écrit un fichier AAC et
/// transmet en direct des tampons mono pour la transcription.
protocol AudioSource: AnyObject {
    var speaker: String { get }
    var onBuffer: ((AVAudioPCMBuffer) -> Void)? { get set }
    /// Niveau sonore 0…1, environ 10 fois par seconde (thread audio).
    var onLevel: ((Float) -> Void)? { get set }
    /// En pause, le son n'est ni écrit ni transcrit.
    var isPaused: Bool { get set }
    func start(fileURL: URL) async throws
    func stop() async
}

enum AudioLevel {
    /// Niveau perçu (0…1) d'un tampon mono : RMS converti en décibels.
    static func of(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let n = Int(buffer.frameLength)
        var sum: Float = 0
        for i in 0..<n { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(n))
        let db = 20 * log10(max(rms, 0.000_01))
        return max(0, min(1, (db + 55) / 50))   // -55 dB → 0, -5 dB → 1
    }
}

enum AudioFiles {
    /// Format interne commun : mono, float 32 bits, à la fréquence de la source.
    static func monoFormat(sampleRate: Double) -> AVAudioFormat? {
        AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)
    }

    /// Fichier AAC mono 48 kb/s (≈ 21 Mo par heure) : bon compromis voix / taille iCloud.
    static func makeWriter(url: URL, format: AVAudioFormat) throws -> AVAudioFile {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48_000,
        ]
        return try AVAudioFile(forWriting: url, settings: settings,
                               commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }
}

/// Écriture de l'audio d'un enregistrement, qui ne perd jamais le son :
/// en AAC (petit fichier) quand l'encodeur l'accepte ; sinon (fréquence ou format refusé
/// par l'encodeur, constaté sur un MacBook Air M4) bascule sur un fichier PCM sans perte,
/// converti en AAC à la fin. Avant, l'erreur était ignorée et le fichier restait vide.
final class ResilientAudioWriter {
    let url: URL
    private var aac: AVAudioFile?
    private var pcm: AVAudioFile?
    private var pcmURL: URL { url.deletingPathExtension().appendingPathExtension("fallback.caf") }

    init(url: URL, format: AVAudioFormat) throws {
        self.url = url
        do {
            aac = try AudioFiles.makeWriter(url: url, format: format)
        } catch {
            print("Résumo : AAC refusé à l'ouverture (\(error)), enregistrement sans perte")
            try openPCM(format)
        }
    }

    private func openPCM(_ format: AVAudioFormat) throws {
        try? FileManager.default.removeItem(at: pcmURL)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        pcm = try AVAudioFile(forWriting: pcmURL, settings: settings,
                              commonFormat: format.commonFormat, interleaved: format.isInterleaved)
    }

    /// Appelé depuis le thread audio.
    func write(_ buffer: AVAudioPCMBuffer) {
        if let aac {
            do {
                try aac.write(from: buffer)
                return
            } catch {
                print("Résumo : l'encodeur AAC a refusé le son (\(error)), bascule sans perte")
                self.aac = nil
                try? FileManager.default.removeItem(at: url)
                try? openPCM(buffer.format)
            }
        }
        try? pcm?.write(from: buffer)
    }

    /// Referme le fichier (rapide). La conversion éventuelle se fait ensuite avec `finalize(url:)`.
    func close() {
        aac = nil   // libérer l'AVAudioFile le referme proprement
        pcm = nil
    }

    /// Si l'enregistrement de secours a servi pour `url`, le convertit en AAC à cette adresse.
    /// À appeler après l'arrêt de la capture (peut durer quelques secondes pour un long enregistrement).
    static func finalize(url: URL) async {
        let source = url.deletingPathExtension().appendingPathExtension("fallback.caf")
        guard FileManager.default.fileExists(atPath: source.path) else { return }
        try? FileManager.default.removeItem(at: url)
        if let session = AVAssetExportSession(asset: AVURLAsset(url: source), presetName: AVAssetExportPresetAppleM4A) {
            do {
                try await session.export(to: url, as: .m4a)
                try? FileManager.default.removeItem(at: source)
                return
            } catch {
                print("Résumo : conversion AAC impossible (\(error)), audio gardé sans compression")
            }
        }
        // Dernier recours : le son reste en PCM (plus lourd, mais lisible).
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.moveItem(at: source, to: url)
    }
}

/// Conversion de tampons audio (fréquence, nombre de canaux) avec AVAudioConverter.
/// Non thread-safe : une instance par flux audio.
final class BufferConverter {
    private var converter: AVAudioConverter?

    func convert(_ buffer: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        if buffer.format == format { return buffer }
        if converter == nil || converter?.inputFormat != buffer.format || converter?.outputFormat != format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.primeMethod = .none   // pas de silence ajouté entre deux tampons
            converter?.downmix = true        // stéréo → mono
        }
        guard let converter else { throw ResumoError.audioFormat }

        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw ResumoError.audioFormat
        }

        var error: NSError?
        var consumed = false
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if consumed {
                inputStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status == .error { throw error ?? ResumoError.audioFormat }
        return output
    }
}

enum Permissions {
    /// Demande l'accès au micro (iPhone et Mac).
    static func microphone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }
}
