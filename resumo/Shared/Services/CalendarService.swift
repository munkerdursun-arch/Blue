import EventKit
import SwiftData
import Foundation
import UserNotifications

/// Lecture du calendrier : rappel au début des réunions, titre et participants
/// repris automatiquement quand on lance un enregistrement.
@MainActor
final class CalendarService {
    static let shared = CalendarService()
    private let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    func requestAccess() async -> Bool {
        if hasAccess { return true }
        return (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Réunion en cours (commencée il y a moins d'1 h, ou qui commence dans 10 min).
    func currentEvent() -> EKEvent? {
        guard hasAccess else { return nil }
        let now = Date()
        let predicate = store.predicateForEvents(withStart: now.addingTimeInterval(-3600),
                                                 end: now.addingTimeInterval(600), calendars: nil)
        return store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .min { abs($0.startDate.timeIntervalSince(now)) < abs($1.startDate.timeIntervalSince(now)) }
    }

    /// Description de l'invitation (souvent l'ordre du jour), vide si aucune.
    func notes(forEventID id: String) -> String {
        guard hasAccess, !id.isEmpty, let event = store.event(withIdentifier: id) else { return "" }
        return event.notes ?? ""
    }

    /// Adresses e-mail des invités d'une réunion du calendrier (pour envoyer le compte rendu).
    func emails(forEventID id: String) -> [String: String] {
        guard hasAccess, !id.isEmpty, let event = store.event(withIdentifier: id) else { return [:] }
        var out: [String: String] = [:]
        for attendee in event.attendees ?? [] where !attendee.isCurrentUser {
            let url = attendee.url.absoluteString
            guard url.lowercased().hasPrefix("mailto:") else { continue }
            let email = String(url.dropFirst(7))
            out[attendee.name ?? email] = email
        }
        return out
    }

    /// Crée la réunion de suivi dans le calendrier par défaut.
    func createEvent(title: String, start: Date, minutes: Int, notes: String) async throws {
        guard await requestAccess() else { throw ResumoError.aiUnavailable("Accès au calendrier refusé (Réglages › Confidentialité › Calendriers).") }
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = start.addingTimeInterval(Double(minutes) * 60)
        event.notes = notes
        event.calendar = store.defaultCalendarForNewEvents
        event.addAlarm(EKAlarm(relativeOffset: -15 * 60))
        try store.save(event, span: .thisEvent)
    }

    func upcomingEvents(hours: Double = 24) -> [EKEvent] {
        guard hasAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(hours * 3600), calendars: nil)
        return store.events(matching: predicate).filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
    }

    static func attendees(of event: EKEvent) -> String {
        (event.attendees ?? []).compactMap { $0.name }.joined(separator: ", ")
    }

    /// Programme un rappel 15 minutes avant chaque réunion des prochaines 24 h, avec un bouton
    /// « Enregistrer », et la notification « Ta semaine » du vendredi.
    /// (iOS limite à 64 notifications en attente : on en programme 30 au maximum.)
    func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("cal-") || $0.hasPrefix("prep-") || $0.hasPrefix("due-") || $0 == "week-review" || $0 == "briefing" })
        await schedulePreparedReminders(center: center)
        await scheduleTaskReminders(center: center)

