import Foundation
import PDFKit
import SwiftData
#if os(macOS)
import AppKit
#endif

/// IA autour de l'ordre du jour : préparation avant la réunion, compte rendu point par point après.
/// Tout passe par `Summarizer` (Ollama sur Mac, ou Apple Intelligence) : rien ne quitte l'appareil.
enum AgendaAI {
    // MARK: Préparation (#2)

    /// Ajoute à chaque point une courte préparation : ce qui s'est dit avant, ce qui reste ouvert,
    /// les questions à poser. S'appuie sur les notes passées avec les mêmes personnes et sur le même sujet.
    @MainActor
    static func prepare(_ agenda: Agenda, title: String, people: [String], notes: [Meeting]) async throws -> Agenda {
        guard !agenda.isEmpty else { return agenda }
        var material = "Réunion à venir : \(title.isEmpty ? "sans titre" : title)\n"
        if !people.isEmpty { material += "Participants : \(people.joined(separator: ", "))\n" }
        material += "\nOrdre du jour :\n\(agenda.numberedText)\n"

        // Notes passées utiles : avec ces personnes, ou dont le résumé partage des mots avec les points.
        let words = AgendaTracker.stems(agenda.items.map(\.title).joined(separator: " "))
        let byPeople = Commitments.previousMeetings(with: people, in: notes, limit: 3)
        let bySubject = notes
            .filter { $0.deletedAt == nil && !$0.summary.isEmpty }
            .map { ($0, AgendaTracker.stems($0.title + " " + $0.summary).intersection(words).count) }
            .filter { $0.1 >= 2 }
            .sorted { $0.1 > $1.1 }
            .prefix(3).map(\.0)
        var seen = Set<UUID>()
        let related = (byPeople + bySubject).filter { seen.insert($0.id).inserted }
        for note in related {
            material += "\n— Note « \(note.title) » du \(note.createdAt.formatted(date: .abbreviated, time: .omitted)) :\n"
            material += String(note.summary.prefix(900)) + "\n"
            let open = note.actionItems.filter { !$0.done }
            if !open.isEmpty {
                material += "Tâches encore ouvertes : " + open.map { $0.task + ($0.owner.isEmpty ? "" : " (\($0.owner))") }.joined(separator: " ; ") + "\n"
            }
        }
        if related.isEmpty { material += "\n(Aucune note précédente sur ces sujets.)\n" }

        let answer = try await Summarizer.compose(
            instruction: """
                Prépare la réunion point par point. Pour CHAQUE point de l'ordre du jour, dans le même ordre,
                écris une ligne qui commence par son numéro (« 1. », « 2. »…), suivie de 1 à 3 phrases très courtes :
                ce qui s'est dit avant sur ce sujet, ce qui reste à faire, et une question utile à poser.
                S'il n'y a rien dans les notes sur un point, propose seulement une question à poser.
                N'écris rien d'autre que ces lignes numérotées.
                """,
            material: material, language: AppSettings.summaryLanguage)

        var result = agenda
        for (index, text) in numberedBlocks(answer) where result.items.indices.contains(index) {
            result.items[index].prep = text
        }
        return result
    }

    // MARK: Compte rendu par point (#7, #8)

