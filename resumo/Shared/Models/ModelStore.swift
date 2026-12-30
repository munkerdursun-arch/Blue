import Foundation
import SwiftData

/// Base de données locale + synchronisation iCloud privée (CloudKit).
enum ModelStore {
    static let shared: ModelContainer = make()

    private static func make() -> ModelContainer {
        let schema = Schema([Meeting.self, Folder.self, PreparedMeeting.self])
        do {
            // .automatic : utilise le conteneur iCloud déclaré dans les entitlements.
            let config = ModelConfiguration(schema: schema, cloudKitDatabase: .automatic)
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Sans iCloud (pas connecté, profil de signature incomplet…) : base locale.
            print("Résumo : iCloud indisponible, base locale. \(error)")
            let local = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
            do {
                return try ModelContainer(for: schema, configurations: [local])
            } catch {
                fatalError("Impossible de créer la base locale : \(error)")
            }
        }
    }
}
