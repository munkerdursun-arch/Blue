import Foundation

// Analyses faites sur l'appareil, sans IA (rapides, déterministes, testables).

// MARK: - Analyse d'une réunion (#10) et coach de prise de parole (#11)

struct MeetingAnalysis {
    struct Share: Identifiable {
        let speaker: String
        let seconds: Double
        let turns: Int
        let ratio: Double
        var id: String { speaker }
    }

    struct Coach {
        let speaker: String
        let wordsPerMinute: Int
        let fillers: [(word: String, count: Int)]
        let longSentences: Int
        let longestMonologue: Double

        /// Conseils courts, du plus utile au moins utile.
        var tips: [String] {
            var out: [String] = []
            if wordsPerMinute > 175 { out.append("Débit rapide (\(wordsPerMinute) mots/min) : ralentis un peu sur les points importants.") }
            if wordsPerMinute > 0 && wordsPerMinute < 100 { out.append("Débit lent (\(wordsPerMinute) mots/min) : n'hésite pas à aller plus droit au but.") }
            let totalFillers = fillers.reduce(0) { $0 + $1.count }
            if totalFillers >= 8, let top = fillers.first { out.append("« \(top.word) » revient \(top.count) fois : une courte pause fait le même effet.") }
            if longSentences >= 3 { out.append("\(longSentences) phrases très longues : coupe-les en deux pour être plus clair.") }
            if longestMonologue > 180 { out.append("Une prise de parole de \(Int(longestMonologue / 60)) min d'affilée : laisse la place aux questions.") }
            if out.isEmpty { out.append("Rien à signaler : débit et clarté corrects.") }
            return out
        }
    }

    let shares: [Share]
    let questions: [TranscriptSegment]
    let unanswered: [TranscriptSegment]
    let coach: Coach?

    static let fillerWords = ["euh", "heu", "ben", "bah", "du coup", "en fait", "genre", "voilà", "tu vois",
                              "um", "uh", "like", "you know", "şey", "yani", "işte"]

    init(segments: [TranscriptSegment], me: String) {
        let total = max(segments.reduce(0) { $0 + max(0, $1.end - $1.start) }, 1)
        var seconds: [String: Double] = [:], turns: [String: Int] = [:], order: [String] = []
        var previous = ""
        for s in segments {
            if seconds[s.speaker] == nil { order.append(s.speaker) }
            seconds[s.speaker, default: 0] += max(0, s.end - s.start)
            if s.speaker != previous { turns[s.speaker, default: 0] += 1 }
            previous = s.speaker
        }
        shares = order.map { Share(speaker: $0, seconds: seconds[$0] ?? 0, turns: turns[$0] ?? 0, ratio: (seconds[$0] ?? 0) / total) }
            .sorted { $0.seconds > $1.seconds }

        // Questions : phrase qui se termine par « ? ». Sans réponse : personne d'autre ne parle ensuite.
        var qs: [TranscriptSegment] = [], open: [TranscriptSegment] = []
        for (i, s) in segments.enumerated() where s.text.trimmingCharacters(in: .whitespaces).hasSuffix("?") {
            qs.append(s)
            let next = segments.dropFirst(i + 1).prefix(3)
            if !next.contains(where: { $0.speaker != s.speaker }) && Set(segments.map(\.speaker)).count > 1 { open.append(s) }
        }
        questions = qs
        unanswered = open

        let mine = segments.filter { $0.speaker == me }
        if mine.count >= 3 {
            let text = mine.map(\.text).joined(separator: " ")
            let words = text.split(whereSeparator: { $0.isWhitespace }).count
            let minutes = max(mine.reduce(0) { $0 + max(0, $1.end - $1.start) } / 60, 0.1)
            let lower = " " + text.lowercased().replacingOccurrences(of: ",", with: " ") + " "
            let fillers = Self.fillerWords.map { w in (w, lower.components(separatedBy: " \(w) ").count - 1) }
                .filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
            let sentences = text.split(whereSeparator: { ".!?".contains($0) })
            let long = sentences.filter { $0.split(separator: " ").count > 35 }.count
            var longest = 0.0, current = 0.0, last = ""
            for s in segments {
                current = s.speaker == me ? (last == me ? current : 0) + max(0, s.end - s.start) : 0
                longest = max(longest, current)
                last = s.speaker
            }
            coach = Coach(speaker: me, wordsPerMinute: Int(Double(words) / minutes), fillers: fillers.map { (word: $0.0, count: $0.1) },
                          longSentences: long, longestMonologue: longest)
        } else {
            coach = nil
        }
    }
}

// MARK: - Chiffres clés (bonus)

/// Montants, pourcentages et quantités cités, avec le moment de l'audio.
enum KeyFigures {
    struct Figure: Identifiable, Hashable {
        let text: String
        let context: String
        let time: Double
        var id: String { "\(time)-\(text)" }
    }