    /// Rédige le compte rendu de chaque point et indique s'il a été traité.
    /// Avec les repères « Point suivant », chaque point est résumé à partir de son seul passage.
    @MainActor
    static func writeReports(_ meeting: Meeting) async throws {
        var agenda = meeting.agenda
        guard !agenda.isEmpty, !meeting.segments.isEmpty else { return }
        let language = AppSettings.summaryLanguage

        if agenda.hasMarkers {
            let segments = meeting.segments.sorted { $0.start < $1.start }
            for i in agenda.items.indices {
                let item = agenda.items[i]
                guard let start = item.start else {
                    agenda.items[i].coverage = .missed
                    agenda.items[i].report = ""
                    continue
                }
                let end = item.end ?? meeting.duration
                let passage = segments
                    .filter { $0.start >= start - 1 && $0.start < end }
                    .map { "\($0.speaker) : \($0.text)" }
                    .joined(separator: "\n")
                guard passage.count > 40 else {
                    agenda.items[i].coverage = .missed
                    continue
                }
                let answer = try await Summarizer.compose(
                    instruction: """
                        Voici le passage d'une réunion consacré au point « \(item.title) ».
                        Première ligne : exactement « Statut : traité », « Statut : en partie » ou « Statut : non traité ».
                        Ensuite 2 à 5 puces courtes : ce qui a été dit, les décisions, les tâches (avec la personne).
                        """,
                    material: passage, language: language)
                let parsed = parseReport(answer)
                agenda.items[i].coverage = parsed.coverage
                agenda.items[i].report = parsed.text
            }
        } else {
            let answer = try await Summarizer.compose(
                instruction: """
                    La réunion suivait cet ordre du jour :
                    \(agenda.numberedText)
                    Pour CHAQUE point, dans l'ordre, écris une ligne « ### » suivie du numéro du point (ex. « ### 1 »),
                    puis une ligne « Statut : traité », « Statut : en partie » ou « Statut : non traité »,
                    puis 1 à 4 puces courtes : ce qui a été dit, les décisions, les tâches (avec la personne).
                    Un point dont personne n'a parlé est « non traité », sans puces.
                    """,
                material: meeting.transcriptForAI, language: language)
            for (index, block) in headedBlocks(answer) where agenda.items.indices.contains(index) {
                let parsed = parseReport(block)
                agenda.items[index].coverage = parsed.coverage
                agenda.items[index].report = parsed.text
            }
        }
        meeting.agenda = agenda
    }

    // MARK: Lecture des réponses

    /// « 1. texte » sur une ou plusieurs lignes → [index (0…): texte].
    static func numberedBlocks(_ text: String) -> [(Int, String)] {
        var out: [(Int, String)] = []
        let regex = try? NSRegularExpression(pattern: #"^\s*\**\s*(\d{1,2})\s*[.)]\s*\**\s*(.*)$"#)
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let m = regex?.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
               let numRange = Range(m.range(at: 1), in: trimmed), let bodyRange = Range(m.range(at: 2), in: trimmed),
               let number = Int(trimmed[numRange]) {
                out.append((number - 1, String(trimmed[bodyRange])))
            } else if !trimmed.isEmpty, let last = out.indices.last {
                out[last].1 += (out[last].1.isEmpty ? "" : " ") + trimmed
            }
        }
        return out.map { ($0.0, $0.1.trimmingCharacters(in: .whitespaces)) }
    }

    /// Blocs « ### 2 » → [index (0…): contenu].
    static func headedBlocks(_ text: String) -> [(Int, String)] {
        var out: [(Int, String)] = []
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                let digits = trimmed.drop { !$0.isNumber }.prefix { $0.isNumber }
                if let n = Int(digits) { out.append((n - 1, "")); continue }
            }
            if let last = out.indices.last { out[last].1 += trimmed + "\n" }
        }
        return out.map { ($0.0, $0.1.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Sépare la ligne « Statut : … » du reste.
    static func parseReport(_ text: String) -> (coverage: AgendaCoverage, text: String) {
        var coverage = AgendaCoverage.unknown
        var kept: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let folded = line.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if coverage == .unknown, folded.contains("statut") || folded.contains("status") || folded.contains("durum") {
                if folded.contains("non trait") || folded.contains("not ") || folded.contains("ele alinmad") {
                    coverage = .missed
                } else if folded.contains("partie") || folded.contains("partiel") || folded.contains("partial") || folded.contains("kismen") {
                    coverage = .partial
                } else {
                    coverage = .covered
                }
                continue
            }
            kept.append(line)
        }
        let body = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if coverage == .unknown { coverage = body.isEmpty ? .missed : .covered }
        return (coverage, body)
    }
}

// MARK: - Import d'un ordre du jour (#1)

enum AgendaImport {
    private struct Fragment {
        var text: String
        var minX: CGFloat
        var maxX: CGFloat
        var midY: CGFloat
        var height: CGFloat
    }

