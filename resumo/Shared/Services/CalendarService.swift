import EventKit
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

    func upcomingEvents(hours: Double = 24) -> [EKEvent] {
        guard hasAccess else { return [] }
        let predicate = store.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(hours * 3600), calendars: nil)
        return store.events(matching: predicate).filter { !$0.isAllDay }.sorted { $0.startDate < $1.startDate }
    }

    static func attendees(of event: EKEvent) -> String {
        (event.attendees ?? []).compactMap { $0.name }.joined(separator: ", ")
    }

    /// Programme une notification au début de chaque réunion des prochaines 24 h.
    /// (iOS limite à 64 notifications en attente : on en programme 30 au maximum.)
    func scheduleReminders() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix("cal-") })

        guard AppSettings.calendarReminders, hasAccess else { return }
        for event in upcomingEvents().prefix(30) {
            let content = UNMutableNotificationContent()
            content.title = event.title ?? "Réunion"
            content.body = "La réunion commence. Toucher pour enregistrer avec Résumo."
            content.sound = .default
            content.categoryIdentifier = NotificationService.meetingCategory
            content.userInfo = [
                "title": event.title ?? "",
                "attendees": Self.attendees(of: event),
                "eventID": event.eventIdentifier ?? "",
            ]
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: event.startDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let id = "cal-\(event.eventIdentifier ?? UUID().uuidString)-\(Int(event.startDate.timeIntervalSince1970))"
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
    }
}
