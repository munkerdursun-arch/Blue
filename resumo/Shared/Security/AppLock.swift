import Foundation
import LocalAuthentication
import Observation
import SwiftUI

/// Verrouillage par Face ID / Touch ID / code de l'appareil.
/// - App entière (réglage « Verrouiller Résumo ») : demandé à l'ouverture et au retour après 1 min.
/// - Note par note (« Verrouiller (Face ID) ») : demandé à chaque ouverture de la note.
/// Une note déverrouillée reste ouverte tant que l'app n'est pas quittée plus d'une minute.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    private(set) var isAppUnlocked = false
    private(set) var unlockedNotes: Set<UUID> = []
    private var backgroundAt: Date?

    var needsAppUnlock: Bool { AppSettings.appLock && !isAppUnlocked }

    /// Demande Face ID (ou le code). Renvoie true si l'utilisateur est authentifié.
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = "Saisir le code"
        var error: NSError?
        // .deviceOwnerAuthentication : biométrie, sinon code / mot de passe de la session.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Aucun code configuré sur l'appareil : on ne bloque pas l'utilisateur hors de ses notes.
            return true
        }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    func unlockApp() async {
        if await Self.authenticate(reason: "Déverrouiller Résumo") { isAppUnlocked = true }
    }

    func unlock(_ note: Meeting) async -> Bool {
        if !note.isLocked || unlockedNotes.contains(note.id) { return true }
        if await Self.authenticate(reason: "Ouvrir la note « \(note.title.isEmpty ? "Sans titre" : note.title) »") {
            unlockedNotes.insert(note.id)
            return true
        }
        return false
    }

    func isReadable(_ note: Meeting) -> Bool { !note.isLocked || unlockedNotes.contains(note.id) }

    /// À appeler quand l'app passe en arrière-plan / revient.
    /// Au-delà d'une minute d'absence, l'app et les notes verrouillées le redeviennent.
    func didEnterBackground() { if backgroundAt == nil { backgroundAt = Date() } }
    func willEnterForeground() {
        if let at = backgroundAt, Date().timeIntervalSince(at) > 60 {
            isAppUnlocked = false
            unlockedNotes = []
        }
        backgroundAt = nil
    }
}

/// Écran affiché par-dessus l'app tant qu'elle est verrouillée.
struct LockScreen: View {
    var lock = AppLock.shared

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.fill").font(.system(size: 44)).foregroundStyle(Theme.accent)
            Text("Résumo est verrouillé").font(.title2.weight(.bold))
            Text("Tes notes sont protégées par Face ID ou le code de l'appareil.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { Task { await lock.unlockApp() } } label: {
                Label("Déverrouiller", systemImage: "faceid").frame(maxWidth: 260)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .task { await lock.unlockApp() }
    }
}

/// Contenu d'une note verrouillée, tant qu'elle n'a pas été ouverte avec Face ID.
struct LockedNotePlaceholder: View {
    let meeting: Meeting
    var lock = AppLock.shared

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.fill").font(.system(size: 36)).foregroundStyle(.secondary)
            Text("Note verrouillée").font(.title3.weight(.semibold))
            Button { Task { _ = await lock.unlock(meeting) } } label: {
                Label("Ouvrir avec Face ID", systemImage: "faceid")
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 300)
        .task { _ = await lock.unlock(meeting) }
    }
}
