import Foundation
import SwiftData

// MARK: - Personnes (#13)

/// Fiche d'une personne, calculée à partir de toutes les notes où elle apparaît.
struct PersonProfile {
    let name: String
    var meetings: [Meeting] = []
    var openTasks: [(task: ActionItem, note: Meeting)] = []
    var doneTasks = 0
    var talkSeconds: Double = 0
    var lastSeen: Date?
    var projects: [String] = []
}

@MainActor
enum PeopleIndex {
    /// Noms des personnes connues (participants, intervenants nommés, responsables de tâches), sans « Moi ».
    static func names(in notes: [Meeting]) -> [String] {
        var count: [String: Int] = [:]
        for note in notes {
            let people = Set(note.attendeeNames + note.speakers.filter(isPerson) + note.actionItems.map(\.owner).filter(isPerson))
            for p in people { count[p, default: 0] += 1 }
        }
        return count.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
    }

    static func isPerson(_ s: String) -> Bool {
        let n = SpeakerIdentifier.normalized(s)
        return !n.isEmpty && n != "moi" && !n.hasPrefix("intervenant") && n != "participants"
            && n != SpeakerIdentifier.normalized(AppSettings.myName)
    }

    static func matches(_ a: String, _ b: String) -> Bool {
        let x = SpeakerIdentifier.normalized(a), y = SpeakerIdentifier.normalized(b)
        guard !x.isEmpty, !y.isEmpty else { return false }
        return x == y || x.split(separator: " ").first == y.split(separator: " ").first
    }

    static func profile(_ name: String, in notes: [Meeting]) -> PersonProfile {
        var p = PersonProfile(name: name)
        var projects: [String: Int] = [:]
        for note in notes {
            let present = note.attendeeNames.contains { matches($0, name) } || note.speakers.contains { matches($0, name) }
            let owns = note.actionItems.filter { matches($0.owner, name) }
            guard present || !owns.isEmpty else { continue }
            p.meetings.append(note)
            for item in owns {
                if item.done { p.doneTasks += 1 } else { p.openTasks.append((item, note)) }
            }
            for segment in note.segments where matches(segment.speaker, name) {
                p.talkSeconds += max(0, segment.end - segment.start)
            }
            if !note.project.isEmpty { projects[note.project, default: 0] += 1 }
            if p.lastSeen == nil || note.createdAt > p.lastSeen! { p.lastSeen = note.createdAt }
        }
        p.meetings.sort { $0.createdAt > $1.createdAt }
        p.projects = projects.sorted { $0.value > $1.value }.map(\.key)
        return p
    }
}

// MARK: - Projets (#14)

@MainActor
enum ProjectIndex {
    static func all(in notes: [Meeting]) -> [(name: String, count: Int, last: Date)] {
        var map: [String: (Int, Date)] = [:]
        for note in notes where !note.project.isEmpty {
            let current = map[note.project] ?? (0, .distantPast)
            map[note.project] = (current.0 + 1, max(current.1, note.createdAt))
        }
        return map.map { ($0.key, $0.value.0, $0.value.1) }.sorted { $0.last > $1.last }
    }

    /// Demande à l'IA le projet principal d'une note, en réutilisant si possible un nom déjà connu.
    static func detect(for meeting: Meeting, known: [String]) async {
        guard meeting.project.isEmpty, !meeting.summary.isEmpty else { return }
        let system = """
            Tu identifies le projet principal dont parle une note (produit, client, chantier, dossier).
            Projets déjà connus : \(known.isEmpty ? "aucun" : known.joined(separator: ", ")).
            Si la note porte sur l'un d'eux, réponds avec son nom EXACT. Sinon, réponds avec un nom court (1 à 3 mots)
            s'il s'agit clairement d'un projet identifiable. Si aucun projet précis (conversation générale, idée isolée), réponds AUCUN.
            \(Summarizer.vocabularyHint)
            Réponds uniquement par le nom, sans phrase ni ponctuation.
            """
        let user = "Titre : \(meeting.title)\nRésumé : \(meeting.summary)\nPoints clés : \(meeting.keyPoints.joined(separator: " ; "))"
        guard let raw = try? await Summarizer.quick(system: system, user: user, temperature: 0) else { return }
        let name = raw.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"'«».:"))
        guard !name.isEmpty, name.count <= 40, name.uppercased() != "AUCUN", !name.contains("\n") else { return }
        meeting.project = known.first { $0.localizedCaseInsensitiveCompare(name) == .orderedSame } ?? name
    }
}

// MARK: - Sources des points clés (#9)

