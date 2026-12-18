import FluidAudio
import Foundation

/// « Qui parle quand » : séparation des voix sur l'appareil (bibliothèque FluidAudio,
/// modèle pyannote exécuté par le Neural Engine). Le modèle est téléchargé une fois,
/// puis tout fonctionne hors ligne ; l'audio ne quitte pas l'appareil.
actor SpeakerDiarizer {
    static let shared = SpeakerDiarizer()

    struct Turn: Sendable {
        let speaker: String
        let start: Double
        let end: Double
    }

    private var manager: OfflineDiarizerManager?

    /// Tours de parole d'un fichier audio (étiquettes internes, ex. « S1 »).
    func turns(in url: URL) async throws -> [Turn] {
        if manager == nil {
            let fresh = OfflineDiarizerManager(config: OfflineDiarizerConfig())
            try await fresh.prepareModels()
            manager = fresh
        }
        guard let manager else { return [] }
        let samples = try AudioConverter().resampleAudioFile(path: url.path)
        guard samples.count > 16_000 * 2 else { return [] }   // moins de 2 s : rien à séparer
        let result = try await manager.process(audio: samples)
        return result.segments.map {
            Turn(speaker: "\($0.speakerId)", start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
        }
    }
}

/// Donne une étiquette par voix à chaque phrase de la transcription, puis demande à
/// l'IA de proposer les vrais noms.
@MainActor
enum SpeakerIdentifier {
    /// - files: pistes audio (0 = micro, 1 = son du Mac), dans l'ordre d'enregistrement.
    static func identify(_ meeting: Meeting, files: [(speaker: String, url: URL)]) async {
        guard AppSettings.identifySpeakers, !files.isEmpty else { return }
        var segments = meeting.segments
        guard !segments.isEmpty else { return }

        // Piste d'origine de chaque phrase (mémorisée pour pouvoir refaire l'analyse).
        for i in segments.indices where segments[i].source == nil {
            segments[i].source = files.firstIndex { $0.speaker == segments[i].speaker } ?? 0
        }

        var labels: [String: String] = [:]   // « piste:voix » → étiquette affichée
        var next = 1
        var changed = false
        for (index, file) in files.enumerated() {
            let onTrack = segments.indices
                .filter { segments[$0].source == index }
                .sorted { segments[$0].start < segments[$1].start }
            guard !onTrack.isEmpty else { continue }
            let turns: [SpeakerDiarizer.Turn]
            do {
                turns = try await SpeakerDiarizer.shared.turns(in: file.url)
            } catch {
                print("Résumo : séparation des voix impossible : \(error)")
                continue
            }
            guard !turns.isEmpty else { continue }

            // Sur le micro du Mac, la voix qui parle le plus est celle de l'utilisateur.
            var total: [String: Double] = [:]
            for turn in turns { total[turn.speaker, default: 0] += turn.end - turn.start }
            let main = total.max { $0.value < $1.value }?.key
            let micOfMac = meeting.sourceDevice == "Mac" && index == 0

            for i in onTrack {
                guard let voice = bestVoice(for: segments[i], in: turns) else { continue }
                let key = "\(index):\(voice)"
                if labels[key] == nil {
                    if micOfMac && voice == main {
                        labels[key] = "Moi"
                    } else {
                        labels[key] = "Intervenant \(next)"
                        next += 1
                    }
                }
                segments[i].speaker = labels[key] ?? segments[i].speaker
                changed = true
            }
        }
        guard changed else { return }
        meeting.segments = segments
        meeting.aiSpeakerNames = []
        await suggestNames(meeting)
    }

    /// Voix qui recouvre le plus la phrase ; à défaut, la plus proche dans le temps.
    private static func bestVoice(for segment: TranscriptSegment, in turns: [SpeakerDiarizer.Turn]) -> String? {
        let start = segment.start
        let end = max(segment.end, segment.start + 0.5)
        var overlap: [String: Double] = [:]
        for turn in turns {
            let shared = min(end, turn.end) - max(start, turn.start)
            if shared > 0 { overlap[turn.speaker, default: 0] += shared }
        }
        if let best = overlap.max(by: { $0.value < $1.value })?.key { return best }
        let middle = (start + end) / 2
        return turns.min { abs(($0.start + $0.end) / 2 - middle) < abs(($1.start + $1.end) / 2 - middle) }?.speaker
    }

    /// L'IA propose un nom pour chaque « Intervenant n » quand la conversation le permet.
    static func suggestNames(_ meeting: Meeting) async {
        guard Summarizer.unavailableReason == nil else { return }
        let labels = meeting.speakers.filter { $0.hasPrefix("Intervenant") || $0 == "Participants" }
        guard !labels.isEmpty else { return }

        // Texte avec l'étiquette sur chaque réplique, limité pour tenir dans le modèle.
        var text = ""
        var previous = ""
        for segment in meeting.segments {
            let line = segment.speaker == previous ? segment.text : "\n\(segment.speaker) : \(segment.text)"
            previous = segment.speaker
            if text.count + line.count > 6_000 { break }
            text += line + " "
        }

        guard let guesses = try? await Summarizer.guessSpeakerNames(transcript: text, labels: labels,
                                                                    attendees: meeting.participantsDescription) else { return }
        var used = Set(meeting.speakers.map { $0.lowercased() })
        for label in labels {
            let name = (guesses[label] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, name.count <= 40, !used.contains(name.lowercased()),
                  !name.lowercased().hasPrefix("intervenant") else { continue }
            meeting.renameSpeaker(label, to: name, byAI: true)
            used.insert(name.lowercased())
        }
    }
}
