import AVFoundation
import Foundation

/// Diagnostic de l'audio d'une note : dit si le fichier existe, est lisible, et s'il contient du son.
/// Sert à comprendre à distance pourquoi la lecture ou la reconnaissance des voix ne marche pas.
enum AudioDiagnostic {
    static func report(for meeting: Meeting) async -> String {
        var lines: [String] = []
        lines.append("Note enregistrée sur : \(meeting.sourceDevice) · durée notée : \(Int(meeting.duration)) s")
        #if os(macOS)
        let mic: String
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: mic = "autorisé"
        case .denied: mic = "REFUSÉ"
        case .restricted: mic = "restreint"
        case .notDetermined: mic = "jamais demandé"
        @unknown default: mic = "inconnu"
        }
        lines.append("Micro pour Résumo sur ce Mac : \(mic)")
        #endif
        let tracks: [(String, Data?)] = [("Micro", meeting.micAudio), ("Son du Mac", meeting.systemAudio)]
        for (name, data) in tracks {
            guard let data else { lines.append("\(name) : aucun fichier"); continue }
            lines.append("\(name) : " + (await describe(data)))
        }
        return lines.joined(separator: "\n")
    }

    private static func describe(_ data: Data) async -> String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("diag-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: url) }
        guard (try? data.write(to: url)) != nil else { return "\(size), impossible à écrire sur le disque" }
        let asset = AVURLAsset(url: url)
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        let trackCount = (try? await asset.loadTracks(withMediaType: .audio).count) ?? 0
        guard trackCount > 0 else { return "\(size), ILLISIBLE (aucune piste audio)" }
        // Niveau sonore maximal et moyen (sur 10 minutes au plus).
        return await Task.detached(priority: .userInitiated) { () -> String in
            guard let file = try? AVAudioFile(forReading: url) else { return "\(size), \(Int(duration)) s, ILLISIBLE pour l'analyse" }
            let format = file.processingFormat
            let maxFrames = AVAudioFramePosition(format.sampleRate * 600)
            var peak: Float = 0, sumSquares: Double = 0, count = 0
            while file.framePosition < min(file.length, maxFrames) {
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768),
                      (try? file.read(into: buffer)) != nil, buffer.frameLength > 0,
                      let channel = buffer.floatChannelData?[0] else { break }
                for i in 0..<Int(buffer.frameLength) {
                    let v = abs(channel[i])
                    peak = max(peak, v)
                    sumSquares += Double(v * v)
                }
                count += Int(buffer.frameLength)
            }
            let peakDB = peak > 0 ? 20 * log10(peak) : -120
            let rms = count > 0 ? sqrt(sumSquares / Double(count)) : 0
            let rmsDB = rms > 0 ? 20 * log10(rms) : -120
            let verdict = peakDB < -50 ? "SILENCIEUX (le micro n'a rien capté)" : peakDB < -30 ? "très faible" : "son présent"
            return String(format: "%@, %d s, %.0f Hz, %d canal(aux), crête %.0f dB, moyenne %.0f dB → %@",
                          size, Int(duration), format.sampleRate, Int(format.channelCount), peakDB, rmsDB, verdict)
        }.value
    }
}
