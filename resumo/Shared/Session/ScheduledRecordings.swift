import EventKit
import Foundation
import UserNotifications

/// Enregistrements programmés (#19) : choisis une réunion du calendrier, et Résumo s'en occupe.
/// - Mac : l'enregistrement démarre et s'arrête tout seul aux heures du rendez-vous.
/// - iPhone : iOS interdit d'ouvrir le micro sans action de l'utilisateur ; une notification
///   « Enregistrer » arrive à l'heure exacte, et l'arrêt se fait seul à la fin prévue.
@MainActor
enum ScheduledRecordings {
    struct Item: Codable, Hashable, Identifiable {
        var id: String { eventID + "\(Int(start.timeIntervalSince1970))" }
        var eventID: String
        var title: String
        var attendees: String
        var start: Date
        var end: Date
    }

    private static let key = "scheduledRecordings"

    static var all: [Item] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let items = try? JSONDecoder().decode([Item].self, from: data) else { return [] }
            return items.filter { $0.end > Date() }.sorted { $0.start < $1.start }
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }

    static func isScheduled(eventID: String, start: Date) -> Bool {
        all.contains { $0.eventID == eventID && abs($0.start.timeIntervalSince(start)) < 60 }
    }

    static func schedule(_ info: EKEventInfo) {
        guard !isScheduled(eventID: info.eventID, start: info.start) else { return }
        let item = Item(eventID: info.eventID, title: info.title, attendees: info.attendees, start: info.start, end: info.end)
        all = all + [item]
        #if os(iOS)
        let content = UNMutableNotificationContent()
        content.title = "C'est l'heure : \(item.title)"
        content.body = "Touche « Enregistrer » pour lancer l'enregistrement programmé."
        content.sound = .default
        content.categoryIdentifier = NotificationService.meetingCategory
        content.userInfo = ["kind": "scheduled", "title": item.title, "attendees": item.attendees, "eventID": item.eventID]
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: item.start)
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: "sched-\(item.id)", content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        #endif
    }

    static func unschedule(_ item: Item) {
        all = all.filter { $0 != item }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["sched-\(item.id)"])
    }

    private static var timer: Task<Void, Never>?
    private static var startedByScheduler: Item?

    /// Vérifie toutes les 20 s s'il faut démarrer ou arrêter un enregistrement programmé.
    static func startMonitoring() {
        guard timer == nil else { return }
        timer = Task { @MainActor in
            while !Task.isCancelled {
                tick()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private static func tick() {
        let recorder = RecordingController.shared
        let now = Date()
        // Arrêt automatique à la fin prévue (+ 2 min de marge), seulement s'il a été lancé ici.
        if let current = startedByScheduler, recorder.isRecording, now > current.end.addingTimeInterval(120) {
            startedByScheduler = nil
            Task { await recorder.stop() }
            return
        }
        #if os(macOS)
        guard !recorder.isBusy, let due = all.first(where: { $0.start <= now && $0.start > now.addingTimeInterval(-300) }) else { return }
        unschedule(due)
        startedByScheduler = due
        Task { await recorder.start(title: due.title, attendees: due.attendees, calendarEventID: due.eventID) }
        #else
        // iPhone : l'enregistrement lancé depuis la notification s'arrête seul à la fin prévue.
        if recorder.isRecording, startedByScheduler == nil,
           let match = all.first(where: { $0.eventID == recorder.calendarEventID && $0.start <= now }) {
            startedByScheduler = match
            unschedule(match)
        }
        #endif
    }
}
