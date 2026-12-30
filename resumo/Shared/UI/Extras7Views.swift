import SwiftData
import SwiftUI

// MARK: - #12 Carte mentale d'une note

/// Vue d'ensemble visuelle : la réunion au centre, puis ordre du jour, points clés,
/// décisions, tâches et participants. Exportable en image.
struct MindMapView: View {
    let meeting: Meeting
    @State private var exported: Image?

    private struct Branch: Identifiable {
        let id = UUID()
        let title: String
        let symbol: String
        let color: Color
        let leaves: [String]
    }

    private var branches: [Branch] {
        var result: [Branch] = []
        let agenda = meeting.agenda.items.map(\.title)
        if !agenda.isEmpty { result.append(Branch(title: "Ordre du jour", symbol: "list.number", color: .indigo, leaves: agenda)) }
        if !meeting.keyPoints.isEmpty { result.append(Branch(title: "Points clés", symbol: "star.fill", color: .blue, leaves: meeting.keyPoints)) }
        if !meeting.decisions.isEmpty { result.append(Branch(title: "Décisions", symbol: "checkmark.seal.fill", color: .green, leaves: meeting.decisions)) }
        let tasks = meeting.actionItems.map { $0.owner.isEmpty ? $0.task : "\($0.owner) : \($0.task)" }
        if !tasks.isEmpty { result.append(Branch(title: "Tâches", symbol: "checklist", color: .orange, leaves: tasks)) }
        if !meeting.attendeeNames.isEmpty { result.append(Branch(title: "Participants", symbol: "person.2.fill", color: .teal, leaves: meeting.attendeeNames)) }
        return result
    }

    var body: some View {
        NavigationStack {
            Group {
                if branches.isEmpty {
                    ContentUnavailableView("Rien à cartographier", systemImage: "point.3.connected.trianglepath.dotted",
                                           description: Text("La carte se construit à partir du résumé : points clés, décisions, tâches."))
                } else {
                    ScrollView([.horizontal, .vertical]) { map.padding(24) }
                }
            }
            .navigationTitle("Carte mentale")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if let exported {
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: exported, preview: SharePreview(meeting.title, image: exported)) {
                            Label("Partager l'image", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .task { render() }
        }
        #if os(macOS)
        .frame(minWidth: 720, minHeight: 520)
        #endif
    }

    private var map: some View {
        HStack(alignment: .center, spacing: 0) {
            Text(meeting.title.isEmpty ? "Réunion" : meeting.title)
                .font(.title3.weight(.bold))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 200)
                .padding(16)
                .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.accent, lineWidth: 2))
            line(28)
            VStack(alignment: .leading, spacing: 18) {
                ForEach(branches) { branch in
                    HStack(alignment: .center, spacing: 0) {
                        line(18)
                        Label(branch.title, systemImage: branch.symbol)
                            .font(.headline)
                            .foregroundStyle(branch.color)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(branch.color.opacity(0.12), in: Capsule())
                        line(18)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(branch.leaves.prefix(8).enumerated()), id: \.offset) { _, leaf in
                                HStack(spacing: 0) {
                                    line(10)
                                    Text(leaf.count > 90 ? String(leaf.prefix(88)) + "…" : leaf)
                                        .font(.callout)
                                        .lineLimit(2)
                                        .frame(maxWidth: 340, alignment: .leading)
                                        .padding(.horizontal, 10).padding(.vertical, 5)
                                        .background(branch.color.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                                }
                            }
                            if branch.leaves.count > 8 {
                                Text("+ \(branch.leaves.count - 8) autres").font(.caption).foregroundStyle(.secondary).padding(.leading, 20)
                            }
                        }
                        .overlay(alignment: .leading) { spine(branch.color) }
                    }
                }
            }
            .overlay(alignment: .leading) { spine(.secondary) }
        }
    }

    private func line(_ width: CGFloat) -> some View {
        Rectangle().fill(Color.secondary.opacity(0.45)).frame(width: width, height: 2)
    }

    private func spine(_ color: Color) -> some View {
        Rectangle().fill(color.opacity(0.45)).frame(width: 2).padding(.vertical, 12)
    }

    @MainActor
    private func render() {
        let renderer = ImageRenderer(content: map.padding(30).background(Color.white).environment(\.colorScheme, .light))
        renderer.scale = 2
        #if os(iOS)
        if let image = renderer.uiImage { exported = Image(uiImage: image) }
        #else
        if let image = renderer.nsImage { exported = Image(nsImage: image) }
        #endif
    }
}

// MARK: - #1 Envoyer une note à un proche

struct ShareNoteSheet: View {
    let meeting: Meeting
    @State private var url: URL?
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.2.wave.2.fill").font(.system(size: 44)).foregroundStyle(Theme.accent)
            Text("Envoyer la note à un proche").font(.title3.weight(.bold))
            Text("Un fichier « .resumo » contient la note complète : résumé, transcription, tâches, photos et audio. Envoie-le par AirDrop, Messages ou Mail : la personne l'ouvre avec Résumo et la note s'ajoute à sa bibliothèque. Rien ne passe par un serveur tiers en dehors du moyen d'envoi choisi.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let url {
                ShareLink(item: url) {
                    Label("Envoyer « \(url.lastPathComponent) »", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)).font(.caption).foregroundStyle(.secondary)
                }
            } else if let problem {
                Banner(text: problem, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView("Préparation du fichier…")
            }
            if meeting.isLocked {
                Text("Cette note est verrouillée chez toi ; elle ne le sera pas chez la personne qui la reçoit.")
                    .font(.caption).foregroundStyle(.orange).multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .task {
            do { url = try SharedNoteFile.write(meeting) } catch { problem = "Fichier impossible à créer : \(error.localizedDescription)" }
        }
    }
}

