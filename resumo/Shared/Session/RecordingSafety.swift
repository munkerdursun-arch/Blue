import Foundation
import SwiftData
import Vision
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Sauvegarde de secours pendant un enregistrement : si l'app est fermée de force, plante ou si
/// l'appareil s'éteint, le texte déjà reconnu est récupéré au prochain lancement.
enum RecoveryStore {
    struct Snapshot: Codable {
        var title: String
        var start: Date
        var language: String
        var segments: [TranscriptSegment]
        var notes: [TimedNote]
        var savedAt: Date
        /// Copies de secours de l'audio (PCM brut) : intervenant + chemin.
        var audioSpeakers: [String]? = nil
        var audioPaths: [String]? = nil
    }

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("recording-recovery.json")
    }

    static func save(title: String, start: Date, language: MeetingLanguage, segments: [TranscriptSegment], notes: [TimedNote],
                     audio: [(speaker: String, path: String)] = []) {
        let snap = Snapshot(title: title, start: start, language: language.rawValue, segments: segments, notes: notes, savedAt: Date(),
                            audioSpeakers: audio.map(\.speaker), audioPaths: audio.map(\.path))
        if let data = try? JSONEncoder().encode(snap) { try? data.write(to: url, options: .atomic) }
    }

    static func clear() { try? FileManager.default.removeItem(at: url) }

    /// Au lancement : recrée une note à partir de la sauvegarde de secours, s'il y en a une.
    @MainActor
    static func recover(context: ModelContext) {
        guard !RecordingController.shared.isBusy,
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        clear()
        // Audio de secours : converti en WAV lisible (au moins 2 s).
        var audioFiles: [(speaker: String, url: URL)] = []
        for (i, path) in (snap.audioPaths ?? []).enumerated() {
            let raw = URL(fileURLWithPath: path)
            if let wav = SafetyAudioWriter.wav(fromRaw: raw) {
                audioFiles.append((snap.audioSpeakers?[safe: i] ?? "Intervenant", wav))
            }
            try? FileManager.default.removeItem(at: raw)
        }
        guard !snap.segments.isEmpty || !snap.notes.isEmpty || !audioFiles.isEmpty else { return }
        let meeting = Meeting(title: (snap.title.isEmpty ? RecordingController.defaultTitle(for: snap.start) : snap.title) + " (récupérée)",
                              language: MeetingLanguage(rawValue: snap.language) ?? .french)
        meeting.createdAt = snap.start
        meeting.duration = snap.savedAt.timeIntervalSince(snap.start)
        meeting.segments = TranscriptSegment.merged(snap.segments)
        meeting.timedNotes = snap.notes
        if !audioFiles.isEmpty {
            // L'audio a pu être sauvé : on retranscrit tout, comme un enregistrement normal.
            meeting.micAudio = try? Data(contentsOf: audioFiles[0].url)
            if audioFiles.count > 1 { meeting.systemAudio = try? Data(contentsOf: audioFiles[1].url) }
            meeting.errorMessage = "Enregistrement interrompu : l'audio et le texte ont été récupérés."
            context.insert(meeting)
            try? context.save()
            Task {
                await MeetingProcessor.process(meeting, files: audioFiles, liveSegments: nil, context: context) { _ in }
                for file in audioFiles { try? FileManager.default.removeItem(at: file.url) }
            }
            return
        }
        meeting.errorMessage = "Enregistrement interrompu : le texte reconnu jusqu'à \(snap.savedAt.formatted(date: .omitted, time: .shortened)) a été récupéré (sans l'audio)."
        meeting.status = .ready
        context.insert(meeting)
        try? context.save()
        Task { try? await MeetingProcessor.summarize(meeting); try? context.save() }
    }
}

#if os(iOS)
/// Batterie presque vide (≤ 5 % et pas en charge) : on arrête proprement plutôt que de tout perdre.
@MainActor
enum BatteryGuard {
    static var isCritical: Bool {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let level = UIDevice.current.batteryLevel
        let state = UIDevice.current.batteryState
        return level >= 0 && level <= 0.05 && state == .unplugged
    }
}
#endif

/// Photos : compression et lecture du texte (Vision, sur l'appareil).
enum ImageText {
    /// JPEG d'au plus ~1600 px de large.
    static func compressed(_ data: Data) -> Data? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return resized.jpegData(compressionQuality: 0.75)
        #else
        guard let image = NSImage(data: data), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let scale = min(1, 1600 / CGFloat(max(cg.width, cg.height)))
        let rep = NSBitmapImageRep(cgImage: cg)
        rep.size = NSSize(width: CGFloat(cg.width) * scale, height: CGFloat(cg.height) * scale)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
        #endif
    }

    /// Texte lu sur l'image (français, anglais, turc), lignes jointes.
    static func recognize(_ data: Data) async -> String {
        await Task.detached(priority: .userInitiated) {
            // Exécution synchrone puis lecture des résultats : pas de double reprise possible.
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["fr-FR", "en-US", "tr-TR"]
            request.usesLanguageCorrection = true
            guard (try? VNImageRequestHandler(data: data).perform([request])) != nil else { return "" }
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