    private static let pattern = try! NSRegularExpression(
        pattern: #"(?:(?:\d{1,3}(?:[  .]\d{3})+|\d+)(?:[,.]\d+)?\s?(?:%|€|euros?|dollars?|\$|k€|k|M€|millions?|milliards?|TL|lira|heures?|h|jours?|semaines?|mois|ans?|personnes?|clients?)|(?:€|\$)\s?\d+(?:[,.]\d+)?)"#,
        options: [.caseInsensitive])

    static func extract(from segments: [TranscriptSegment]) -> [Figure] {
        var out: [Figure] = []
        for s in segments {
            let ns = s.text as NSString
            for m in pattern.matches(in: s.text, range: NSRange(location: 0, length: ns.length)) {
                let value = ns.substring(with: m.range).trimmingCharacters(in: .whitespaces)
                guard value.rangeOfCharacter(from: .decimalDigits) != nil else { continue }
                out.append(Figure(text: value, context: s.text, time: s.start))
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0.text.lowercased()).inserted }
    }
}

// MARK: - Rendez-vous évoqués (bonus)

/// Dates futures dites pendant la réunion (« on se revoit mardi à 15 h »).
enum MentionedDates {
    struct Mention: Identifiable, Hashable {
        let date: Date
        let sentence: String
        let time: Double
        var id: String { "\(date.timeIntervalSince1970)-\(time)" }
    }

    static func extract(from segments: [TranscriptSegment], recordedAt: Date) -> [Mention] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        var out: [Mention] = []
        for s in segments {
            let ns = s.text as NSString
            for m in detector.matches(in: s.text, range: NSRange(location: 0, length: ns.length)) {
                guard let date = m.date, date > recordedAt, date < recordedAt.addingTimeInterval(180 * 86_400) else { continue }
                out.append(Mention(date: date, sentence: s.text, time: s.start))
            }
        }
        var seen = Set<Date>()
        return out.filter { seen.insert($0.date).inserted }.prefix(8).map { $0 }
    }
}

// MARK: - Termes nouveaux pour le vocabulaire (#13)

enum TermSuggester {
    /// Sigles (ex. « CRM ») et noms propres répétés, absents du vocabulaire.
    static func candidates(in text: String, known: [String]) -> [String] {
        let knownLower = Set(known.map { $0.lowercased() })
        var counts: [String: Int] = [:]
        let sentences = text.components(separatedBy: CharacterSet(charactersIn: ".!?\n"))
        for sentence in sentences {
            let words = sentence.split(whereSeparator: { $0.isWhitespace || ",;:()«»\"".contains($0) }).map(String.init)
            for (i, raw) in words.enumerated() {
                let w = raw.trimmingCharacters(in: .punctuationCharacters)
                guard w.count >= 2, w.count <= 24 else { continue }
                let isAcronym = w.count <= 6 && w == w.uppercased() && w.rangeOfCharacter(from: .letters) != nil
                let isProper = i > 0 && w.first?.isUppercase == true && w.dropFirst().contains(where: { $0.isLowercase })
                guard isAcronym || isProper else { continue }
                guard !knownLower.contains(w.lowercased()), !commonCapitalized.contains(w.lowercased()) else { continue }
                counts[w, default: 0] += 1
            }
        }
        return counts.filter { $0.value >= 2 }.sorted { $0.value > $1.value }.prefix(10).map(\.key)
    }

    /// Mots souvent en majuscule sans être des termes à apprendre.
    private static let commonCapitalized: Set<String> = [
        "je", "on", "ok", "bon", "oui", "non", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche",
        "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre",
        "monsieur", "madame", "intervenant", "moi", "participants", "i", "the", "france", "paris", "google", "apple",
    ]

    /// Après le traitement d'une note : mémorise les nouveaux termes proposés.
    static func record(from meeting: Meeting) {
        let found = candidates(in: meeting.transcriptText, known: AppSettings.vocabulary + AppSettings.dismissedTerms + meeting.speakers)
        guard !found.isEmpty else { return }
        var current = AppSettings.suggestedTerms
        for t in found where !current.contains(t) { current.insert(t, at: 0) }
        AppSettings.suggestedTerms = current
    }
}

// MARK: - Masquage des données sensibles (#26)

