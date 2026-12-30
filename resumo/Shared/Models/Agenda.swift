import Foundation
import SwiftData

// MARK: - Ordre du jour

/// Un point de l'ordre du jour d'une réunion.
/// Le décodage tolère les champs absents : on peut en ajouter sans casser les anciennes notes.
struct AgendaItem: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var title: String
    /// Durée prévue en minutes (0 = non précisée).
    var minutes: Int = 0
    /// Préparation proposée par l'IA (rappels, questions à poser).
    var prep: String = ""
    /// Début et fin du point dans l'enregistrement, en secondes (repères « Point suivant »).
    var start: Double? = nil
    var end: Double? = nil
    /// Après la réunion : compte rendu de ce point et niveau de traitement.
    var report: String = ""
    var coverage: AgendaCoverage = .unknown
    /// Point repris d'une réunion précédente où il n'avait pas été traité.
    var carried = false

    init(title: String, minutes: Int = 0, carried: Bool = false) {
        self.title = title
        self.minutes = minutes
        self.carried = carried
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes) ?? 0
        prep = try c.decodeIfPresent(String.self, forKey: .prep) ?? ""
        start = try c.decodeIfPresent(Double.self, forKey: .start)
        end = try c.decodeIfPresent(Double.self, forKey: .end)
        report = try c.decodeIfPresent(String.self, forKey: .report) ?? ""
        coverage = (try? c.decodeIfPresent(AgendaCoverage.self, forKey: .coverage)) ?? .unknown
        carried = try c.decodeIfPresent(Bool.self, forKey: .carried) ?? false
    }

    /// Temps réellement passé sur ce point (secondes), si les repères existent.
    var spent: Double? {
        guard let start, let end, end > start else { return nil }
        return end - start
    }

    /// Copie vierge (pour un modèle ou un report) : sans repères ni compte rendu.
    func fresh(carried: Bool = false) -> AgendaItem {
        AgendaItem(title: title, minutes: minutes, carried: carried)
    }
}

enum AgendaCoverage: String, Codable, Sendable {
    case unknown, covered, partial, missed

    var label: String {
        switch self {
        case .unknown: return ""
        case .covered: return "Traité"
        case .partial: return "En partie"
        case .missed: return "Non traité"
        }
    }

    /// Point à reprendre lors d'une prochaine réunion.
    var needsFollowUp: Bool { self == .partial || self == .missed }
}

struct Agenda: Codable, Hashable, Sendable {
    var items: [AgendaItem] = []
    /// Nom du modèle récurrent dont vient cet ordre du jour (ex. « Point hebdo »).
    var series: String = ""

    init(items: [AgendaItem] = [], series: String = "") {
        self.items = items
        self.series = series
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([AgendaItem].self, forKey: .items) ?? []
        series = try c.decodeIfPresent(String.self, forKey: .series) ?? ""
    }

    var isEmpty: Bool { items.isEmpty }
    var plannedMinutes: Int { items.reduce(0) { $0 + $1.minutes } }
    var hasMarkers: Bool { items.contains { $0.start != nil } }
    var followUps: [AgendaItem] { items.filter { $0.coverage.needsFollowUp } }

    var json: String { isEmpty ? "" : JSONCoding.encode(self) }

    static func from(json: String) -> Agenda {
        guard !json.isEmpty else { return Agenda() }
        return JSONCoding.decode(json) ?? Agenda()
    }

    /// Texte lisible (numéroté), pour l'IA et le partage.
    var numberedText: String {
        items.enumerated().map { i, item in
            "\(i + 1). \(item.title)\(item.minutes > 0 ? " (\(item.minutes) min)" : "")"
        }.joined(separator: "\n")
    }
}

extension Meeting {
    var agenda: Agenda {
        get { Agenda.from(json: agendaJSON) }
        set { agendaJSON = newValue.json }
    }
}

// MARK: - Réunion préparée / modèle d'ordre du jour

/// Réunion préparée à l'avance (ordre du jour, participants, préparation), ou modèle
/// d'ordre du jour réutilisable (`isTemplate`). Synchronisée par iCloud : on peut préparer
/// sur le Mac et enregistrer sur l'iPhone.
@Model
final class PreparedMeeting {
    var id: UUID = UUID()
    var title: String = ""
    /// Réunion du calendrier liée (vide si aucune).
    var calendarEventID: String = ""
    var scheduledAt: Date?
    var agendaJSON: String = ""
    var participantsJSON: String = "[]"
    var isTemplate: Bool = false
    var createdAt: Date = Date()
    /// Renseigné quand l'enregistrement a commencé avec cette préparation.
    var usedAt: Date?

    init(title: String, agenda: Agenda = Agenda(), isTemplate: Bool = false) {
        self.title = title
        self.agendaJSON = agenda.json
        self.isTemplate = isTemplate
    }

    var agenda: Agenda {
        get { Agenda.from(json: agendaJSON) }
        set { agendaJSON = newValue.json }
    }

    var participants: [Participant] {
        get { JSONCoding.decode(participantsJSON) ?? [] }
        set { participantsJSON = JSONCoding.encode(newValue) }
    }
}

