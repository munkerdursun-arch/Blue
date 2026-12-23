import Foundation
import IOKit.ps
import SwiftData

/// Traitement de nuit (#16) : entre 22 h et 7 h, si le Mac est branché sur secteur, l'IA locale
/// améliore toutes les notes de l'iPhone (résumés, tâches, projets) pendant que tu dors.
/// Vérifié toutes les 20 minutes ; rien ne se passe pendant un enregistrement.
@MainActor
final class NightWorker {
    static let shared = NightWorker()
    private var task: Task<Void, Never>?
    private var activity: NSObjectProtocol?

    func start(context: ModelContext) {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                if AppSettings.nightProcessing, Self.isNight, Self.onPower, !RecordingController.shared.isBusy {
                    // Empêche la mise en veille de l'app (App Nap) pendant le travail.
                    self?.activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                                           reason: "Résumo : traitement de nuit")
                    await MeetingProcessor.improveWithLocalAI(context: context, everything: true)
                    if let activity = self?.activity { ProcessInfo.processInfo.endActivity(activity) }
                    self?.activity = nil
                }
                try? await Task.sleep(for: .seconds(20 * 60))
            }
        }
    }

    static var isNight: Bool {
        let hour = Calendar.current.component(.hour, from: Date())
        return hour >= 22 || hour < 7
    }

    /// true si le Mac est sur secteur (ou sans batterie).
    static var onPower: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return true }
        return type == kIOPMACPowerKey
    }
}
