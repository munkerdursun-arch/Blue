import Foundation
import SwiftData
import WatchConnectivity

/// Lien avec l'app Apple Watch (#4) : reçoit les enregistrements faits sur la montre (importés
/// comme des notes) et les commandes « Marquer » / « Terminer » pendant un enregistrement sur l'iPhone.
@MainActor
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Indique à la montre si l'iPhone enregistre (pour afficher Marquer / Terminer).
    func publish(recording: Bool) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isPaired else { return }
        var context: [String: Any] = ["recording": recording]
        if let point = RecordingController.shared.agendaPointTitle {
            context["point"] = point
            context["pointLabel"] = RecordingController.shared.agendaPointLabel ?? ""
        }
        if let hint = LiveCopilot.shared.latest {
            context["hint"] = hint.title + " — " + String(hint.detail.prefix(140))
            context["hintID"] = hint.id.uuidString
        }
        try? WCSession.default.updateApplicationContext(context)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let action = message["action"] as? String
        Task { @MainActor in
            switch action {
            case "mark": RecordingController.shared.addHighlight()
            case "stop": await RecordingController.shared.stop()
            case "next": RecordingController.shared.nextAgendaItem()
            default: break
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // Le fichier reçu est supprimé au retour de cette méthode : on le copie d'abord.
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("montre-\(UUID().uuidString).m4a")
        guard (try? FileManager.default.copyItem(at: file.fileURL, to: copy)) != nil else { return }
        let highlights = file.metadata?["highlights"] as? [Double] ?? []
        let created = (file.metadata?["createdAt"] as? Double).map { Date(timeIntervalSince1970: $0) }
        Task { @MainActor in
            let context = ModelStore.shared.mainContext
            await MeetingProcessor.importFile(copy, language: AppSettings.meetingLanguage, context: context) { note in
                if let created { note.createdAt = created }
                note.title = RecordingController.defaultTitle(for: note.createdAt) + " (montre)"
                note.autoTitle = true
                note.highlights = highlights
                note.sourceDevice = "Apple Watch"
            }
            try? FileManager.default.removeItem(at: copy)
        }
    }
}