// MARK: - Lecture d'un ordre du jour écrit

/// Transforme un texte libre (copié d'un e-mail, d'un document, lu sur une photo)
/// en points d'ordre du jour, sans IA : puces, numéros et durées sont reconnus.
enum AgendaParser {
    static func parse(_ text: String) -> [AgendaItem] {
        var items: [AgendaItem] = []
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.count >= 2 else { continue }
            let lower = line.lowercased()
            if ["ordre du jour", "agenda", "gündem", "points à aborder"].contains(where: { lower.hasPrefix($0) })
                && line.count < 30 { continue }

            // Plage horaire « 9h00 - 9h15 » ou « 09:00–09:20 » : la durée en est tirée.
            var minutes = 0
            if let range = firstMatch(#"(\d{1,2})\s*[h:]\s*(\d{2})?\s*[-–à]\s*(\d{1,2})\s*[h:]\s*(\d{2})?"#, in: line) {
                let h1 = Int(range.groups[0]) ?? 0, m1 = Int(range.groups[1]) ?? 0
                let h2 = Int(range.groups[2]) ?? 0, m2 = Int(range.groups[3]) ?? 0
                let diff = (h2 * 60 + m2) - (h1 * 60 + m1)
                if diff > 0 && diff < 600 { minutes = diff }
                line = line.replacingCharacters(in: range.range, with: " ")
            }
            // Durée « (15 min) », « - 10 mn », « 20' », « 1 h 30 ».
            if minutes == 0, let match = firstMatch(#"\(?\s*(\d{1,3})\s*(?:min(?:utes?)?|mn|dk|')\s*\)?"#, in: line) {
                minutes = Int(match.groups[0]) ?? 0
                line = line.replacingCharacters(in: match.range, with: " ")
            } else if minutes == 0, let match = firstMatch(#"\(?\s*(\d)\s*h\s*(\d{2})?\s*\)?(?=\s|$|\))"#, in: line) {
                minutes = (Int(match.groups[0]) ?? 0) * 60 + (Int(match.groups[1]) ?? 0)
                line = line.replacingCharacters(in: match.range, with: " ")
            }
            // Puces et numéros en tête : « - », « • », « 1. », « 2) », « a) », « IV. ».
            if let bullet = firstMatch(#"^\s*(?:[-–—•*·▪►✓]+|\d{1,2}\s*[.)\-:]|[a-zA-Z]\s*[.)]|[IVXivx]{1,4}\s*[.)])\s*"#, in: line) {
                line = line.replacingCharacters(in: bullet.range, with: "")
            }
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:;,.\t"))
                .replacingOccurrences(of: "  ", with: " ")
            guard line.count >= 2, line.rangeOfCharacter(from: .letters) != nil else { continue }
            items.append(AgendaItem(title: String(line.prefix(160)), minutes: min(minutes, 480)))
            if items.count == 30 { break }
        }
        return items
    }

    private struct Match { let range: Range<String.Index>; let groups: [String] }

    private static func firstMatch(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(m.range, in: text) else { return nil }
        var groups: [String] = []
        if m.numberOfRanges > 1 {
            for i in 1..<m.numberOfRanges {
                groups.append(Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "")
            }
        }
        return Match(range: range, groups: groups)
    }
}

// MARK: - Suivi du point en cours (sans IA)

/// Devine, d'après ce qui vient d'être dit, si la réunion est passée à un autre point.
/// Simple comparaison de mots : c'est une suggestion, que l'on accepte d'un geste.
enum AgendaTracker {
    private static let stopwords: Set<String> = [
        "avec", "pour", "dans", "sans", "sous", "chez", "entre", "point", "points", "suite", "faire", "fait",
        "les", "des", "une", "aux", "sur", "par", "est", "sont", "nous", "vous", "leur", "leurs", "notre", "votre",
        "cette", "celui", "celle", "tout", "tous", "plus", "moins", "très", "bien", "alors", "donc", "mais",
        "the", "and", "for", "with", "about", "from", "this", "that", "bir", "için", "ile", "olan",
    ]

    /// Racines des mots significatifs d'un texte (5 premières lettres, sans accents).
    static func stems(_ text: String) -> Set<String> {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let words = folded.components(separatedBy: CharacterSet.letters.inverted)
        return Set(words.filter { $0.count >= 4 && !stopwords.contains($0) }.map { String($0.prefix(5)) })
    }

    /// Index du point dont on semble parler, s'il diffère du point en cours ; nil sinon.
    static func suggestion(recentText: String, items: [AgendaItem], current: Int) -> Int? {
        let spoken = stems(recentText)
        guard !spoken.isEmpty else { return nil }
        func score(_ i: Int) -> Int { stems(items[i].title).intersection(spoken).count }
        let currentScore = items.indices.contains(current) ? score(current) : 0
        var best: (index: Int, score: Int)?
        for i in items.indices where i != current {
            let s = score(i)
            let needed = stems(items[i].title).count <= 1 ? 1 : 2
            if s >= needed, s > currentScore, s > (best?.score ?? 0) { best = (i, s) }
        }
        return best?.index
    }
}