    /// Texte d'un PDF remis dans l'ordre de lecture visuel, d'après la position de chaque caractère.
    /// L'ordre interne d'un PDF peut mélanger les colonnes d'un tableau : on regroupe les caractères
    /// en morceaux de ligne, puis on les trie de haut en bas et de gauche à droite.
    /// Dans un tableau d'ordre du jour, les colonnes à droite des titres (intervenant, attendu) sont écartées.
    static func pdfText(_ doc: PDFDocument) -> String {
        var out: [String] = []
        var titleX: CGFloat?
        for index in 0..<doc.pageCount {
            guard let page = doc.page(at: index), let string = page.string else { continue }
            let ns = string as NSString
            var frags: [Fragment] = []
            var current: Fragment?
            var pendingSpace = false
            var i = 0
            while i < ns.length {
                let range = ns.rangeOfComposedCharacterSequence(at: i)
                let ch = ns.substring(with: range)
                let box = page.characterBounds(at: i)
                i = range.location + range.length
                if ch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || box.width <= 0 || box.height <= 0 {
                    if ch == " " || ch == "\t" { pendingSpace = true } else if let c = current { frags.append(c); current = nil }
                    continue
                }
                if var c = current, abs(box.midY - c.midY) < c.height * 0.5,
                   box.minX >= c.maxX - c.height * 0.3, box.minX - c.maxX < c.height * 1.2 {
                    if pendingSpace || box.minX - c.maxX > c.height * 0.2 { c.text += " " }
                    c.text += ch
                    c.maxX = max(c.maxX, box.maxX)
                    current = c
                } else {
                    if let c = current { frags.append(c) }
                    current = Fragment(text: ch, minX: box.minX, maxX: box.maxX, midY: box.midY, height: max(box.height, 4))
                }
                pendingSpace = false
            }
            if let c = current { frags.append(c) }
            guard !frags.isEmpty else { continue }

            // Lignes visuelles : de haut en bas (y décroissant dans un PDF), puis de gauche à droite.
            frags.sort { $0.midY > $1.midY }
            var rows: [[Fragment]] = []
            for f in frags {
                if let last = rows.last?.first, abs(last.midY - f.midY) < min(last.height, f.height) * 0.5 {
                    rows[rows.count - 1].append(f)
                } else {
                    rows.append([f])
                }
            }
            rows = rows.map { row in
                // Morceaux voisins sur la même ligne : on les recolle.
                var merged: [Fragment] = []
                for f in row.sorted(by: { $0.minX < $1.minX }) {
                    if var m = merged.last, f.minX - m.maxX < m.height * 1.2, f.minX >= m.maxX - m.height {
                        m.text += (f.minX - m.maxX > m.height * 0.2 ? " " : "") + f.text
                        m.maxX = max(m.maxX, f.maxX)
                        merged[merged.count - 1] = m
                    } else {
                        merged.append(f)
                    }
                }
                return merged
            }

            // Colonne des titres numérotés « 1. … » et début de la colonne suivante sur les mêmes lignes.
            let isTitle: (Fragment) -> Bool = { $0.text.range(of: #"^\d{1,2}\s*[.)]\s+\p{L}"#, options: .regularExpression) != nil }
            let titleRows = rows.filter { $0.contains(where: isTitle) }
            if let x = titleRows.flatMap({ $0.filter(isTitle) }).map(\.minX).min() { titleX = x }
            var rightEdge = CGFloat.greatestFiniteMagnitude
            if let tx = titleX {
                for row in titleRows {
                    if let next = row.filter({ $0.minX > tx + 40 }).map(\.minX).min() { rightEdge = min(rightEdge, next) }
                }
            }
            let firstTitleY = titleRows.first?.first?.midY ?? -.greatestFiniteMagnitude

            for row in rows {
                var kept: [Fragment] = []
                for f in row {
                    if let tx = titleX, f.midY <= firstTitleY + 1 || titleRows.isEmpty {
                        let timeOnly = AgendaParser.isTimeOnly(f.text)
                        let inTitleColumn = f.minX >= tx - 4 && f.minX < rightEdge - 4
                        if !(timeOnly && f.minX < tx) && !inTitleColumn { continue }
                    }
                    kept.append(f)
                }
                out.append(contentsOf: kept.map(\.text))
            }
        }
        return out.joined(separator: "\n")
    }

    /// Texte d'un fichier : PDF, texte, RTF, Word (sur Mac), ou image (texte lu sur l'appareil).
    static func text(from url: URL) async -> String {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let doc = PDFDocument(url: url) else { return "" }
            // La lecture par position n'est gardée que si elle retrouve un tableau de points numérotés ;
            // sinon on garde le texte brut du PDF (lecture d'origine).
            let visual = pdfText(doc)
            let raw = doc.string ?? ""
            if AgendaParser.isStructured(visual) && !AgendaParser.isStructured(raw) { return visual }
            if AgendaParser.isStructured(visual), AgendaParser.isStructured(raw),
               AgendaParser.parse(visual).filter({ $0.minutes > 0 }).count > AgendaParser.parse(raw).filter({ $0.minutes > 0 }).count {
                return visual
            }
            return raw
        }
        if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "gif", "webp"].contains(ext) {
            guard let data = try? Data(contentsOf: url) else { return "" }
            return await ImageText.recognize(data)
        }
        if ext == "rtf" || ext == "rtfd" {
            return (try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string) ?? ""
        }
        #if os(macOS)
        if ext == "docx" || ext == "doc" || ext == "odt" {
            return (try? NSAttributedString(url: url, options: [:], documentAttributes: nil).string) ?? ""
        }
        #endif
        return (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) ?? ""
    }
}

