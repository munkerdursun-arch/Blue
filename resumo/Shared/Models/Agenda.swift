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
    /// Détails repris du document importé (description, intervenant, attendu).
    var details: String = ""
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
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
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
        var item = AgendaItem(title: title, minutes: minutes, carried: carried)
        item.details = details
        return item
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
    /// Points d'un texte collé ou d'un document importé.
    /// Deux lectures : un document structuré (points numérotés 1., 2., 3.… avec horaires,
    /// description, intervenant) est lu point par point ; sinon, un point par ligne.
    static func parse(_ text: String) -> [AgendaItem] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\u{00A0}", with: " ") }
            .filter { !$0.isEmpty }
        if let structured = numbered(lines) { return structured }
        return lineByLine(lines)
    }

    /// Le texte contient-il une liste de points numérotés 1., 2., 3.… ?
    static func isStructured(_ text: String) -> Bool {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        return numbered(lines.filter { !$0.isEmpty }) != nil
    }

    // MARK: Document structuré

    private static let numberedPattern = #"^\s*(\d{1,2})\s*[.)]\s+(\S.*)$"#

    private static func numbered(_ lines: [String]) -> [AgendaItem]? {
        // Lignes « 1. Titre », « 2) Titre »… dans l'ordre 1, 2, 3 (les autres numéros sont ignorés).
        var heads: [(line: Int, title: String)] = []
        for (i, line) in lines.enumerated() {
            guard let m = firstMatch(numberedPattern, in: line), let n = Int(m.groups[0]),
                  n == heads.count + 1, m.groups[1].rangeOfCharacter(from: .letters) != nil,
                  !isTimeOnly(m.groups[1]) else { continue }
            heads.append((i, m.groups[1]))
        }
        guard heads.count >= 2 else { return nil }

        // PDF lu colonne par colonne : toute la colonne « Horaire » arrive avant le premier point.
        // On remonte ce bloc d'horaires (en sautant l'en-tête du tableau) pour ne rien en perdre.
        var tableStart = heads[0].line
        var leadingTimes = 0
        // Début du tableau : sa ligne d'en-tête (« Horaire  Point abordé… ») si elle précède le point 1 ;
        // entre les deux, des cellules d'autres colonnes (intervenant…) peuvent s'intercaler.
        let headerLine = lines[..<heads[0].line].lastIndex { $0.lowercased().contains("horaire") && $0.lowercased().contains("point") }
        if let headerLine {
            for j in (headerLine + 1)..<heads[0].line where isTimeOnly(lines[j]) {
                tableStart = min(tableStart, j)
                leadingTimes += 1
            }
        }
        if leadingTimes == 0 {
            var j = heads[0].line - 1
            while j >= 0, isTimeOnly(lines[j]) || isBoilerplate(lines[j]) {
                if isTimeOnly(lines[j]) { tableStart = j; leadingTimes += 1 }
                j -= 1
            }
        }
        let columnMode = leadingTimes >= 3

        var items: [AgendaItem] = []
        var starts: [Int?] = []
        var headIndex: [Int] = []   // position de chaque point numéroté dans `items`
        for (k, head) in heads.enumerated() {
            let blockEnd = k + 1 < heads.count ? heads[k + 1].line : lines.count
            // Horaire et durée de ce point : sur sa ligne, juste avant (colonne « Horaire ») ou dans son bloc.
            let previousEnd = k > 0 ? heads[k - 1].line + 1 : 0
            let before = Array(lines[max(previousEnd, head.line - 3)..<head.line]).filter(isTimeOnly)
            var body = Array(lines[(head.line + 1)..<blockEnd])
            // Les lignes d'horaire du point suivant, en fin de bloc, ne sont pas des détails.
            while let last = body.last, isTimeOnly(last), k + 1 < heads.count { body.removeLast() }

            var title = head.title
            // Titre coupé sur deux lignes : la ligne suivante, courte et sans point final, le complète.
            if let at = body.firstIndex(where: { !isTimeOnly($0) }), case let next = body[at],
               next.split(separator: " ").count <= 3,
               !next.hasSuffix("."), !title.hasSuffix("."), title.count > 25,
               next.first.map({ $0.isUppercase }) == true {
                title += " " + next
                body.remove(at: at)
            }
            var minutes = duration(in: [title] + before + body.filter(isTimeOnly))
            title = cleanTitle(stripDurations(title))
            if minutes > 240 { minutes = 0 }

            // Une ligne à puce ou qui commence par un horaire (« • Divers », « 9h30 - 9h50 : Questions »)
            // est un point à part entière, pas un détail.
            let separate = body.filter { isStandaloneItem($0) }
            var kept = body.filter { !isTimeOnly($0) && !isBoilerplate($0) && !isStandaloneItem($0) }
            if columnMode, let end = kept.firstIndex(where: { $0.hasSuffix(".") }) { kept = Array(kept[...end]) }
            let details = kept.joined(separator: " ")
                .replacingOccurrences(of: "  ", with: " ")
            var item = AgendaItem(title: String(title.prefix(160)), minutes: minutes)
            item.details = String(details.prefix(500))
            headIndex.append(items.count)
            items.append(item)
            starts.append(clock(in: before + [head.title]))
            for extra in lineByLine(separate) {
                items.append(extra)
                starts.append(nil)
            }
        }
        // Colonne « Horaire » : selon le PDF, ses cellules sont lues avant, après ou loin du titre.
        // Quand il y a exactement une durée (ou un horaire) par point, on les associe dans l'ordre,
        // ce qui ne dépend pas de l'ordre de lecture des colonnes.
        // Le bloc d'horaires remonté ne compte que s'il ressemble à une colonne (3 horaires ou plus) :
        // un horaire isolé de l'en-tête (« à 10h30 (60 min) ») n'en fait pas partie.
        let tableFirst = columnMode ? tableStart : max(0, heads[0].line - 2)
        let table = Array(lines[tableFirst...]).filter(isTimeOnly)
        let durations = table.compactMap { line -> Int? in
            let d = duration(in: [line]); return d > 0 && firstMatch(rangePattern, in: line) == nil ? d : nil
        }
        let clocks = table.compactMap { line -> Int? in
            firstMatch(minutesPattern, in: line) == nil ? clock(in: [line]) : nil
        }
        if durations.count == heads.count {
            for (k, i) in headIndex.enumerated() { items[i].minutes = durations[k] }
            return items
        }
        if clocks.count >= heads.count, zip(clocks, clocks.dropFirst()).allSatisfy({ $0 < $1 }) {
            for (k, i) in headIndex.enumerated() {
                starts[i] = clocks[k]
                items[i].minutes = 0
            }
            for (k, i) in headIndex.enumerated() where k + 1 < clocks.count {
                let diff = clocks[k + 1] - clocks[k]
                if diff > 0 && diff <= 240 { items[i].minutes = diff }
            }
            return items
        }
        // Sans durée écrite, l'écart entre deux horaires de début en tient lieu.
        for i in items.indices where items[i].minutes == 0 {
            if i + 1 < starts.count, let a = starts[i], let b = starts[i + 1], b > a, b - a <= 240 {
                items[i].minutes = b - a
            }
        }
        return items
    }

    // MARK: Un point par ligne

    private static func lineByLine(_ lines: [String]) -> [AgendaItem] {
        var items: [AgendaItem] = []
        var pending = 0   // durée seule sur une ligne : elle va au point suivant
        for raw in lines {
            guard !isBoilerplate(raw) else { continue }
            if isTimeOnly(raw) {
                let d = duration(in: [raw])
                if d > 0 { pending = d }
                continue
            }
            var line = raw
            var minutes = duration(in: [line])
            line = stripDurations(line)
            if minutes == 0 { minutes = pending }
            pending = 0
            line = cleanTitle(line)
            guard hasWord(line) else { continue }
            items.append(AgendaItem(title: String(line.prefix(160)), minutes: minutes > 240 ? 0 : minutes))
            if items.count == 30 { break }
        }
        return items
    }

    // MARK: Outils

    private static let rangePattern = #"(\d{1,2})\s*[h:]\s*(\d{2})?\s*(?:-|–|—|à|a)\s*(\d{1,2})\s*[h:]\s*(\d{2})?"#
    private static let minutesPattern = #"\(?\s*(\d{1,3})\s*(?:min(?:utes?)?|mn|dk|')\s*\)?"#
    private static let hoursPattern = #"\(\s*(\d)\s*h\s*(\d{2})?\s*\)"#
    private static let clockPattern = #"\b(\d{1,2})\s*[h:]\s*(\d{2})\b"#

    /// Durée en minutes : « 15 min », « (1 h 30) » ou plage « 9h00 - 9h20 ».
    static func duration(in lines: [String]) -> Int {
        for line in lines {
            if let m = firstMatch(minutesPattern, in: line), let v = Int(m.groups[0]), v > 0 { return v }
            if let m = firstMatch(hoursPattern, in: line) {
                return (Int(m.groups[0]) ?? 0) * 60 + (Int(m.groups[1]) ?? 0)
            }
            if let m = firstMatch(rangePattern, in: line) {
                let diff = ((Int(m.groups[2]) ?? 0) * 60 + (Int(m.groups[3]) ?? 0)) - ((Int(m.groups[0]) ?? 0) * 60 + (Int(m.groups[1]) ?? 0))
                if diff > 0 && diff <= 240 { return diff }
            }
        }
        return 0
    }

    /// Heure de début (minutes depuis minuit) : « 09h30 », « 9:30 ».
    private static func clock(in lines: [String]) -> Int? {
        for line in lines {
            if let m = firstMatch(clockPattern, in: line), let h = Int(m.groups[0]), let mn = Int(m.groups[1]), h < 24 {
                return h * 60 + mn
            }
        }
        return nil
    }

    private static func stripDurations(_ text: String) -> String {
        var line = text
        for pattern in [rangePattern, minutesPattern, hoursPattern] {
            if let m = firstMatch(pattern, in: line) { line = line.replacingCharacters(in: m.range, with: " ") }
        }
        return line
    }

    /// Retire puces et numéros en tête : « - », « • », « 1. », « 2) », « a) », « IV. ».
    private static func cleanTitle(_ text: String) -> String {
        var line = text
        if let bullet = firstMatch(#"^\s*(?:[-–—•*·▪►✓]+|\d{1,2}\s*[.)\-:]|[a-zA-Z]\s*[.)]|[IVXivx]{1,4}\s*[.)])\s*"#, in: line) {
            line = line.replacingCharacters(in: bullet.range, with: "")
        }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: " -–—:;,.\t"))
            .replacingOccurrences(of: "  ", with: " ")
    }

    /// Ligne qui ne contient qu'un horaire ou une durée : « 09h30 », « (15 min) », « 9h00 - 9h20 ».
    static func isTimeOnly(_ line: String) -> Bool {
        var rest = line
        for pattern in [rangePattern, minutesPattern, hoursPattern, clockPattern, clockPattern] {
            if let m = firstMatch(pattern, in: rest) { rest = rest.replacingCharacters(in: m.range, with: " ") }
        }
        guard rest.count < line.count else { return false }
        return !hasWord(rest)
    }

    private static func isStandaloneItem(_ line: String) -> Bool {
        guard hasWord(line), !isTimeOnly(line) else { return false }
        return firstMatch(#"^\s*[-–—•*·▪►✓]"#, in: line) != nil || firstMatch("^\\s*" + rangePattern, in: line) != nil
    }

    /// Au moins un vrai mot (3 lettres d'affilée), pas seulement « à » ou « h ».
    private static func hasWord(_ text: String) -> Bool {
        firstMatch(#"\p{L}{3,}"#, in: text) != nil
    }

    /// En-têtes et pieds de page d'un document : date, lieu, référence, « Page 1 of 2 », titres de colonnes…
    private static let headerPrefixes = ["ordre du jour", "point abordé", "déroulé", "agenda", "gündem", "points à aborder", "référence dossier",
                                         "document de travail", "durée totale"]
    /// Champs d'en-tête suivis d'une valeur (« Lieu : Salle B », « Date & Horaire Jeudi… ») ; « Date de livraison » reste un point.
    private static let fieldPattern = #"^(?i:date|horaires?|heure|lieu|salle|r[ée]f[ée]rence|r[ée]f\.|animateur|anim[ée] par|r[ée]dig[ée] par|participants|invit[ée]s|destinataires|diffusion|objet|version|tarih|saat|yer|kat[ıi]l[ıi]mc[ıi]lar|location|attendees|time)\b\s*(?:[:&/–—-]|\s+\p{Lu}|\s+\d)"#

    static func isBoilerplate(_ line: String) -> Bool {
        let lower = line.lowercased()
        if firstMatch(#"^page\s+\d+\s*(?:/|of|sur|de)\s*\d+$"#, in: lower) != nil { return true }
        if lower.contains("horaire") && lower.contains("point") && line.count < 90 { return true }   // en-tête du tableau
        if headerPrefixes.contains(where: { lower.hasPrefix($0) }) && line.count < 90 { return true }
        return line.count < 120 && firstMatch(fieldPattern, in: line, caseSensitive: true) != nil
    }

    private struct Match { let range: Range<String.Index>; let groups: [String] }

    private static func firstMatch(_ pattern: String, in text: String, caseSensitive: Bool = false) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive]),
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
