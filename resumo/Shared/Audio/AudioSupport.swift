import AVFoundation
import Foundation

/// Une source audio (micro, ou son système sur Mac) qui écrit un fichier AAC et
/// transmet en direct des tampons mono pour la transcription.
protocol AudioSource: AnyObject {
    var speaker: String { get }
    var onBuffer: ((AVAudioPCMBuffer) -> Void)? { get set }
    func start(fileURL: URL) async throws
    func stop() async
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