// MARK: - Réunions préparées et modèles (#8, #10)

@MainActor
enum AgendaStore {
    static func all(_ context: ModelContext) -> [PreparedMeeting] {
        (try? context.fetch(FetchDescriptor<PreparedMeeting>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
    }

    static func templates(_ context: ModelContext) -> [PreparedMeeting] {
        all(context).filter(\.isTemplate).sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    /// Réunions préparées pas encore enregistrées (les plus proches d'abord).
    static func upcoming(_ context: ModelContext) -> [PreparedMeeting] {
        all(context).filter { !$0.isTemplate && $0.usedAt == nil }
            .sorted { ($0.scheduledAt ?? $0.createdAt) < ($1.scheduledAt ?? $1.createdAt) }
    }

    /// Préparation liée à une réunion du calendrier, si elle existe.
    static func prepared(forEvent eventID: String, _ context: ModelContext) -> PreparedMeeting? {
        guard !eventID.isEmpty else { return nil }
        return all(context).first { !$0.isTemplate && $0.usedAt == nil && $0.calendarEventID == eventID }
    }

    /// Ordre du jour tiré d'un modèle : les points restés ouverts à la dernière réunion
    /// de la même série sont repris en tête.
    static func agenda(from template: PreparedMeeting, _ context: ModelContext) -> Agenda {
        let series = template.title
        let carried = lastFollowUps(series: series, context).map { $0.fresh(carried: true) }
        let base = template.agenda.items.map { $0.fresh() }
        let fresh = base.filter { item in !carried.contains { $0.title.caseInsensitiveCompare(item.title) == .orderedSame } }
        return Agenda(items: carried + fresh, series: series)
    }

    /// Points non traités (ou en partie) de la dernière réunion de cette série.
    static func lastFollowUps(series: String, _ context: ModelContext) -> [AgendaItem] {
        guard !series.isEmpty else { return [] }
        let notes = (try? context.fetch(FetchDescriptor<Meeting>(
            predicate: #Predicate { $0.deletedAt == nil && $0.agendaJSON != "" },
            sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        return notes.first { $0.agenda.series == series }?.agenda.followUps ?? []
    }

    /// Reporte les points non traités d'une note sur une nouvelle réunion préparée.
    @discardableResult
    static func carryOver(from meeting: Meeting, _ context: ModelContext) -> PreparedMeeting? {
        let source = meeting.agenda
        let items = source.followUps.map { $0.fresh(carried: true) }
        guard !items.isEmpty else { return nil }
        let prepared = PreparedMeeting(title: meeting.title, agenda: Agenda(items: items, series: source.series))
        prepared.participants = meeting.participants
        context.insert(prepared)
        try? context.save()
        return prepared
    }
}