        if AppSettings.weeklyReview {
            let content = UNMutableNotificationContent()
            content.title = "Ta semaine est prête"
            content.body = "Sujets, décisions, une idée à reprendre et ce qui t'attend."
            // Chiffres de la semaine en cours (mis à jour à chaque ouverture de l'app).
            if let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date()) {
                let all = (try? ModelStore.shared.mainContext.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
                let notes = all.filter { week.contains($0.createdAt) }
                if !notes.isEmpty {
                    let decisions = notes.reduce(0) { $0 + $1.decisions.count }
                    let open = notes.reduce(0) { $0 + $1.openTaskCount }
                    let hours = notes.reduce(0) { $0 + $1.duration } / 3600
                    content.body = "\(notes.count) note\(notes.count > 1 ? "s" : ""), \(String(format: "%.1f", hours)) h enregistrées, \(decisions) décision\(decisions > 1 ? "s" : ""), \(open) tâche\(open > 1 ? "s" : "") ouverte\(open > 1 ? "s" : ""). Touche pour le bilan."
                }
            }
            content.sound = .default
            content.userInfo = ["kind": "week"]
            var comps = DateComponents()
            comps.weekday = 6   // vendredi
            comps.hour = 17
            comps.minute = 0
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: "week-review", content: content, trigger: trigger))
        }

        guard AppSettings.calendarReminders, hasAccess else { return }
        let now = Date()
        let notes = (try? ModelStore.shared.mainContext.fetch(FetchDescriptor<Meeting>(
            predicate: #Predicate { $0.deletedAt == nil }, sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))) ?? []
        for event in upcomingEvents().prefix(30) {
            let fireDate = event.startDate.addingTimeInterval(-15 * 60)
            guard fireDate > now.addingTimeInterval(5) else { continue }
            let content = UNMutableNotificationContent()
            content.title = event.title ?? "Réunion"
            content.body = "Commence dans 15 minutes (\(event.startDate.formatted(date: .omitted, time: .shortened))). Touche « Enregistrer » au moment venu."
            // Engagements encore ouverts des participants (bonus) : à avoir en tête avant d'entrer.
            let people = Self.attendees(of: event).components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let open = Commitments.open(for: people, in: notes).filter { !$0.note.isLocked }.prefix(3)
            if !open.isEmpty {
                content.body += "\nEn attente : " + open.map { "\($0.task.owner) – \($0.task.task)" }.joined(separator: " ; ")
            }
            // Réunion préparée : l'ordre du jour dans le rappel, et « Enregistrer » démarre avec lui.
            let prepared = AgendaStore.prepared(forEvent: event.eventIdentifier ?? "", ModelStore.shared.mainContext)
            if let prepared, !prepared.agenda.isEmpty {
                content.body += "\nOrdre du jour : " + prepared.agenda.items.prefix(4).enumerated().map { "\($0.offset + 1). \($0.element.title)" }.joined(separator: " · ")
            }
            content.sound = .default
            content.categoryIdentifier = NotificationService.meetingCategory
            content.userInfo = [
                "preparedID": prepared?.id.uuidString ?? "",
                "kind": "calendar",
                "title": event.title ?? "",
                "attendees": Self.attendees(of: event),
                "eventID": event.eventIdentifier ?? "",
            ]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let id = "cal-\(event.eventIdentifier ?? UUID().uuidString)-\(Int(event.startDate.timeIntervalSince1970))"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }

    /// Rappel 15 min avant une réunion préparée qui n'est pas dans le calendrier (avec son ordre du jour).
    private func schedulePreparedReminders(center: UNUserNotificationCenter) async {
        let now = Date()
        let prepared = (try? ModelStore.shared.mainContext.fetch(FetchDescriptor<PreparedMeeting>(
            predicate: #Predicate { !$0.isTemplate && $0.usedAt == nil }))) ?? []
        for item in prepared where item.calendarEventID.isEmpty {
            guard let start = item.scheduledAt else { continue }
            let fireDate = start.addingTimeInterval(-15 * 60)
            guard fireDate > now.addingTimeInterval(5) else { continue }
            let content = UNMutableNotificationContent()
            content.title = item.title.isEmpty ? "Réunion préparée" : item.title
            content.body = "Commence dans 15 minutes (\(start.formatted(date: .omitted, time: .shortened)))."
            let agenda = item.agenda
            if !agenda.isEmpty {
                content.body += "\nOrdre du jour : " + agenda.items.prefix(4).enumerated().map { "\($0.offset + 1). \($0.element.title)" }.joined(separator: " · ")
            }
            content.sound = .default
            content.categoryIdentifier = NotificationService.meetingCategory
            content.userInfo = ["kind": "prepared", "preparedID": item.id.uuidString]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: "prep-\(item.id.uuidString)", content: content, trigger: trigger))
        }
    }

    /// Le jour de l'échéance à 9 h : « À faire aujourd'hui » (mes tâches) ou « Relance à envoyer » (les autres).
    /// Et, si activé, le briefing du matin chaque jour à 7 h 45.
    private func scheduleTaskReminders(center: UNUserNotificationCenter) async {
        if UserDefaults.standard.bool(forKey: MorningBriefing.settingKey) {
            let content = UNMutableNotificationContent()
            content.title = "Ton briefing du jour"
            content.body = "Réunions, ordres du jour, tâches et relances. Touche pour l'écouter."
            content.sound = .default
            content.userInfo = ["kind": "briefing"]
            var comps = DateComponents()
            comps.hour = 7
            comps.minute = 45
            try? await center.add(UNNotificationRequest(identifier: "briefing", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)))
        }
        guard CommitmentLoop.nudgesEnabled else { return }
        let now = Date()
        let horizon = now.addingTimeInterval(14 * 86_400)
        let notes = (try? ModelStore.shared.mainContext.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt == nil }))) ?? []
        var items: [(ActionItem, Meeting, Date)] = []
        for note in notes where !note.isLocked {
            for item in note.actionItems where !item.done {
                guard let due = item.dueDate else { continue }
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: due)
                comps.hour = 9
                guard let fire = Calendar.current.date(from: comps), fire > now, fire < horizon else { continue }
                items.append((item, note, fire))
            }
        }
        // Les notifications en attente sont limitées par iOS : les 20 plus proches.
        for (item, note, fire) in items.sorted(by: { $0.2 < $1.2 }).prefix(20) {
            let content = UNMutableNotificationContent()
            let mine = CommitmentLoop.isMe(item.owner)
            content.title = mine ? "À faire aujourd'hui" : "Relance à envoyer"
            content.body = mine ? "\(item.task) (« \(note.title) »)"
                                : "\(item.owner) : \(item.task). Le message de relance est prêt dans Tâches."
            content.sound = .default
            content.userInfo = ["kind": "note", "noteID": note.id.uuidString]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "due-\(item.id.uuidString)", content: content,
                                                        trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
}
