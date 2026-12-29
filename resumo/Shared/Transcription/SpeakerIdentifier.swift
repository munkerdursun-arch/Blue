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

    /// Un gestionnaire par réglage du nombre de voix (les modèles sont partagés en cache disque).
    private var managers: [String: OfflineDiarizerManager] = [:]

    /// Tours de parole d'un fichier audio (étiquettes internes, ex. « S1 »).
    /// - minSpeakers / maxSpeakers : nombre de voix attendu, quand on connaît les participants.
    ///   Sans cela, deux voix proches enregistrées par le même micro sont souvent fusionnées.
    func turns(in url: URL, minSpeakers: Int? = nil, maxSpeakers: Int? = nil) async throws -> (turns: [Turn], embeddings: [String: [Float]]) {
        let key = "\(minSpeakers ?? 0)-\(maxSpeakers ?? 0)"
        let manager: OfflineDiarizerManager
        if let cached = managers[key] {
            manager = cached
        } else {
            var clustering = OfflineDiarizerConfig.Clustering.community
            clustering.minSpeakers = minSpeakers
            clustering.maxSpeakers = maxSpeakers
            let fresh = OfflineDiarizerManager(config: OfflineDiarizerConfig(clustering: clustering))
            try await fresh.prepareModels()
            managers[key] = fresh
            manager = fresh
        }
        let samples = try AudioConverter().resampleAudioFile(path: url.path)
        guard samples.count > 16_000 * 2 else { return ([], [:]) }   // moins de 2 s : rien à séparer
        let result = try await manager.process(audio: samples)
        let turns = result.segments.map {
            Turn(speaker: "\($0.speakerId)", start: Double($0.startTimeSeconds), end: Double($0.endTimeSeconds))
        }
        // Empreinte de chaque voix : moyenne des vecteurs de ses passages, pondérée par la durée.
        var sums: [String: [Float]] = [:], weights: [String: Float] = [:]
        for segment in result.segments where !segment.embedding.isEmpty {
            let id = "\(segment.speakerId)", w = max(segment.durationSeconds, 0.1)
            if var sum = sums[id], sum.count == segment.embedding.count {
                for i in sum.indices { sum[i] += segment.embedding[i] * w }
                sums[id] = sum
            } else {
                sums[id] = segment.embedding.map { $0 * w }
            }
            weights[id, default: 0] += w
        }
        var embeddings: [String: [Float]] = [:]
        for (id, sum) in sums { embeddings[id] = sum.map { $0 / (weights[id] ?? 1) } }
        if embeddings.isEmpty, let database = result.speakerDatabase { embeddings = database }
        return (turns, embeddings)
    }
}

/// Donne une étiquette par voix à chaque morceau de la transcription, puis propose les
/// vrais noms, choisis uniquement parmi les participants saisis.
@MainActor
enum SpeakerIdentifier {
    /// - files: pistes audio (0 = micro, 1 = son du Mac), dans l'ordre d'enregistrement.
    /// Dernière raison d'échec de la séparation des voix (affichée quand on la relance à la main).
    static var lastProblem: String?