// MARK: - #4 Même réunion enregistrée sur deux appareils

struct DuplicateBanner: View {
    let meeting: Meeting
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @AppStorage("dismissedTwins") private var dismissed = ""
    @State private var done: String?

    var body: some View {
        if let done {
            Banner(text: done, systemImage: "checkmark.circle", tint: .green)
        } else if !dismissed.contains(meeting.id.uuidString), let twin = DuplicateFinder.twin(of: meeting, in: Array(notes.prefix(300))) {
            VStack(alignment: .leading, spacing: 8) {
                Label("Même réunion enregistrée deux fois ?", systemImage: "rectangle.on.rectangle").font(.headline)
                Text("« \(twin.title.isEmpty ? "Sans titre" : twin.title) »\(twin.sourceDevice.isEmpty ? "" : " (\(twin.sourceDevice))") a été enregistrée en même temps. La fusion garde la transcription la plus complète et réunit notes, moments, tâches, décisions et photos ; l'autre note va à la corbeille.")
                    .font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button {
                        let kept = DuplicateFinder.merge(meeting, twin, context: context)
                        done = "Fusion faite dans « \(kept.title) ». L'autre note est dans la corbeille."
                        if kept.id != meeting.id { AppRouter.shared.openNoteID = kept.id }
                    } label: { Label("Fusionner", systemImage: "arrow.triangle.merge") }
                    .buttonStyle(.borderedProminent)
                    Button("Ce n'est pas la même") { dismissed += meeting.id.uuidString + "," + twin.id.uuidString + "," }
                        .buttonStyle(.bordered)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}

// MARK: - #11 Écouter (lecture à voix haute)

struct ListenButton: View {
    let text: String
    let id: String
    var reader = SpeechReader.shared

    var body: some View {
        Button { reader.toggle(text, id: id) } label: {
            Label(reader.speakingID == id ? "Arrêter la lecture" : "Écouter",
                  systemImage: reader.speakingID == id ? "stop.circle" : "speaker.wave.2")
        }
        .disabled(text.isEmpty)
        .onDisappear { if reader.speakingID == id { reader.stop() } }
    }
}

// MARK: - Mac : choix du micro (#3) et sauvegarde automatique (#2)

#if os(macOS)
struct MicPicker: View {
    @AppStorage(MacAudioDevices.settingKey) private var uid = ""
    @State private var devices: [MacAudioDevices.Device] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker(selection: $uid) {
                Text("Micro par défaut du Mac").tag("")
                ForEach(devices) { Text($0.name).tag($0.id) }
                if !uid.isEmpty, !devices.contains(where: { $0.id == uid }) {
                    Text("Micro choisi (non connecté)").tag(uid)
                }
            } label: { Label("Micro", systemImage: "mic") }
            Text("Astuce : en présentiel, pose ton iPhone au milieu de la table et choisis-le ici (Continuité : même identifiant Apple, Wi-Fi et Bluetooth activés, iPhone à proximité).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { devices = MacAudioDevices.inputs() }
    }
}

struct AutoBackupSection: View {
    @Environment(\.modelContext) private var context
    @AppStorage(AutoBackup.enabledKey) private var enabled = false
    @AppStorage(AutoBackup.audioKey) private var withAudio = false
    @State private var password = ""
    @State private var hasPassword = AutoBackup.password != nil
    @State private var message: String?
    @State private var working = false

    var body: some View {
        Section {
            Toggle("Sauvegarde automatique chaque semaine", isOn: $enabled)
            if enabled {
                if hasPassword {
                    LabeledContent("Mot de passe", value: "enregistré dans le trousseau")
                    Button("Changer le mot de passe") { hasPassword = false }
                } else {
                    SecureField("Mot de passe de la sauvegarde", text: $password)
                    Button("Enregistrer le mot de passe") {
                        AutoBackup.password = password
                        password = ""
                        hasPassword = AutoBackup.password != nil
                    }
                    .disabled(password.count < 6)
                }
                Toggle("Inclure l'audio et les photos", isOn: $withAudio)
                LabeledContent("Dernière sauvegarde", value: AutoBackup.lastDate?.formatted(date: .abbreviated, time: .shortened) ?? "jamais")
                LabeledContent("Dossier", value: AutoBackup.isInICloudDrive ? "iCloud Drive › Résumo › Sauvegardes" : "Documents › Résumo › Sauvegardes")
                HStack {
                    Button(working ? "Sauvegarde…" : "Sauvegarder maintenant") {
                        working = true
                        defer { working = false }
                        do {
                            let url = try AutoBackup.run(context: context)
                            message = "Sauvegarde écrite : \(url.lastPathComponent)"
                        } catch {
                            message = error.localizedDescription
                        }
                    }
                    .disabled(!hasPassword || working)
                    Button("Afficher dans le Finder") {
                        try? FileManager.default.createDirectory(at: AutoBackup.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(AutoBackup.folder)
                    }
                }
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
        } header: {
            Text("Sauvegarde automatique (Mac)")
        } footer: {
            Text("Chaque semaine, quand Résumo est ouvert, une sauvegarde chiffrée de toutes les notes (celles de l'iPhone comprises, grâce à iCloud) est écrite dans iCloud Drive. Les \(AutoBackup.keep) plus récentes sont gardées. Le mot de passe reste dans le trousseau du Mac : note-le ailleurs, il est indispensable pour restaurer.")
        }
    }
}
#endif
