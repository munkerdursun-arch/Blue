import AVFoundation
import CloudKit
import EventKit
import FoundationModels
import LocalAuthentication
import Speech
import SwiftUI
import UserNotifications

/// Assistant de configuration (#5) : vérifie chaque autorisation et chaque moteur,
/// dit ce qui manque et propose le bouton qui règle le problème.
struct SetupAssistantView: View {
    struct Step: Identifiable {
        let id: String
        let title: String
        let why: String
        var state: Status = .checking
        var detail: String = ""
        enum Status { case checking, ok, missing, optional }
    }

    @State private var steps: [Step] = []
    @State private var running = false
    @State private var aiHelp: String?
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                let done = steps.filter { $0.state == .ok }.count
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(done) / \(steps.count) prêts").font(.title2.weight(.bold))
                    ProgressView(value: Double(done), total: Double(max(steps.count, 1))).tint(.green)
                    Text("Tout est vérifié sur l'appareil ; rien n'est envoyé.").font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            Section {
                ForEach(steps, id: \.id) { step in
                    HStack(alignment: .top, spacing: 12) {
                        icon(step.state).font(.title3).frame(width: 26)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(step.title).font(.body.weight(.medium))
                            Text(step.why).font(.caption).foregroundStyle(.secondary)
                            if !step.detail.isEmpty { Text(step.detail).font(.caption).foregroundStyle(step.state == .ok ? Color.secondary : Color.orange) }
                        }
                        Spacer()
                        if step.state == .missing {
                            Button(step.id == "ai" ? "Comment faire" : "Régler") { Task { await fix(step.id) } }
                                .buttonStyle(.borderedProminent).tint(Theme.accent).controlSize(.small)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .padding(.vertical, 3)
                }
            }
            Section {
                Button(running ? "Vérification…" : "Tout revérifier") { Task { await checkAll() } }.disabled(running)
            }
        }
        .navigationTitle("Assistant de configuration")
        .task { await checkAll() }
        .alert("IA pour les résumés", isPresented: Binding(get: { aiHelp != nil }, set: { if !$0 { aiHelp = nil } })) {
            #if os(macOS)
            Button("Télécharger Ollama") { openURL(URL(string: "https://ollama.com/download")!) }
            #endif
            Button("OK", role: .cancel) {}
        } message: {
            Text(aiHelp ?? "")
        }
    }

    @ViewBuilder private func icon(_ state: Step.Status) -> some View {
        switch state {
        case .checking: ProgressView().controlSize(.small)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .missing: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .optional: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }

    // MARK: - Vérifications

    private func checkAll() async {
        running = true
        defer { running = false }
        var list: [Step] = [
            Step(id: "mic", title: "Micro", why: "Indispensable pour enregistrer."),
            Step(id: "speech", title: "Reconnaissance vocale", why: "Transcription Apple sur l'appareil (sinon Whisper)."),
            Step(id: "notif", title: "Notifications", why: "Rappels de réunion, note prête, bilan du vendredi."),
            Step(id: "calendar", title: "Calendrier", why: "Titre et participants des réunions, enregistrements programmés."),
            Step(id: "reminders", title: "Rappels", why: "Les tâches datées deviennent des rappels."),
            Step(id: "icloud", title: "iCloud", why: "Synchronisation des notes entre tes appareils."),
            Step(id: "ai", title: "IA pour les résumés", why: "Apple Intelligence ou Ollama sur le Mac."),
            Step(id: "faceid", title: "Face ID / Touch ID", why: "Verrouiller les notes sensibles (facultatif)."),
        ]
        steps = list

        func set(_ id: String, _ state: Step.Status, _ detail: String = "") {
            if let i = list.firstIndex(where: { $0.id == id }) { list[i].state = state; list[i].detail = detail }
            steps = list
        }

        // Micro
        #if os(iOS)
        let mic = AVAudioApplication.shared.recordPermission
        set("mic", mic == .granted ? .ok : .missing, mic == .denied ? "Refusé : à autoriser dans Réglages." : "")
        #else
        let mic = AVCaptureDevice.authorizationStatus(for: .audio)
        set("mic", mic == .authorized ? .ok : .missing, mic == .denied ? "Refusé : Réglages Système › Confidentialité › Micro." : "")
        #endif

        let speech = SFSpeechRecognizer.authorizationStatus()
        set("speech", speech == .authorized ? .ok : .missing, speech == .denied ? "Refusé : Whisper sera utilisé à la place." : "")

        let notif = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        set("notif", notif == .authorized || notif == .provisional ? .ok : .missing)

        set("calendar", EKEventStore.authorizationStatus(for: .event) == .fullAccess ? .ok : .missing)
        set("reminders", EKEventStore.authorizationStatus(for: .reminder) == .fullAccess ? .ok : .missing)

        if !CloudEntitlement.available {
            set("icloud", .missing, "Cette version de l'app n'est pas signée pour iCloud.")
        } else { do {
            let status = try await CKContainer(identifier: "iCloud.com.munker.resumo").accountStatus()
            set("icloud", status == .available ? .ok : .missing, status == .available ? "" : "Connecte-toi à iCloud dans les Réglages.")
        } catch {
            set("icloud", .missing, error.localizedDescription)
        } }

        #if os(macOS)
        _ = await LocalLLM.refresh()
        #endif
        if let reason = Summarizer.unavailableReason { set("ai", .missing, reason) } else { set("ai", .ok, Summarizer.engineName) }

        var error: NSError?
        let canBio = LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        set("faceid", canBio ? .ok : .optional, canBio ? "" : "Non disponible sur cet appareil : le code sera demandé.")
    }

    private func fix(_ id: String) async {
        switch id {
        case "mic":
            #if os(iOS)
            if AVAudioApplication.shared.recordPermission == .undetermined {
                _ = await AVAudioApplication.requestRecordPermission()
            } else { openSettings() }
            #else
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            } else { openSettings(privacy: "Privacy_Microphone") }
            #endif
        case "speech":
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                _ = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
            } else { openSettings(privacy: "Privacy_SpeechRecognition") }
        case "notif":
            await NotificationService.shared.requestAuthorization()
            if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied { openSettings() }
        case "calendar":
            if !(await CalendarService.shared.requestAccess()) { openSettings(privacy: "Privacy_Calendars") }
        case "reminders":
            if !(await RemindersService.shared.requestAccess()) { openSettings(privacy: "Privacy_Reminders") }
        case "icloud", "faceid":
            openSettings()
        case "ai":
            // Apple ne permet pas d'ouvrir la page Apple Intelligence des Réglages depuis une app :
            // on explique la marche à suivre selon la raison exacte.
            aiHelp = Self.aiInstructions()
            return
        default: break
        }
        await checkAll()
    }

    static func aiInstructions() -> String {
        #if os(macOS)
        let settings = "Menu  › Réglages Système › Apple Intelligence et Siri"
        let other = "\n\nAutre possibilité sur Mac : installer Ollama, puis dans le Terminal : ollama pull gemma4:12b"
        #else
        let settings = "Réglages › Apple Intelligence et Siri"
        let other = ""
        #endif
        switch SystemLanguageModel.default.availability {
        case .available:
            return "Apple Intelligence est prêt : rien à faire."
        case .unavailable(.appleIntelligenceNotEnabled):
            return "1. Ouvre \(settings).\n2. Active Apple Intelligence.\n3. Laisse l'appareil en Wi-Fi et en charge : le modèle se télécharge (plusieurs Go, parfois plus d'une heure).\n4. Reviens ici et touche « Tout revérifier »." + other
        case .unavailable(.modelNotReady):
            return "Apple Intelligence est activé mais son modèle se télécharge encore.\nLaisse l'appareil en Wi-Fi et en charge, avec assez d'espace libre, puis touche « Tout revérifier » plus tard." + other
        case .unavailable(.deviceNotEligible):
            #if os(macOS)
            return "Ce Mac ne gère pas Apple Intelligence. Installe Ollama pour avoir les résumés sur ce Mac." + other
            #else
            return "Cet iPhone ne gère pas Apple Intelligence (il faut un iPhone 15 Pro ou plus récent). La transcription fonctionne ; si Résumo est ouvert sur un Mac (même compte iCloud) avec Ollama, il y fera les résumés des notes des 14 derniers jours."
            #endif
        default:
            return "Vérifie que \(settings) est activé, que la langue de l'appareil et de Siri est prise en charge, puis réessaie." + other
        }
    }

    private func openSettings(privacy: String = "") {
        #if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        #else
        let anchor = privacy.isEmpty ? "" : "?\(privacy)"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security\(anchor)") { openURL(url) }
        #endif
    }
}
