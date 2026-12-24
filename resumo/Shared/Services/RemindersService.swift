import EventKit
import Foundation

/// Rappels intelligents : les tâches avec une échéance (« rappelle-moi d'appeler Paul
/// jeudi ») deviennent des rappels dans l'app Rappels d'Apple, avec une alerte.
/// Les rappels se synchronisent ensuite sur tous les appareils par iCloud.
@MainActor
final class RemindersService {
    static let shared = RemindersService()
    private let store = EKEventStore()

    var hasAccess: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }

    func requestAccess() async -> Bool {
        if hasAccess { return true }
        return (try? await store.requestFullAccessToReminders()) ?? false
    }

    /// Crée le rappel et renvoie son identifiant.
    func add(_ item: ActionItem, noteTitle: String) async throws -> String {
        guard await requestAccess() else {
            throw ResumoError.aiUnavailable("Autorise Résumo à accéder aux Rappels (Réglages › Confidentialité › Rappels).")
        }
        let reminder = EKReminder(eventStore: store)
        reminder.title = item.task
        var notes = "Depuis Résumo : « \(noteTitle) »"
        if !item.owner.isEmpty { notes += "\nResponsable : \(item.owner)" }
        if !item.due.isEmpty { notes += "\nÉchéance dite : \(item.due)" }
        reminder.notes = notes
        reminder.calendar = store.defaultCalendarForNewReminders()
        if let due = item.dueDate {
            reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
            reminder.addAlarm(EKAlarm(absoluteDate: due))
        }
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    /// Coche / décoche le rappel quand la tâche change dans Résumo.
    func setCompleted(_ reminderID: String?, done: Bool) {
        guard hasAccess, let reminderID, !reminderID.isEmpty,
              let reminder = store.calendarItem(withIdentifier: reminderID) as? EKReminder else { return }
        reminder.isCompleted = done
        try? store.save(reminder, commit: true)
    }

    func remove(_ reminderID: String?) {
        guard hasAccess, let reminderID, !reminderID.isEmpty,
              let reminder = store.calendarItem(withIdentifier: reminderID) as? EKReminder else { return }
        try? store.remove(reminder, commit: true)
    }

    /// Synchro dans l'autre sens (#21) : une tâche cochée dans l'app Rappels est cochée dans Résumo.
    @discardableResult
    func pullCompletion(from notes: [Meeting]) -> Int {
        guard hasAccess else { return 0 }
        var changed = 0
        for note in notes {
            var items = note.actionItems
            var touched = false
            for i in items.indices {
                guard let id = items[i].reminderID, !id.isEmpty,
                      let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { continue }
                if reminder.isCompleted != items[i].done {
                    items[i].done = reminder.isCompleted
                    if reminder.isCompleted { items[i].inProgress = false }
                    touched = true
                    changed += 1
                }
            }
            if touched { note.actionItems = items }
        }
        return changed
    }
}
