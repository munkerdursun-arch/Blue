import Foundation
import UserNotifications

/// Notifications : rappels du calendrier et (sur Mac) détection automatique des visios.
/// L'action « Enregistrer » lance l'enregistrement avec le titre de la réunion.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    static let meetingCategory = "MEETING"
    static let recordAction = "RECORD"

    func setUp() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let record = UNNotificationAction(identifier: Self.recordAction, title: "Enregistrer", options: [.foreground])
        let category = UNNotificationCategory(identifier: Self.meetingCategory, actions: [record], intentIdentifiers: [])
        center.setNotificationCategories([category])
    }

    func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    /// Notification immédiate (ex. « Visio détectée », « Texte copié »).
    func notify(title: String, body: String, userInfo: [String: String] = [:], actionable: Bool = false) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.userInfo = userInfo
        if actionable { content.categoryIdentifier = Self.meetingCategory }
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // Afficher la bannière même quand l'appli est au premier plan.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        let kind = info["kind"] as? String ?? ""
        if kind == "week" {
            await MainActor.run { PendingAction.set(.weekReview) }
            return
        }
        if kind == "briefing" {
            await MainActor.run { PendingAction.set(.briefing) }
            return
        }
        if kind == "note", let id = (info["noteID"] as? String).flatMap(UUID.init(uuidString:)) {
            await MainActor.run { AppRouter.shared.openNoteID = id }
            return
        }
        // Réunion préparée : « Enregistrer » démarre avec son ordre du jour.
        if let prepared = (info["preparedID"] as? String).flatMap(UUID.init(uuidString:)) {
            if response.actionIdentifier == Self.recordAction { await RecordingController.shared.startPrepared(id: prepared) }
            return
        }
        if kind == "prepared" { return }
        // Rappel 15 min avant : seul le bouton « Enregistrer » lance l'enregistrement
        // (toucher la notification ouvre simplement l'appli).
        if kind == "calendar", response.actionIdentifier != Self.recordAction { return }
        guard response.notification.request.content.categoryIdentifier == Self.meetingCategory,
              response.actionIdentifier == Self.recordAction
                || response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        let title = info["title"] as? String ?? ""
        let attendees = info["attendees"] as? String ?? ""
        let eventID = info["eventID"] as? String ?? ""
        await RecordingController.shared.start(title: title, attendees: attendees, calendarEventID: eventID)
    }
}
