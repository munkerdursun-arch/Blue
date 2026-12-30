import Foundation
import Observation
import SwiftData

// Lot 8 : le souffleur en direct, les engagements bouclés et le briefing du matin.
// Tout fonctionne sans IA générative (recherche de mots sur l'appareil) : rapide,
// gratuit, et identique sur l'iPhone 15, l'iPhone 16 Pro et le Mac.

private func fold(_ s: String) -> String {
    s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .replacingOccurrences(of: "’", with: "'")
}

/// Réglage booléen activé par défaut tant que l'utilisateur ne l'a pas changé.
private func defaultOn(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

// MARK: - #1 Le souffleur en direct

struct CopilotHint: Identifiable, Equatable {
    enum Kind { case answer, owner }
    let id = UUID()
    let kind: Kind
    let title: String
    let detail: String
    let source: String
    let noteID: UUID?
}

@MainActor
@Observable
final class LiveCopilot {
    static let shared = LiveCopilot()
    static let settingKey = "liveCopilot"
    static var isEnabled: Bool { defaultOn(settingKey) }

    private(set) var hints: [CopilotHint] = []
    var latest: CopilotHint? { hints.last }

    private struct Entry {
        let key: String
        let text: String
        let stems: Set<String>
        let source: String
        let noteID: UUID
        let boost: Int
    }
    private var index: [Entry] = []
    private var processed = 0
    private var people: [String] = []
    private var shown = Set<String>()
    private var lastOwnerHint = Date.distantPast

    /// Prépare l'index des notes passées au début d'un enregistrement.
    func begin(attendees: String, context: ModelContext) {
        end()
        guard Self.isEnabled else { return }
        people = attendees.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 1 }
        var descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil && $0.isLocked == false },
                                                  sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 300
        let notes = (try? context.fetch(descriptor)) ?? []
        index = Self.entries(from: notes, people: people)
    }

    func end() {
        hints = []
        index = []
        processed = 0
        shown = []
        lastOwnerHint = .distantPast
    }

    func dismiss(_ hint: CopilotHint) { hints.removeAll { $0.id == hint.id } }

    /// Analyse les nouvelles phrases ; renvoie true si un conseil a été ajouté.
    @discardableResult
    func process(_ segments: [TranscriptSegment]) -> Bool {
        guard Self.isEnabled, segments.count > processed else { return false }
        let fresh = segments[processed...]
        processed = segments.count
        var added = false
        for segment in fresh {
            if Self.isQuestion(segment.text), let hit = Self.bestMatch(for: segment.text, in: index, excluding: shown) {
                shown.insert(hit.key)
                hints.append(CopilotHint(kind: .answer, title: "Dans tes notes", detail: hit.text, source: hit.source, noteID: hit.noteID))
                added = true
            } else if Date().timeIntervalSince(lastOwnerHint) > 120, Self.isUnownedCommitment(segment.text, people: people) {
                lastOwnerHint = Date()
                hints.append(CopilotHint(kind: .owner, title: "Qui s'en charge ?",
                                         detail: "« \(segment.text.prefix(110)) » : décision ou tâche sans responsable ni date.",
                                         source: "", noteID: nil))
                added = true
            }
        }
        if hints.count > 4 { hints.removeFirst(hints.count - 4) }
        return added
    }

    // MARK: Règles (testables)

    private static let interrogatives = ["est-ce", "qu'est", "quand", "combien", "pourquoi", "comment", "quel ", "quelle", "quels",
                                         "ou en est", "on en est", "ou on en", "c'etait quoi", "ne zaman", "kac ", "nasil", "neden",
                                         "hangi", "what ", "when ", "how ", "why ", "which ", "where ", "who "]

    static func isQuestion(_ text: String) -> Bool {
        let t = fold(text).trimmingCharacters(in: .whitespaces)
        guard t.count >= 12 else { return false }
        if t.hasSuffix("?") { return true }
        return interrogatives.contains { t.hasPrefix($0) || t.contains(" \($0)") && t.count < 140 }
    }

    private static let commitmentMarkers = ["il faut", "il faudra", "il faudrait", "faudrait que", "on va ", "on doit", "quelqu'un",
                                            "on decide", "c'est decide", "on valide", "c'est valide", "a faire",
                                            "yapmak lazim", "gerekiyor", "karar", "we need to", "someone should", "we decided", "let's "]
    private static let ownerMarkers = ["je m'en occupe", "je m'en charge", "je vais", "je fais", "je prends", "je te", "je vous",
                                       "tu peux", "tu vas", "vous pouvez", "ben yaparim", "ben hallederim", "i'll", "i will", "you can"]
    private static let dateMarkers = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "demain", "semaine", "mois", "avant le",
                                      "d'ici", "fin ", "pazartesi", "yarin", "hafta", "tomorrow", "monday", "friday", "next week"]

    static func isUnownedCommitment(_ text: String, people: [String]) -> Bool {
        let t = fold(text)
        guard t.count >= 20, commitmentMarkers.contains(where: t.contains) else { return false }
        if ownerMarkers.contains(where: t.contains) || dateMarkers.contains(where: t.contains) { return false }
        let names = people.map { fold($0).components(separatedBy: " ").first ?? "" }.filter { $0.count > 2 }
        return !names.contains(where: t.contains)
    }

    private static func entries(from notes: [Meeting], people: [String]) -> [Entry] {
        var out: [Entry] = []
        let names = Set(people.map { fold($0) })
        for note in notes {
            let date = note.createdAt.formatted(.dateTime.day().month(.abbreviated))
            let source = "« \(note.title.isEmpty ? "Note" : note.title) », \(date)"
            let boost = note.attendeeNames.contains { names.contains(fold($0)) } ? 1 : 0
            func add(_ text: String, _ kind: String) {
                let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let stems = AgendaTracker.stems(clean)
                guard clean.count >= 8, stems.count >= 2 else { return }
                out.append(Entry(key: "\(note.id)-\(kind)-\(clean.prefix(40))", text: clean, stems: stems,
                                 source: source, noteID: note.id, boost: boost))
            }
            note.decisions.forEach { add("Décision : \($0)", "d") }
            note.actionItems.forEach { item in
                var line = "Tâche : \(item.task)"
                if !item.owner.isEmpty { line += " (\(item.owner)\(item.due.isEmpty ? "" : ", \(item.due)"))" }
                line += item.done ? " – faite" : " – en cours"
                add(line, "t")
            }
            note.keyPoints.forEach { add($0, "k") }
            note.agenda.items.filter { !$0.report.isEmpty }.forEach { add("\($0.title) : \($0.report)", "a") }
        }
        return out
    }

    private static func bestMatch(for question: String, in index: [Entry], excluding: Set<String>) -> Entry? {
        let words = AgendaTracker.stems(question)
        guard words.count >= 2 else { return nil }
        var best: (entry: Entry, score: Int)?
        for entry in index where !excluding.contains(entry.key) {
            let common = entry.stems.intersection(words).count
            guard common >= 2 else { continue }
            let score = common * 3 + entry.boost
            if best == nil || score > best!.score { best = (entry, score) }   // index du plus récent au plus ancien
        }
        return best?.entry
    }

    /// Pour les tests : meilleure réponse dans ces notes.
    static func answer(to question: String, in notes: [Meeting]) -> String? {
        bestMatch(for: question, in: entries(from: notes, people: []), excluding: []).map(\.text)
    }
}

