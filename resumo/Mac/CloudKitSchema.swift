import CoreData
import Foundation
import SwiftData

/// Crée dans iCloud (environnement Développement) tous les types et champs des modèles,
/// avec la méthode prévue par Apple (`initializeCloudKitSchema`), sans laisser de données.
/// Lancement : Resumo -initCloudKitSchema  (résultat dans /tmp/resumo-schema.log).
/// Ensuite, « Deploy Schema Changes » dans la console CloudKit envoie le schéma en Production.
enum CloudKitSchemaSetup {
    static let argument = "-initCloudKitSchema"

    static func runIfRequested() {
        guard CommandLine.arguments.contains(argument) else { return }
        // Hors du fil principal : CloudKit doit pouvoir répondre pendant l'attente.
        Thread.detachNewThread { run() }
    }

    private static func run() {
        var log = "Résumo — initialisation du schéma CloudKit \(Date())\n"
        defer {
            try? log.write(toFile: "/tmp/resumo-schema.log", atomically: true, encoding: .utf8)
            exit(0)
        }
        autoreleasepool {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("schema-\(UUID().uuidString).store")
            let description = NSPersistentStoreDescription(url: url)
            description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: "iCloud.com.munker.resumo")
            description.shouldAddStoreAsynchronously = false
            guard let model = NSManagedObjectModel.makeManagedObjectModel(for: [Meeting.self, Folder.self, PreparedMeeting.self]) else {
                log += "ÉCHEC : modèle introuvable\n"
                return
            }
            let container = NSPersistentCloudKitContainer(name: "Resumo", managedObjectModel: model)
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            if let loadError { log += "ÉCHEC du chargement : \(loadError)\n"; return }
            do {
                try container.initializeCloudKitSchema(options: [])
                log += "OK : schéma créé (\(model.entities.map { $0.name ?? "?" }.joined(separator: ", ")))\n"
            } catch {
                log += "ÉCHEC : \(error)\n"
            }
            for store in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(store)
            }
            try? FileManager.default.removeItem(at: url)
        }
    }
}