    static func identify(_ meeting: Meeting, files: [(speaker: String, url: URL)]) async {
        lastProblem = nil
        guard AppSettings.identifySpeakers else {
            lastProblem = "La reconnaissance des voix est désactivée dans Réglages."
            return
        }
        guard !files.isEmpty else {
            lastProblem = "Pas d'audio sur cet appareil pour cette note."
            return
        }
        var segments = meeting.segments
        guard !segments.isEmpty else { return }

        // Piste d'origine de chaque morceau (mémorisée pour pouvoir refaire l'analyse).
        for i in segments.indices where segments[i].source == nil {
            segments[i].source = files.firstIndex { $0.speaker == segments[i].speaker } ?? 0
        }

        // Nombre de voix attendu d'après les participants saisis.
        let others = otherParticipants(of: meeting)
        let onMac = meeting.sourceDevice == "Mac"
        let hasRemoteTrack = files.count > 1

        var labels: [String: String] = [:]   // « piste:voix » → étiquette affichée
        var labelPrints: [String: [Float]] = [:]   // étiquette → empreinte vocale
        var next = 1
        var changed = false
        for (index, file) in files.enumerated() {
            let onTrack = segments.indices
                .filter { segments[$0].source == index }
                .sorted { segments[$0].start < segments[$1].start }
            guard !onTrack.isEmpty else { continue }

            // Micro seul (tout le monde dans la pièce) : moi + les autres participants.
            // Avec le son du Mac, les personnes à distance sont sur l'autre piste : on borne seulement.
            var minVoices: Int?, maxVoices: Int?
            if !others.isEmpty {
                let everyone = others.count + (onMac ? 1 : 0)
                if index == 0 && !hasRemoteTrack {
                    minVoices = 2
                    maxVoices = max(everyone, 2)
                } else {
                    maxVoices = max(everyone, 1)
                }
            }

            let turns: [SpeakerDiarizer.Turn]
            let embeddings: [String: [Float]]
            do {
                (turns, embeddings) = try await SpeakerDiarizer.shared.turns(in: file.url, minSpeakers: minVoices, maxSpeakers: maxVoices)
            } catch {
                print("Résumo : séparation des voix impossible : \(error)")
                lastProblem = "Séparation des voix impossible : \(error.localizedDescription). À la première utilisation, l'appareil doit être connecté à Internet pour télécharger le modèle de voix."
                continue
            }
            guard !turns.isEmpty else { continue }

            // Sur le micro du Mac, la voix qui parle le plus est celle de l'utilisateur.
            var total: [String: Double] = [:]
            for turn in turns { total[turn.speaker, default: 0] += turn.end - turn.start }
            let main = total.max { $0.value < $1.value }?.key
            let micOfMac = onMac && index == 0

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
                if let label = labels[key], let print = embeddings[voice] { labelPrints[label] = print }
                changed = true
            }
        }
        guard changed else { return }
        meeting.segments = TranscriptSegment.merged(segments)
        meeting.voiceprints = labelPrints
        meeting.aiSpeakerNames = []
        recognizeKnownVoices(meeting)
        await suggestNames(meeting)
    }

    /// Voix déjà connues (empreintes mémorisées) : « Intervenant 2 » devient directement « Mélissa ».
    /// Ce nom est fiable (appris à partir d'une correction de l'utilisateur) : il n'est pas marqué « IA ».
    static func recognizeKnownVoices(_ meeting: Meeting) {
        var used = Set(meeting.speakers.filter { !$0.hasPrefix("Intervenant") })
        // Les meilleures correspondances d'abord, pour ne pas donner le même nom deux fois.
        let candidates = meeting.voiceprints
            .filter { $0.key.hasPrefix("Intervenant") }
            .compactMap { label, print in VoiceprintStore.match(print).map { (label, $0.name, $0.score) } }
            .sorted { $0.2 > $1.2 }
        for (label, name, _) in candidates where !used.contains(name) {
            meeting.renameSpeaker(label, to: name, byAI: false, learnVoice: false)
            used.insert(name)
        }
    }

    /// Participants saisis, sans l'utilisateur lui-même.
    static func otherParticipants(of meeting: Meeting) -> [Participant] {
        let me = normalized(AppSettings.myName)
        return meeting.participants.filter { p in
            let n = normalized(p.name)
            return !n.isEmpty && n != "moi" && (me.isEmpty || (n != me && firstWord(n) != firstWord(me)))
        }
    }

    /// Voix qui recouvre le plus le morceau ; à défaut, la plus proche dans le temps.
    private static func bestVoice(for segment: TranscriptSegment, in turns: [SpeakerDiarizer.Turn]) -> String? {
        let start = segment.start
        let end = max(segment.end, segment.start + 0.3)
        var overlap: [String: Double] = [:]
        for turn in turns {
            let shared = min(end, turn.end) - max(start, turn.start)
            if shared > 0 { overlap[turn.speaker, default: 0] += shared }
        }
        if let best = overlap.max(by: { $0.value < $1.value })?.key { return best }
        let middle = (start + end) / 2
        return turns.min { abs(($0.start + $0.end) / 2 - middle) < abs(($1.start + $1.end) / 2 - middle) }?.speaker
    }

    /// Nom de chaque « Intervenant n », choisi parmi les participants saisis.
    /// Un seul participant et une seule voix inconnue : attribution directe, sans IA.
    static func suggestNames(_ meeting: Meeting) async {
        let labels = meeting.speakers.filter { $0.hasPrefix("Intervenant") || $0 == "Participants" }
        guard !labels.isEmpty else { return }
        let taken = Set(meeting.speakers.map(normalized))
        let candidates = otherParticipants(of: meeting).filter { !taken.contains(normalized($0.name)) }

        if labels.count == 1, candidates.count == 1 {
            meeting.renameSpeaker(labels[0], to: candidates[0].name, byAI: true)
            return
        }
        guard Summarizer.unavailableReason == nil else { return }

        // Texte avec l'étiquette sur chaque réplique (plus long avec l'IA locale).
        let limit = Summarizer.usesLocal ? 40_000 : 6_000
        var text = ""
        var previous = ""
        for segment in meeting.segments {
            let line = segment.speaker == previous ? segment.text : "\n\(segment.speaker) : \(segment.text)"
            previous = segment.speaker
            if text.count + line.count > limit { break }
            text += line + " "
        }

        guard let guesses = try? await Summarizer.guessSpeakerNames(
            transcript: text, labels: labels, attendees: meeting.participantsDescription,
            candidates: candidates.map(\.name)) else { return }
        var used = taken
        for label in labels {
            let raw = (guesses[label] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            // Avec des participants saisis, seul un de leurs noms est accepté (fini les « Anne »).
            let name: String
            if candidates.isEmpty {
                guard raw.count <= 40, !normalized(raw).hasPrefix("intervenant") else { continue }
                name = raw
            } else if let match = candidates.first(where: { matches(raw, $0.name) }) {
                name = match.name
            } else {
                continue
            }
            guard !used.contains(normalized(name)) else { continue }
            meeting.renameSpeaker(label, to: name, byAI: true)
            used.insert(normalized(name))
        }
    }

    // MARK: - Comparaison de noms (sans accents ni majuscules)

    static func normalized(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func firstWord(_ s: String) -> String {
        String(s.split(separator: " ").first ?? "")
    }

    private static func matches(_ guess: String, _ name: String) -> Bool {
        let g = normalized(guess), n = normalized(name)
        return g == n || firstWord(g) == firstWord(n)
    }
}