@MainActor
enum KeyPointSources {
    /// Pour chaque point clé, le moment de la transcription qui lui ressemble le plus (sens, sinon mots communs).
    static func compute(for meeting: Meeting) {
        let segments = meeting.segments
        guard !segments.isEmpty else { meeting.keyPointTimes = []; return }
        // Fenêtres de 2 morceaux consécutifs : une idée tient souvent sur deux phrases.
        let windows: [(start: Double, text: String)] = segments.indices.map { i in
            let text = segments[i].text + (i + 1 < segments.count ? " " + segments[i + 1].text : "")
            return (segments[i].start, text)
        }
        let lang = SemanticSearch.language(of: meeting.summary.isEmpty ? meeting.transcriptText : meeting.summary)
        let vectors = windows.map { SemanticSearch.vector(String($0.text.prefix(500)), language: lang) }
        meeting.keyPointTimes = meeting.keyPoints.map { point in
            var best = (time: -1.0, score: 0.0)
            let pv = SemanticSearch.vector(point, language: lang)
            let pw = words(point)
            for (i, w) in windows.enumerated() {
                var score = 0.0
                if let pv, let v = vectors[i] { score = SemanticSearch.cosine(pv, v) }
                // Mots en commun (noms propres, chiffres) : renforce le score.
                let common = Double(pw.intersection(words(w.text)).count) / Double(max(pw.count, 1))
                score = score * 0.7 + common * 0.6
                if score > best.score { best = (w.start, score) }
            }
            return best.score >= 0.35 ? best.time : -1
        }
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 4 || $0.allSatisfy(\.isNumber) && !$0.isEmpty })
    }
}

// MARK: - Engagements et brief (#11, #12)

@MainActor
enum Commitments {
    /// Tâches encore ouvertes, issues de notes ANTÉRIEURES, dont le responsable est l'une de ces personnes.
    static func open(for people: [String], before date: Date = .distantFuture, in notes: [Meeting], excluding id: UUID? = nil)
        -> [(task: ActionItem, note: Meeting)] {
        let names = people.filter(PeopleIndex.isPerson)
        guard !names.isEmpty else { return [] }
        var out: [(ActionItem, Meeting)] = []
        for note in notes where note.id != id && note.createdAt < date {
            for item in note.actionItems where !item.done && names.contains(where: { PeopleIndex.matches($0, item.owner) }) {
                out.append((item, note))
            }
        }
        return out.sorted { $0.1.createdAt > $1.1.createdAt }
    }

    /// Notes précédentes avec au moins une de ces personnes.
    static func previousMeetings(with people: [String], in notes: [Meeting], limit: Int = 4, excluding id: UUID? = nil) -> [Meeting] {
        let names = people.filter(PeopleIndex.isPerson)
        guard !names.isEmpty else { return [] }
        return notes.filter { n in
            n.id != id && n.attendeeNames.contains { a in names.contains { PeopleIndex.matches($0, a) } }
                || n.id != id && n.speakers.contains { a in names.contains { PeopleIndex.matches($0, a) } }
        }
        .sorted { $0.createdAt > $1.createdAt }
        .prefix(limit).map { $0 }
    }

    /// Brief avant une réunion : ce qui s'est dit la dernière fois et ce qui reste à faire.
    static func brief(title: String, people: [String], notes: [Meeting]) async throws -> String {
        let previous = previousMeetings(with: people, in: notes)
        let open = open(for: people + ["Moi"], in: notes).prefix(12)
        guard !previous.isEmpty || !open.isEmpty else {
            return "Aucune réunion précédente avec ces personnes dans Résumo."
        }
        var material = "Réunion à venir : \(title)\nParticipants : \(people.joined(separator: ", "))\n\n"
        for note in previous {
            material += "— « \(note.title) » du \(note.createdAt.formatted(date: .abbreviated, time: .omitted))\n\(note.summary)\n"
            if !note.keyPoints.isEmpty { material += "Points : \(note.keyPoints.joined(separator: " ; "))\n" }
            material += "\n"
        }
        if !open.isEmpty {
            material += "Tâches encore ouvertes :\n" + open.map { "- \($0.task.task)\($0.task.owner.isEmpty ? "" : " (\($0.task.owner))")" }.joined(separator: "\n")
        }
        return try await Summarizer.compose(
            instruction: """
                Prépare un brief court pour la réunion à venir, avec ces sections : « La dernière fois » (2 à 4 puces),
                « Engagements à vérifier » (les tâches ouvertes, avec la personne), « Questions à poser » (2 à 3 puces).
                Reste très concis : il doit se lire en 30 secondes.
                """,
            material: material, language: AppSettings.summaryLanguage)
    }
}