enum Redactor {
    private static let rules: [(NSRegularExpression, String)] = [
        // IBAN (FR76…, TR…)
        (try! NSRegularExpression(pattern: #"\b[A-Z]{2}\d{2}(?:[ ]?[A-Z0-9]{4}){3,7}(?:[ ]?[A-Z0-9]{1,4})?\b"#), "[IBAN masqué]"),
        // Cartes bancaires
        (try! NSRegularExpression(pattern: #"\b(?:\d{4}[ -]?){3}\d{4}\b"#), "[carte masquée]"),
        // E-mails
        (try! NSRegularExpression(pattern: #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#), "[e-mail masqué]"),
        // Téléphones (+33 6 12 34 56 78, 06 12 34 56 78, +90 5xx xxx xx xx)
        (try! NSRegularExpression(pattern: #"(?:\+\d{2,3}[ .-]?|\b0)\d(?:[ .-]?\d{2}){4}\b|\+90[ .-]?\d{3}[ .-]?\d{3}[ .-]?\d{2}[ .-]?\d{2}"#), "[téléphone masqué]"),
        // Numéro de sécurité sociale français
        (try! NSRegularExpression(pattern: #"\b[12][ ]?\d{2}[ ]?\d{2}[ ]?\d{2}[ ]?\d{3}[ ]?\d{3}(?:[ ]?\d{2})?\b"#), "[n° masqué]"),
        // Adresses postales (« 12 rue des Lilas », « 4 bis avenue… », « Atatürk Caddesi No 5 »)
        (try! NSRegularExpression(pattern: #"\b\d{1,4}(?:\s?(?:bis|ter))?,?\s(?:rue|avenue|av\.|boulevard|bd|chemin|allée|impasse|place|quai|route)\s[^\n,.;]{2,40}"#,
                                  options: [.caseInsensitive]), "[adresse masquée]"),
        (try! NSRegularExpression(pattern: #"\b[^\s,.;]{2,30}\s(?:caddesi|sokak|sokağı|mahallesi)\b[^\n,.;]{0,20}"#, options: [.caseInsensitive]), "[adresse masquée]"),
    ]

    static func redact(_ text: String) -> String {
        var out = text
        for (regex, replacement) in rules {
            out = regex.stringByReplacingMatches(in: out, range: NSRange(location: 0, length: (out as NSString).length), withTemplate: replacement)
        }
        return out
    }

    /// Applique le masquage si le réglage est actif.
    static func forSharing(_ text: String) -> String { AppSettings.redactSharing ? redact(text) : text }

    static func forSharing(_ snap: MeetingSnapshot) -> MeetingSnapshot {
        guard AppSettings.redactSharing else { return snap }
        var s = snap
        s.summary = redact(s.summary)
        s.keyPoints = s.keyPoints.map(redact)
        s.actionItems = s.actionItems.map { var i = $0; i.task = redact(i.task); return i }
        s.segments = s.segments.map { var seg = $0; seg.text = redact(seg.text); return seg }
        s.translatedText = redact(s.translatedText)
        return s
    }
}

// MARK: - Réunions récurrentes (#20)

enum MeetingSeries {
    /// « Point équipe du 12/12 n°3 » → « point équipe » : titre sans dates ni numéros.
    static func key(for title: String) -> String {
        var t = title.lowercased()
        t = t.replacingOccurrences(of: #"\(.*?\)"#, with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\d+"#, with: " ", options: .regularExpression)
        for w in ["du", "le", "la", "n°", "no", "#", "lundi", "mardi", "mercredi", "jeudi", "vendredi",
                  "janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"] {
            t = t.replacingOccurrences(of: #"\b\#(NSRegularExpression.escapedPattern(for: w))\b"#, with: " ", options: .regularExpression)
        }
        return t.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Autres notes de la même série (même titre normalisé, ou même événement récurrent).
    static func related(to meeting: Meeting, in all: [Meeting]) -> [Meeting] {
        let k = key(for: meeting.title)
        guard k.count >= 3, !k.hasPrefix("réunion"), !k.hasPrefix("note") else { return [] }
        return all.filter { $0.id != meeting.id && !$0.isDeleted && key(for: $0.title) == k }
            .sorted { $0.createdAt < $1.createdAt }
    }
}

// MARK: - Période dans une question (#8)

enum PeriodQuery {
    /// « ce mois-ci », « la semaine dernière », « hier »… → intervalle de dates.
    static func interval(in question: String, now: Date = Date()) -> DateInterval? {
        let q = question.lowercased()
        let cal = Calendar.current
        func range(_ unit: Calendar.Component, offset: Int) -> DateInterval? {
            guard let base = cal.date(byAdding: unit, value: offset, to: now) else { return nil }
            return cal.dateInterval(of: unit, for: base)
        }
        if q.contains("aujourd'hui") || q.contains("today") || q.contains("bugün") { return range(.day, offset: 0) }
        if q.contains("hier") || q.contains("yesterday") || q.contains("dün") { return range(.day, offset: -1) }
        if q.contains("semaine dernière") || q.contains("last week") || q.contains("geçen hafta") { return range(.weekOfYear, offset: -1) }
        if q.contains("cette semaine") || q.contains("this week") || q.contains("bu hafta") { return range(.weekOfYear, offset: 0) }
        if q.contains("mois dernier") || q.contains("last month") || q.contains("geçen ay") { return range(.month, offset: -1) }
        if q.contains("ce mois") || q.contains("this month") || q.contains("bu ay") { return range(.month, offset: 0) }
        if q.contains("cette année") || q.contains("this year") || q.contains("bu yıl") { return range(.year, offset: 0) }
        if let m = q.range(of: #"(\d+) derniers jours"#, options: .regularExpression),
           let n = Int(q[m].split(separator: " ").first ?? "") {
            return DateInterval(start: now.addingTimeInterval(-Double(n) * 86_400), end: now)
        }
        return nil
    }
}
