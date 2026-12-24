import CloudKit
import CoreData
import CoreSpotlight
import CoreTransferable
import CryptoKit
import CommonCrypto
import Foundation
import Observation
import Security
import SwiftData
import UniformTypeIdentifiers
import UserNotifications

// MARK: - Recherche Spotlight (#22)

/// Les notes deviennent trouvables depuis la recherche de l'iPhone et du Mac.
/// Les notes verrouillées, archivées ou dans la corbeille n'y figurent pas.
enum SpotlightIndex {
    static let domain = "com.munker.resumo.notes"

    static func item(for m: Meeting) -> CSSearchableItem {
        let attrs = CSSearchableItemAttributeSet(contentType: .text)
        attrs.title = m.title.isEmpty ? "Note" : m.title
        attrs.contentDescription = m.summary.isEmpty ? String(m.transcriptText.prefix(300)) : m.summary
        attrs.keywords = m.tags + [m.project, m.category.label].filter { !$0.isEmpty }
        attrs.contentCreationDate = m.createdAt
        attrs.duration = NSNumber(value: m.duration)
        return CSSearchableItem(uniqueIdentifier: m.id.uuidString, domainIdentifier: domain, attributeSet: attrs)
    }

    static func index(_ m: Meeting) {
        if m.isLocked || m.isArchived || m.isDeleted {
            CSSearchableIndex.default().deleteSearchableItems(withIdentifiers: [m.id.uuidString])
        } else {
            CSSearchableIndex.default().indexSearchableItems([item(for: m)])
        }
    }

    /// Réindexe tout (au lancement).
    @MainActor
    static func reindexAll(context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Meeting>())) ?? []
        let visible = all.filter { !$0.isLocked && !$0.isArchived && !$0.isDeleted }
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in
            CSSearchableIndex.default().indexSearchableItems(visible.map(item(for:)))
        }
    }

    /// Identifiant de note d'une activité Spotlight touchée par l'utilisateur.
    static func noteID(from activity: NSUserActivity) -> UUID? {
        guard activity.activityType == CSSearchableItemActionType,
              let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
        return UUID(uuidString: id)
    }
}

// MARK: - Notification « note prête » (bonus)

enum NoteReadyNotifier {
    /// Après le traitement : notification avec le début du résumé (si l'app n'est pas devant les yeux).
    @MainActor
    static func notify(_ m: Meeting) {
        // Seulement pour une note toute récente faite sur cet appareil (pas lors d'un retraitement
        // de nuit ou d'une amélioration par l'IA locale d'une ancienne note).
        guard AppSettings.noteReadyNotification, !m.summary.isEmpty,
              m.sourceDevice == Meeting.currentDevice,
              Date().timeIntervalSince(m.createdAt) < 3 * 3600 + m.duration else { return }
        let content = UNMutableNotificationContent()
        content.title = "Note prête : \(m.title)"
        content.body = m.isLocked ? "Note verrouillée : ouvre Résumo pour la lire." : String(m.summary.prefix(180))
        let open = m.openTaskCount
        if open > 0 && !m.isLocked { content.subtitle = "\(open) tâche\(open > 1 ? "s" : "") à faire" }
        content.userInfo = ["kind": "note", "noteID": m.id.uuidString]
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "note-\(m.id.uuidString)", content: content, trigger: nil))
    }
}

// MARK: - Réglages synchronisés par iCloud (#1)

/// Empreintes vocales, vocabulaire, termes écartés et adresses e-mail partagés entre
/// l'iPhone, l'iPad et le Mac (stockage clé-valeur iCloud, 1 Mo maximum).
@MainActor
enum CloudSettingsSync {
    private static let store = NSUbiquitousKeyValueStore.default
    private static let keys = [SettingsKey.vocabulary, SettingsKey.dismissedTerms, SettingsKey.contactEmails, "voiceprints"]
    private static var started = false

    static func start() {
        guard !started, AppSettings.iCloudSettingsSync else { return }
        started = true
        NotificationCenter.default.addObserver(forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                                               object: store, queue: .main) { _ in
            MainActor.assumeIsolated { pull() }
        }
        store.synchronize()
        pull()
        push()
    }

    /// Fusionne ce qui vient d'iCloud avec ce qui est sur l'appareil.
    static func pull() {
        if let remote = store.string(forKey: SettingsKey.vocabulary) {
            let terms = remote.components(separatedBy: "\n").filter { !$0.isEmpty }
            AppSettings.addToVocabulary(terms)
        }
        if let remote = store.array(forKey: SettingsKey.dismissedTerms) as? [String] {
            AppSettings.dismissedTerms = Array(Set(AppSettings.dismissedTerms + remote))
        }
        if let remote = store.dictionary(forKey: SettingsKey.contactEmails) as? [String: String] {
            AppSettings.contactEmails = AppSettings.contactEmails.merging(remote) { local, _ in local }
        }
        if let remote = store.data(forKey: "voiceprints") {
            VoiceprintStore.merge(remote)
        }
    }