// MARK: - #2 Les engagements bouclés

enum CommitmentLoop {
    static let nudgeKey = "taskNudges"
    static var nudgesEnabled: Bool { defaultOn(nudgeKey) }

    private static let doneMarkers = ["c'est fait", "c est fait", "deja fait", "j'ai fait", "on a fait", "j'ai envoye", "envoye",
                                      "termine", "fini", "regle", "livre", "boucle", "c'est bon pour", "tamamlandi", "yaptim",
                                      "gonderdim", "bitti", "hallettim", "done", "sent", "finished", "completed"]

    struct Completion: Identifiable {
        let task: ActionItem
        let note: Meeting
        let evidence: String
        let time: Double
        var id: UUID { task.id }
    }

    /// Tâches ouvertes des notes précédentes (90 jours) que cette réunion semble avoir terminées.
    static func completions(in meeting: Meeting, notes: [Meeting]) -> [Completion] {
        let segments = meeting.segments.filter { seg in doneMarkers.contains(where: fold(seg.text).contains) }
        guard !segments.isEmpty else { return [] }
        let since = meeting.createdAt.addingTimeInterval(-90 * 86_400)
        var out: [Completion] = []
        for note in notes where note.id != meeting.id && !note.isLocked && note.deletedAt == nil
            && note.createdAt < meeting.createdAt && note.createdAt > since {
            for task in note.actionItems where !task.done {
                let words = AgendaTracker.stems(task.task)
                guard !words.isEmpty else { continue }
                let needed = min(2, words.count)
                if let seg = segments.first(where: { AgendaTracker.stems($0.text).intersection(words).count >= needed }) {
                    out.append(Completion(task: task, note: note, evidence: seg.text, time: seg.start))
                }
            }
        }
        return out
    }

