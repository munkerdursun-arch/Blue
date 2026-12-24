import SwiftData
import SwiftUI

/// Corbeille : notes supprimées depuis moins de 30 jours, restaurables.
struct TrashView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt != nil }, sort: \Meeting.createdAt, order: .reverse)
    private var trashed: [Meeting]
    @State private var confirmEmpty = false

    var body: some View {
        List {
            if trashed.isEmpty {
                ContentUnavailableView("Corbeille vide", systemImage: "trash",
                                       description: Text("Les notes supprimées restent ici \(Maintenance.trashDays) jours."))
            }
            ForEach(trashed) { note in
                VStack(alignment: .leading, spacing: 4) {
                    Text(note.title.isEmpty ? "Sans titre" : note.title).font(.headline)
                    if let deleted = note.deletedAt {
                        let left = max(0, Maintenance.trashDays - (Calendar.current.dateComponents([.day], from: deleted, to: Date()).day ?? 0))
                        Text("Supprimée le \(deleted.formatted(date: .abbreviated, time: .omitted)) · encore \(left) jour\(left > 1 ? "s" : "")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .swipeActions(edge: .leading) {
                    Button { restore(note) } label: { Label("Restaurer", systemImage: "arrow.uturn.backward") }.tint(.green)
                }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { context.delete(note); try? context.save() } label: { Label("Supprimer", systemImage: "trash") }
                }
                .contextMenu {
                    Button { restore(note) } label: { Label("Restaurer", systemImage: "arrow.uturn.backward") }
                    Button(role: .destructive) { context.delete(note); try? context.save() } label: { Label("Supprimer définitivement", systemImage: "trash") }
                }
            }
        }
        .navigationTitle("Corbeille")
        .toolbar {
            if !trashed.isEmpty {
                ToolbarItem { Button("Vider", role: .destructive) { confirmEmpty = true } }
            }
        }
        .confirmationDialog("Supprimer définitivement \(trashed.count) note\(trashed.count > 1 ? "s" : "") ?", isPresented: $confirmEmpty) {
            Button("Vider la corbeille", role: .destructive) {
                trashed.forEach { context.delete($0) }
                try? context.save()
            }
        }
    }

    private func restore(_ note: Meeting) {
        note.deletedAt = nil
        try? context.save()
    }
}

/// Stockage : place prise par l'audio, suppression de l'audio ancien, sauvegarde complète.
struct StorageView: View {
    @Environment(\.modelContext) private var context
    @State private var backupPassword = ""
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @AppStorage(SettingsKey.audioRetentionMonths) private var retention = 0
    @State private var message: String?

    var body: some View {
        let usage = Maintenance.audioUsage(notes)
        Form {
            Section {
                LabeledContent("Notes", value: "\(notes.count)")
                LabeledContent("Audio conservé", value: "\(usage.notes) notes · \(ByteCountFormatter.string(fromByteCount: Int64(usage.bytes), countStyle: .file))")
            } footer: {
                Text("L'audio est synchronisé avec iCloud. Le texte, le résumé et les tâches prennent très peu de place.")
            }
            Section {
                Picker("Garder l'audio", selection: $retention) {
                    Text("Toujours").tag(0)
                    Text("3 mois").tag(3)
                    Text("6 mois").tag(6)
                    Text("1 an").tag(12)
                }
                Button("Supprimer maintenant l'audio de plus de 3 mois") {
                    let n = Maintenance.removeAudio(olderThan: 3, from: notes.filter { !$0.isFavorite }, context: context)
                    message = n == 0 ? "Aucun audio à supprimer." : "Audio supprimé de \(n) note\(n > 1 ? "s" : "")."
                }
            } header: {
                Text("Nettoyage automatique")
            } footer: {
                Text("Passé ce délai, l'audio est supprimé ; la transcription, le résumé et les tâches restent. Les favoris gardent toujours leur audio.")
            }
            Section {
                ShareLink(item: BackupExport(meetings: notes), preview: SharePreview("Sauvegarde Résumo")) {
                    Label("Exporter une sauvegarde complète (JSON)", systemImage: "externaldrive")
                }
                SecureField("Mot de passe (8 caractères min.)", text: $backupPassword)
                if backupPassword.count >= 8 {
                    ShareLink(item: EncryptedBackupExport(json: BackupExport(meetings: notes).jsonData, password: backupPassword),
                              preview: SharePreview("Sauvegarde Résumo chiffrée")) {
                        Label("Exporter une sauvegarde chiffrée", systemImage: "lock.doc")
                    }
                }
                NavigationLink { TrashView() } label: { Label("Corbeille", systemImage: "trash") }
            } header: {
                Text("Sauvegarde")
            } footer: {
                Text("La sauvegarde contient le texte de toutes tes notes (sans l'audio). La version chiffrée (AES-256) ne s'ouvre qu'avec ton mot de passe : note-le, il n'est enregistré nulle part et ne peut pas être retrouvé.")
            }
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
        }
        .formStyle(.grouped)
        .navigationTitle("Stockage et sauvegarde")
    }
}