    /// Envoie l'état local vers iCloud (après un changement).
    static func push() {
        guard AppSettings.iCloudSettingsSync else { return }
        store.set(AppSettings.vocabulary.joined(separator: "\n"), forKey: SettingsKey.vocabulary)
        store.set(AppSettings.dismissedTerms, forKey: SettingsKey.dismissedTerms)
        store.set(AppSettings.contactEmails, forKey: SettingsKey.contactEmails)
        if let data = VoiceprintStore.exportData(), data.count < 900_000 { store.set(data, forKey: "voiceprints") }
        store.synchronize()
    }

}

// MARK: - État de la synchronisation iCloud (#3)

/// CloudKit n'est utilisable que si l'app est signée avec l'autorisation iCloud
/// (sinon CKContainer arrête l'app : cas des tests automatiques, build non signé).
enum CloudEntitlement {
    static let available: Bool = {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil),
              let value = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil)
        else { return false }
        return (value as? [String])?.contains("CloudKit") ?? false
        #else
        return true
        #endif
    }()
}

@MainActor
@Observable
final class SyncMonitor {
    static let shared = SyncMonitor()

    struct Event: Identifiable {
        let id = UUID()
        let kind: String
        let date: Date
        let succeeded: Bool
        let error: String?
    }

    var account = "Vérification…"
    var accountOK = false
    var events: [Event] = []
    private var observer: NSObjectProtocol?

    func start() {
        guard observer == nil else { return }
        // SwiftData synchronise via NSPersistentCloudKitContainer : on écoute ses événements.
        observer = NotificationCenter.default.addObserver(forName: NSPersistentCloudKitContainer.eventChangedNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event, event.endDate != nil else { return }
            let kind: String
            switch event.type {
            case .setup: kind = "Préparation"
            case .import: kind = "Réception"
            case .export: kind = "Envoi"
            @unknown default: kind = "Synchro"
            }
            let item = Event(kind: kind, date: event.endDate ?? Date(), succeeded: event.succeeded,
                             error: event.error?.localizedDescription)
            MainActor.assumeIsolated {
                self?.events.insert(item, at: 0)
                if (self?.events.count ?? 0) > 30 { self?.events.removeLast() }
            }
        }
        Task { await refreshAccount() }
    }

    func refreshAccount() async {
        guard CloudEntitlement.available else {
            account = "iCloud non disponible (app non signée)"
            accountOK = false
            return
        }
        let container = CKContainer(identifier: "iCloud.com.munker.resumo")
        do {
            switch try await container.accountStatus() {
            case .available: account = "Compte iCloud connecté"; accountOK = true
            case .noAccount: account = "Aucun compte iCloud sur cet appareil"; accountOK = false
            case .restricted: account = "iCloud restreint (contrôle parental ou profil)"; accountOK = false
            case .temporarilyUnavailable: account = "iCloud momentanément indisponible"; accountOK = false
            default: account = "État iCloud inconnu"; accountOK = false
            }
        } catch {
            account = "iCloud injoignable : \(error.localizedDescription)"
            accountOK = false
        }
    }

    var lastSuccess: Date? { events.first(where: \.succeeded)?.date }
    var lastError: Event? { events.first(where: { !$0.succeeded }) }
}

// MARK: - Sauvegarde chiffrée par mot de passe (#27)

/// Format : « RSMO1 » + sel (16 o) + AES-GCM (nonce + texte chiffré + tag).
/// Clé dérivée du mot de passe par PBKDF2-SHA256 (200 000 itérations).
enum BackupCrypto {
    static let magic = Data("RSMO1".utf8)

    enum CryptoError: LocalizedError {
        case badFormat, badPassword
        var errorDescription: String? {
            switch self {
            case .badFormat: return "Ce fichier n'est pas une sauvegarde Résumo chiffrée."
            case .badPassword: return "Mot de passe incorrect."
            }
        }
    }

    static func key(password: String, salt: Data) -> SymmetricKey {
        var derived = [UInt8](repeating: 0, count: 32)
        let pw = Array(password.utf8)
        _ = salt.withUnsafeBytes { saltPtr in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, pw.count,
                                 saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                 CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &derived, derived.count)
        }
        return SymmetricKey(data: derived)
    }

    static func encrypt(_ data: Data, password: String) throws -> Data {
        var salt = Data(count: 16)
        _ = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        let sealed = try AES.GCM.seal(data, using: key(password: password, salt: salt))
        guard let combined = sealed.combined else { throw CryptoError.badFormat }
        return magic + salt + combined
    }

    static func decrypt(_ data: Data, password: String) throws -> Data {
        guard data.count > magic.count + 16 + 28, data.prefix(magic.count) == magic else { throw CryptoError.badFormat }
        let salt = data.dropFirst(magic.count).prefix(16)
        let body = data.dropFirst(magic.count + 16)
        do {
            let box = try AES.GCM.SealedBox(combined: body)
            return try AES.GCM.open(box, using: key(password: password, salt: Data(salt)))
        } catch {
            throw CryptoError.badPassword
        }
    }
}

/// Fichier de sauvegarde chiffrée, créé au moment du partage.
struct EncryptedBackupExport: Transferable {
    let json: Data
    let password: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { item in
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("Résumo-sauvegarde-\(Date().formatted(.iso8601.year().month().day())).resumo")
            try BackupCrypto.encrypt(item.json, password: item.password).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
