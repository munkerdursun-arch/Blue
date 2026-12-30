import SwiftData
import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Avant d'enregistrer : titre, participants et leur rôle, et (sur Mac) le choix
/// d'enregistrer aussi la vidéo de l'écran. Rempli d'après la réunion du calendrier en cours.
struct RecordingSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse) private var meetings: [Meeting]

    @State private var title = ""
    @State private var participants: [Participant] = []
    @State private var calendarEventID = ""
    @State private var newName = ""
    @State private var newRole = ""
    @State private var recordScreen = false
    @State private var agenda = Agenda()
    @State private var preparedID: UUID?
    @State private var editingAgenda = false
    @Query(filter: #Predicate<PreparedMeeting> { !$0.isTemplate && $0.usedAt == nil }, sort: \PreparedMeeting.createdAt, order: .reverse)
    private var prepared: [PreparedMeeting]
    @Query(filter: #Predicate<PreparedMeeting> { $0.isTemplate }, sort: \PreparedMeeting.title)
    private var templates: [PreparedMeeting]
    @Environment(\.modelContext) private var context
    @AppStorage(SettingsKey.myName) private var myName = ""
    #if os(macOS)
    /// true = visio sur ce Mac (son des participants à distance capté) ; false = présentiel.
    @AppStorage(SettingsKey.captureSystemAudio) private var remoteMeeting = true
    #endif
    #if os(macOS)
    @State private var screenPermission = SystemAudioSource.hasPermission
    #endif

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    TextField("Titre de la réunion (facultatif)", text: $title)
                        .font(.title2.weight(.semibold))
                        .textFieldStyle(.plain)
                        .padding(14)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))

                    #if os(macOS)
                    modeSection
                    #endif
                    participantsSection
                    agendaSection
                    #if os(macOS)
                    if remoteMeeting { screenSection }
                    #endif
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .themedBackground()
            .navigationTitle("Nouvel enregistrement")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) { startButton }
            .sheet(isPresented: $editingAgenda) {
                AgendaEditorSheet(agenda: $agenda, title: title, people: participants.map(\.name),
                                  invitationText: CalendarService.shared.notes(forEventID: calendarEventID))
            }
        }
        .onAppear(perform: prefill)
        #if os(macOS)
        .frame(minWidth: 560, minHeight: 620)
        #endif
    }

    // MARK: - Présentiel ou visio (Mac)

    #if os(macOS)
    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Type de réunion", selection: $remoteMeeting) {
                Label("En présentiel", systemImage: "person.2.fill").tag(false)
                Label("En visio sur ce Mac", systemImage: "video.fill").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(remoteMeeting
                 ? "Le son des participants à distance (Zoom, Teams, Meet…) est capté à part, et l'écho des haut-parleurs est supprimé. Un casque donne le meilleur résultat."
                 : "Tout le monde est dans la pièce : le micro capte toutes les voix sans filtrage, pour bien entendre les personnes éloignées du Mac.")
                .font(.caption).foregroundStyle(.secondary)
            MicPicker()
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
    #endif

    // MARK: - Ordre du jour

    private var agendaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Ordre du jour", systemImage: "list.number").font(.headline)
                Spacer()
                if !agenda.isEmpty {
                    Text("\(agenda.items.count) point\(agenda.items.count > 1 ? "s" : "")\(agenda.plannedMinutes > 0 ? " · \(agenda.plannedMinutes) min" : "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if agenda.isEmpty {
                Text("Facultatif : il s'affiche pendant la réunion, permet de passer d'un point à l'autre et structure le compte rendu.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(agenda.items.prefix(6).enumerated()), id: \.element.id) { i, item in
                    Text("\(i + 1). \(item.title)").font(.callout).lineLimit(1)
                }
                if agenda.items.count > 6 { Text("…").foregroundStyle(.secondary) }
            }
            HStack(spacing: 10) {
                Button { editingAgenda = true } label: {
                    Label(agenda.isEmpty ? "Ajouter" : "Modifier", systemImage: agenda.isEmpty ? "plus" : "pencil")
                }
                .buttonStyle(.bordered)
                if !prepared.isEmpty || !templates.isEmpty {
                    Menu {
                        if !prepared.isEmpty {
                            Section("Réunions préparées") {
                                ForEach(prepared) { item in
                                    Button(item.title.isEmpty ? "Sans titre" : item.title) { use(item) }
                                }
                            }
                        }
                        if !templates.isEmpty {
                            Section("Modèles") {
                                ForEach(templates) { template in
                                    Button(template.title) { agenda = AgendaStore.agenda(from: template, context) }
                                }
                            }
                        }
                    } label: { Label("Reprendre…", systemImage: "tray.and.arrow.down") }
                    .fixedSize()
                }
                if !agenda.isEmpty {
                    Button(role: .destructive) { agenda = Agenda(); preparedID = nil } label: { Label("Retirer", systemImage: "xmark") }
                        .buttonStyle(.borderless)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    /// Reprend une réunion préparée : titre, participants et ordre du jour.
    private func use(_ item: PreparedMeeting) {
        agenda = item.agenda
        preparedID = item.id
        if title.isEmpty { title = item.title }
        if participants.isEmpty { participants = item.participants }
        if calendarEventID.isEmpty { calendarEventID = item.calendarEventID }
    }

    // MARK: - Participants

    private var participantsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Participants", systemImage: "person.2.fill").font(.headline)

            HStack {
                Text("Ton prénom").foregroundStyle(.secondary)
                TextField("ex. Camille", text: $myName).textFieldStyle(.roundedBorder)
            }
            Text("Ajoute ci-dessous les AUTRES personnes : Résumo saura combien de voix chercher et ne donnera que ces noms.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach($participants) { $person in
                HStack(spacing: 12) {
                    Text(initials(person.name))
                        .font(.headline).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(Theme.accent, in: Circle())
                    VStack(alignment: .leading, spacing: 4) {
                        TextField("Nom", text: $person.name)
                            .font(.title3.weight(.bold)).textFieldStyle(.plain)
                        TextField("Rôle (ex. Directrice financière)", text: $person.role)
                            .font(.callout).foregroundStyle(.secondary).textFieldStyle(.plain)
                    }
                    Button { participants.removeAll { $0.id == person.id } } label: {
                        Image(systemName: "minus.circle.fill").font(.title3).foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Retirer")
                }
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            }

            // Ajout
            HStack(spacing: 10) {
                VStack(spacing: 6) {
                    TextField("Nom", text: $newName).textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                    TextField("Rôle", text: $newRole).textFieldStyle(.roundedBorder)
                        .onSubmit(add)
                }
                Button(action: add) { Image(systemName: "plus.circle.fill").font(.title) }
                    .buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
            }

            // Personnes déjà rencontrées
            let suggestions = recentPeople.filter { p in !participants.contains { $0.name.caseInsensitiveCompare(p.name) == .orderedSame } }
            if !suggestions.isEmpty {
                Text("Déjà rencontrés").font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { person in
                            Button { participants.append(Participant(name: person.name, role: person.role)) } label: {
                                Text(person.role.isEmpty ? person.name : "\(person.name) · \(person.role)")
                                    .font(.callout)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Theme.accentSoft, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Text("Les noms et rôles s'affichent en grand pendant l'enregistrement et aident l'IA à reconnaître qui parle.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Vidéo de l'écran (Mac)

    #if os(macOS)
    private var screenSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: $recordScreen) {
                Label("Enregistrer aussi l'écran (vidéo)", systemImage: "rectangle.dashed.badge.record")
                    .font(.headline)
            }
            .toggleStyle(.switch)
            Text("Désactivé par défaut. La vidéo (avec le son des visios et ta voix) est enregistrée dans Vidéos › Résumo et reste sur ce Mac.")
                .font(.caption).foregroundStyle(.secondary)
            if recordScreen && !screenPermission {
                HStack {
                    Label("Autorisation d'enregistrer l'écran manquante", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange).font(.callout)
                    Spacer()
                    Button("Autoriser…") {
                        SystemAudioSource.requestPermission()
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
                Text("Après l'avoir activée, quitte et rouvre Résumo.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }
    #endif

    // MARK: - Démarrer

    private var startButton: some View {
        Button(action: start) {
            Label("Démarrer l'enregistrement", systemImage: "record.circle.fill")
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.record)
        .keyboardShortcut(.defaultAction)
        .padding()
        .background(.bar)
    }

    private func start() {
        add()
        let people = participants.filter { !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        let title = title
        let eventID = calendarEventID
        let agenda = agenda
        let preparedID = preparedID
        #if os(macOS)
        let remote: Bool? = remoteMeeting
        let screen = remoteMeeting && recordScreen
        #else
        let remote: Bool? = nil
        let screen = recordScreen
        #endif
        dismiss()
        Task {
            // Laisse la feuille se fermer avant d'ouvrir l'écran d'enregistrement.
            try? await Task.sleep(nanoseconds: 450_000_000)
            await RecordingController.shared.start(title: title,
                                                   attendees: people.map(\.description).joined(separator: ", "),
                                                   calendarEventID: eventID,
                                                   participants: people,
                                                   recordScreen: screen,
                                                   captureSystemAudio: remote,
                                                   agenda: agenda,
                                                   preparedID: preparedID)
        }
    }

    // MARK: - Aides

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        participants.append(Participant(name: name, role: newRole.trimmingCharacters(in: .whitespacesAndNewlines)))
        newName = ""
        newRole = ""
    }

    private func prefill() {
        guard participants.isEmpty, title.isEmpty, let event = CalendarService.shared.currentEvent() else { return }
        // Réunion préparée pour cet événement : on reprend sa préparation.
        if let ready = AgendaStore.prepared(forEvent: event.eventIdentifier ?? "", context) {
            use(ready)
            if !participants.isEmpty { return }
        }
        title = event.title ?? ""
        calendarEventID = event.eventIdentifier ?? ""
        let known = recentPeople
        participants = CalendarService.attendees(of: event)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { name in Participant(name: name, role: known.first { $0.name == name }?.role ?? "") }
    }

    /// Personnes des réunions passées (les plus fréquentes d'abord), avec leur dernier rôle.
    private var recentPeople: [Participant] {
        var count: [String: Int] = [:]
        var latest: [String: Participant] = [:]
        for meeting in meetings.prefix(60) {
            for person in meeting.participants {
                count[person.name, default: 0] += 1
                if latest[person.name] == nil { latest[person.name] = person }
            }
        }
        return count.sorted { $0.value > $1.value }.prefix(10).compactMap { latest[$0.key] }
    }

    private func initials(_ name: String) -> String {
        let letters = name.split(separator: " ").prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
}

/// Participants affichés en grand pendant l'enregistrement.
struct LiveParticipantsBoard: View {
    @Bindable var controller = RecordingController.shared
    @State private var adding = false
    @State private var name = ""
    @State private var role = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if controller.participants.isEmpty {
                Button { adding = true } label: {
                    Label("Ajouter les participants", systemImage: "person.badge.plus")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 10)], spacing: 10) {
                    ForEach(controller.participants) { person in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(person.name)
                                .font(.title2.weight(.bold))
                                .lineLimit(1).minimumScaleFactor(0.6)
                            if !person.role.isEmpty {
                                Text(person.role)
                                    .font(.headline)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(2).minimumScaleFactor(0.7)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                    }
                    Button { adding = true } label: {
                        Label("Ajouter", systemImage: "plus")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(.white)
        .alert("Ajouter un participant", isPresented: $adding) {
            TextField("Nom", text: $name)
            TextField("Rôle", text: $role)
            Button("Ajouter") {
                let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !n.isEmpty { controller.participants.append(Participant(name: n, role: role)) }
                name = ""; role = ""
            }
            Button("Annuler", role: .cancel) { name = ""; role = "" }
        }
    }
}