    /// Coche la tâche dans sa note d'origine (et dans Rappels).
    @MainActor
    static func markDone(_ completion: Completion, context: ModelContext) {
        completion.note.actionItems = completion.note.actionItems.map { item in
            var i = item
            if i.id == completion.task.id {
                i.done = true
                RemindersService.shared.setCompleted(i.reminderID, done: true)
            }
            return i
        }
        try? context.save()
    }

    static func isMe(_ owner: String) -> Bool {
        let o = fold(owner).trimmingCharacters(in: .whitespaces)
        if o.isEmpty || ["moi", "me", "ben", "je"].contains(o) { return true }
        let mine = fold(AppSettings.myName).components(separatedBy: " ").first ?? ""
        return !mine.isEmpty && o.components(separatedBy: " ").first == mine
    }

    /// Tâche confiée à quelqu'un d'autre, arrivée (ou passée) à échéance.
    static func needsNudge(_ item: ActionItem) -> Bool {
        guard !item.done, !isMe(item.owner), let due = item.dueDate else { return false }
        return due < Calendar.current.startOfDay(for: Date()).addingTimeInterval(86_400)
    }

    /// Message de relance prêt à envoyer (dans la langue des résumés).
    static func nudgeText(_ item: ActionItem, note: Meeting) -> String {
        let first = item.owner.components(separatedBy: " ").first ?? item.owner
        let date = note.createdAt.formatted(date: .abbreviated, time: .omitted)
        let due = item.due.isEmpty ? "" : item.due
        switch AppSettings.summaryLanguage {
        case .turkish:
            return "Merhaba \(first), « \(item.task) » konusunda durum nedir? (\(date) tarihli « \(note.title) » toplantısında \(due.isEmpty ? "konuşmuştuk" : "\(due) için planlanmıştı")). Teşekkürler!"
        case .english:
            return "Hi \(first), quick check on “\(item.task)”\(due.isEmpty ? "" : " (planned for \(due))") from our “\(note.title)” meeting on \(date). Where are we? Thanks!"
        default:
            return "Bonjour \(first), petit point sur « \(item.task) »\(due.isEmpty ? "" : " (prévu \(due))"), vu lors de « \(note.title) » le \(date). Où en es-tu ? Merci !"
        }
    }

    @MainActor
    static func email(for owner: String) -> String? {
        AppSettings.contactEmails.first { PeopleIndex.matches($0.key, owner) }?.value
    }
}

// MARK: - #3 Briefing du matin et préparation de la prochaine réunion

@MainActor
enum MorningBriefing {
    static let settingKey = "morningBriefing"

