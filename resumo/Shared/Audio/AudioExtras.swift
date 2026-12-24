import AVFoundation
import Foundation

// MARK: - Réduction du bruit avant transcription (#18)

/// Prépare une copie « nettoyée » de l'audio, utilisée seulement pour la transcription
/// (l'enregistrement d'origine n'est jamais modifié) :
/// - filtre passe-haut à 90 Hz (ronflement, clim, bruit de roulement) ;
/// - léger filtre passe-bas à 7,5 kHz (souffle) ;
/// - porte de bruit douce : les passages très faibles (bruit de fond entre les phrases) sont atténués ;
/// - normalisation du niveau (les voix lointaines remontent).
enum AudioCleaner {
    static func clean(_ url: URL) -> URL? {
        guard let input = try? AVAudioFile(forReading: url) else { return nil }
        let format = input.processingFormat
        guard format.channelCount >= 1, input.length > 0,
              let mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: format.sampleRate, channels: 1, interleaved: false)
        else { return nil }
        let out = url.deletingLastPathComponent().appendingPathComponent(url.deletingPathExtension().lastPathComponent + "-clean.caf")
        try? FileManager.default.removeItem(at: out)
        guard let writer = try? AVAudioFile(forWriting: out, settings: mono.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        else { return nil }

        // Premier passage : niveau de crête pour la normalisation.
        let chunk: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunk),
              let monoBuffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: chunk) else { return nil }
        var peak: Float = 0
        input.framePosition = 0
        while input.framePosition < input.length {
            guard (try? input.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0,
                  let data = buffer.floatChannelData?[0] else { break }
            for i in 0..<Int(buffer.frameLength) { peak = max(peak, abs(data[i])) }
        }
        let gain: Float = peak > 0.001 ? min(0.9 / peak, 8) : 1

        // Second passage : filtres + porte + gain.
        let rate = Float(format.sampleRate)
        var hp = Biquad.highPass(frequency: 90, sampleRate: rate)
        var lp = Biquad.lowPass(frequency: 7_500, sampleRate: rate)
        var envelope: Float = 0
        let attack: Float = 0.01, release: Float = 0.0005
        let gateThreshold: Float = 0.01
        input.framePosition = 0
        while input.framePosition < input.length {
            guard (try? input.read(into: buffer, frameCount: chunk)) != nil, buffer.frameLength > 0,
                  let src = buffer.floatChannelData?[0], let dst = monoBuffer.floatChannelData?[0] else { break }
            let n = Int(buffer.frameLength)
            for i in 0..<n {
                var x = lp.process(hp.process(src[i]))
                let level = abs(x)
                envelope += (level > envelope ? attack : release) * (level - envelope)
                // Atténuation douce (−12 dB max) sous le seuil, jamais de coupure brutale.
                let gate = envelope >= gateThreshold ? 1 : max(0.25, envelope / gateThreshold)
                x *= gate * gain
                dst[i] = max(-1, min(1, x))
            }
            monoBuffer.frameLength = AVAudioFrameCount(n)
            do { try writer.write(from: monoBuffer) } catch { return nil }
        }
        return out
    }
}

/// Filtre biquadratique (formules de l'« Audio EQ Cookbook » de R. Bristow-Johnson).
struct Biquad {
    var b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    static func highPass(frequency: Float, sampleRate: Float, q: Float = 0.707) -> Biquad {
        let w = 2 * Float.pi * frequency / sampleRate, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    static func lowPass(frequency: Float, sampleRate: Float, q: Float = 0.707) -> Biquad {
        let f = min(frequency, sampleRate * 0.45)
        let w = 2 * Float.pi * f / sampleRate, alpha = sin(w) / (2 * q), c = cos(w), a0 = 1 + alpha
        return Biquad(b0: (1 - c) / 2 / a0, b1: (1 - c) / a0, b2: (1 - c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }

    mutating func process(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

// MARK: - Audio de secours en cas de plantage (#2)

/// Copie de sécurité de l'audio pendant l'enregistrement : PCM 16 kHz brut, écrit au fil de l'eau.
/// Contrairement au fichier AAC (illisible s'il n'est pas refermé), un PCM brut reste exploitable
/// même si l'app plante ou si l'iPhone s'éteint. Supprimé quand l'enregistrement se termine normalement.
final class SafetyAudioWriter: @unchecked Sendable {
    static let sampleRate: Double = 16_000
    private let handle: FileHandle
    private let converter = BufferConverter()
    private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SafetyAudioWriter.sampleRate, channels: 1, interleaved: false)!
    private let lock = NSLock()

    init?(url: URL) {
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let h = try? FileHandle(forWritingTo: url) else { return nil }
        handle = h
    }

    /// Appelé sur le fil audio pour chaque tampon mono.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard let converted = try? converter.convert(buffer, to: format), let data = converted.floatChannelData?[0] else { return }
        let n = Int(converted.frameLength)
        var samples = [Int16](repeating: 0, count: n)
        for i in 0..<n { samples[i] = Int16(max(-1, min(1, data[i])) * 32_767) }
        lock.lock(); defer { lock.unlock() }
        samples.withUnsafeBytes { try? handle.write(contentsOf: Data($0)) }
    }

    func close() {
        lock.lock(); defer { lock.unlock() }
        try? handle.close()
    }

    /// Dossier persistant (pas le dossier temporaire, que le système peut vider).
    static var directory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("recording-safety", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Transforme un PCM brut en fichier WAV lisible (ajoute l'en-tête). Nil si trop court (< 2 s).
    static func wav(fromRaw raw: URL) -> URL? {
        guard let pcm = try? Data(contentsOf: raw), pcm.count > Int(sampleRate) * 2 * 2 else { return nil }
        var header = Data()
        func le32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { header.append(contentsOf: $0) } }
        func le16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { header.append(contentsOf: $0) } }
        let bytes = UInt32(pcm.count - pcm.count % 2)
        header.append(contentsOf: Array("RIFF".utf8)); le32(36 + bytes)
        header.append(contentsOf: Array("WAVE".utf8))
        header.append(contentsOf: Array("fmt ".utf8)); le32(16); le16(1); le16(1)
        le32(UInt32(sampleRate)); le32(UInt32(sampleRate) * 2); le16(2); le16(16)
        header.append(contentsOf: Array("data".utf8)); le32(bytes)
        let out = raw.deletingPathExtension().appendingPathExtension("wav")
        do { try (header + pcm.prefix(Int(bytes))).write(to: out, options: .atomic) } catch { return nil }
        return out
    }
}
