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
    @Query private var folders: [Folder]
    @Query private var preparedMeetings: [PreparedMeeting]
    @State private var includeAudio = true
    @State private var preparing = false
    @State private var backupURL: URL?
    @State private var importing = false
    @State private var importData: Data?
    @State private var importPassword = ""
    @State private var askPassword = false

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
                SecureField("Mot de passe (8 caractères min., conseillé)", text: $backupPassword)
                Toggle("Inclure l'audio et les photos", isOn: $includeAudio)
                Button {
                    prepareBackup()
                } label: {
                    Label(preparing ? "Préparation…" : (backupPassword.count >= 8 ? "Préparer une sauvegarde chiffrée" : "Préparer une sauvegarde (non chiffrée)"),
                          systemImage: backupPassword.count >= 8 ? "lock.doc" : "externaldrive")
                }
                .disabled(preparing || (!backupPassword.isEmpty && backupPassword.count < 8))
                if let backupURL {
                    ShareLink(item: backupURL) {
                        Label("Enregistrer ou envoyer « \(backupURL.lastPathComponent) »", systemImage: "square.and.arrow.up")
                    }
                }
                Button { importing = true } label: { Label("Restaurer une sauvegarde…", systemImage: "arrow.down.doc") }
                NavigationLink { TrashView() } label: { Label("Corbeille", systemImage: "trash") }
            } header: {
                Text("Sauvegarde")
            } footer: {
                Text("La sauvegarde contient toutes tes notes et tes dossiers, avec l'audio si tu le demandes (fichier plus lourd). La version chiffrée (AES-256) ne s'ouvre qu'avec ton mot de passe : note-le, il n'est enregistré nulle part et ne peut pas être retrouvé. La restauration ajoute seulement les notes absentes : rien n'est écrasé ni supprimé.")
            }
            #if os(macOS)
            AutoBackupSection()
            #endif
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
        }
        .formStyle(.grouped)
        .navigationTitle("Stockage et sauvegarde")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data, .json]) { result in
            guard case .success(let url) = result else { return }
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                message = "Impossible de lire ce fichier."
                return
            }
            importData = data
            importPassword = ""
            if BackupImporter.isEncrypted(data) { askPassword = true } else { runImport() }
        }
        .alert("Mot de passe de la sauvegarde", isPresented: $askPassword) {
            SecureField("Mot de passe", text: $importPassword)
            Button("Restaurer") { runImport() }
            Button("Annuler", role: .cancel) { importData = nil }
        } message: {
            Text("Celui choisi au moment de l'export.")
        }
    }

    private func prepareBackup() {
        preparing = true
        backupURL = nil
        let password = backupPassword.count >= 8 ? backupPassword : nil
        Task {
            await Task.yield()   // laisse s'afficher « Préparation… »
            let backup = BackupExport(meetings: notes + trashedNotes(), folders: folders, prepared: preparedMeetings, includeAudio: includeAudio)
            do {
                backupURL = try backup.writeFile(password: password)
                let size = backupURL.flatMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize } ?? 0
                message = "Sauvegarde prête : \(backup.file.notes.count) notes, \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))."
            } catch {
                message = "Sauvegarde impossible : \(error.localizedDescription)"
            }
            preparing = false
        }
    }

    private func trashedNotes() -> [Meeting] {
        (try? context.fetch(FetchDescriptor<Meeting>(predicate: #Predicate { $0.deletedAt != nil }))) ?? []
    }

    private func runImport() {
        guard let data = importData else { return }
        importData = nil
        do {
            let file = try BackupImporter.decode(data, password: importPassword)
            let result = try BackupImporter.restore(file, context: context)
            var text = "\(result.added) note\(result.added > 1 ? "s" : "") restaurée\(result.added > 1 ? "s" : "")"
            if result.folders > 0 { text += ", \(result.folders) dossier\(result.folders > 1 ? "s" : "")" }
            if result.skipped > 0 { text += " · \(result.skipped) déjà présente\(result.skipped > 1 ? "s" : "") (ignorée\(result.skipped > 1 ? "s" : ""))" }
            message = text + "."
        } catch {
            message = "Restauration impossible : \(error.localizedDescription)"
        }
        importPassword = ""
    }
}