    private static func notes() -> [Meeting] {
        var descriptor = FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil && $0.isLocked == false },
                                                  sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 400
        return (try? ModelStore.shared.mainContext.fetch(descriptor)) ?? []
    }

    private struct Upcoming {
        let title: String
        let start: Date
        let people: [String]
        let agenda: Agenda
    }

    /// Réunions restantes (calendrier + réunions préparées) dans les `hours` prochaines heures.
    private static func upcoming(hours: Double) -> [Upcoming] {
        let context = ModelStore.shared.mainContext
        let now = Date()
        let prepared = (try? context.fetch(FetchDescriptor<PreparedMeeting>(predicate: #Predicate { !$0.isTemplate && $0.usedAt == nil }))) ?? []
        var used = Set<UUID>()
        var out: [Upcoming] = []
        for event in CalendarService.shared.upcomingEvents(hours: hours) where event.startDate > now.addingTimeInterval(-15 * 60) {
            let id = event.eventIdentifier ?? ""
            let match = prepared.first { !id.isEmpty && $0.calendarEventID == id }
            if let match { used.insert(match.id) }
            let people = CalendarService.attendees(of: event).components(separatedBy: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            out.append(Upcoming(title: event.title ?? "Réunion", start: event.startDate,
                                people: people.isEmpty ? (match?.participants.map(\.name) ?? []) : people,
                                agenda: match?.agenda ?? Agenda()))
        }
        let limit = now.addingTimeInterval(hours * 3600)
        for p in prepared where !used.contains(p.id) {
            guard let start = p.scheduledAt, start > now.addingTimeInterval(-15 * 60), start < limit else { continue }
            out.append(Upcoming(title: p.title.isEmpty ? "Réunion préparée" : p.title, start: start,
                                people: p.participants.map(\.name), agenda: p.agenda))
        }
        return out.sorted { $0.start < $1.start }
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// Briefing du jour, à lire à voix haute (Siri, AirPods, bouton « Écouter mon briefing »).
    static func text() -> String {
        let all = notes()
        let name = AppSettings.myName.components(separatedBy: " ").first ?? ""
        var parts = ["Bonjour\(name.isEmpty ? "" : " \(name)"). Voici ton briefing du \(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))."]

        let endOfDay = Calendar.current.startOfDay(for: Date()).addingTimeInterval(86_400)
        let today = upcoming(hours: max(1, endOfDay.timeIntervalSinceNow / 3600))
        if today.isEmpty {
            parts.append("Aucune réunion prévue pour le reste de la journée.")
        } else {
            parts.append(today.count == 1 ? "Une réunion aujourd'hui." : "\(today.count) réunions aujourd'hui.")
            for meeting in today.prefix(5) {
                var line = "À \(time(meeting.start)) : \(meeting.title)."
                if !meeting.agenda.isEmpty {
                    line += " Ordre du jour : " + meeting.agenda.items.prefix(3).map(\.title).joined(separator: ", ") + "."
                }
                let waiting = Commitments.open(for: meeting.people, in: all).prefix(2)
                if !waiting.isEmpty {
                    line += " En attente : " + waiting.map { "\($0.task.owner) doit \($0.task.task)" }.joined(separator: " ; ") + "."
                }
                parts.append(line)
            }
        }

        var mine: [String] = [], others: [String] = []
        for note in all {
            for item in note.actionItems where !item.done {
                guard let due = item.dueDate, due < endOfDay else { continue }
                if CommitmentLoop.isMe(item.owner) { mine.append(item.task) } else { others.append("\(item.owner), \(item.task)") }
            }
        }
        if !mine.isEmpty { parts.append("Tes tâches du jour ou en retard : " + mine.prefix(5).joined(separator: " ; ") + ".") }
        if !others.isEmpty { parts.append("À relancer : " + others.prefix(4).joined(separator: " ; ") + ".") }

        let yesterday = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-86_400)
        let decisions = all.filter { $0.createdAt >= yesterday }.flatMap(\.decisions)
        if !decisions.isEmpty { parts.append("Décisions récentes : " + decisions.prefix(3).joined(separator: " ; ") + ".") }
        if mine.isEmpty && others.isEmpty && today.isEmpty { parts.append("Rien d'urgent. Bonne journée !") }
        return parts.joined(separator: "\n")
    }

    /// Préparation de la prochaine réunion (12 h) : ordre du jour, préparation par point,
    /// engagements en attente et ce qui s'est dit la dernière fois.
    static func nextMeetingBrief() -> String {
        guard let next = upcoming(hours: 12).first else { return "Aucune réunion prévue dans les 12 prochaines heures." }
        let all = notes()
        var parts = ["Prochaine réunion : \(next.title), à \(time(next.start))."]
        if !next.people.isEmpty { parts.append("Avec " + next.people.prefix(6).joined(separator: ", ") + ".") }
        if next.agenda.isEmpty {
            parts.append("Pas encore d'ordre du jour.")
        } else {
            for (i, item) in next.agenda.items.prefix(6).enumerated() {
                parts.append("Point \(i + 1) : \(item.title)." + (item.prep.isEmpty ? "" : " \(item.prep)"))
            }
        }
        let waiting = Commitments.open(for: next.people, in: all).prefix(4)
        if !waiting.isEmpty {
            parts.append("Engagements en attente : " + waiting.map { "\($0.task.owner) : \($0.task.task)" }.joined(separator: " ; ") + ".")
        }
        if let last = Commitments.previousMeetings(with: next.people, in: all, limit: 1).first, !last.summary.isEmpty {
            parts.append("La dernière fois (\(last.createdAt.formatted(date: .abbreviated, time: .omitted))) : " + String(last.summary.prefix(400)))
        }
        return parts.joined(separator: "\n")
    }
}
