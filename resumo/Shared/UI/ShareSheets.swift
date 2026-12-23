import SwiftUI

// MARK: - Envoyer le compte rendu aux participants (#17)

struct RecapMailSheet: View {
    let meeting: Meeting
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @State private var recipients: [Recipient] = []
    @State private var includeTranscript = false

    struct Recipient: Identifiable {
        let id = UUID()
        var name: String
        var email: String
        var selected = true
    }

    var body: some View {
        Form {
            Section {
                ForEach($recipients) { $r in
                    HStack {
                        Toggle(isOn: $r.selected) { Text(r.name) }
                        TextField("adresse e-mail", text: $r.email)
                            .textContentType(.emailAddress)
                            #if os(iOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            #endif
                            .multilineTextAlignment(.trailing)
                    }
                }
                Button { recipients.append(Recipient(name: "Autre", email: "")) } label: { Label("Ajouter un destinataire", systemImage: "plus") }
            } header: {
                Text("Destinataires")
            } footer: {
                Text("Les adresses viennent de l'invitation du calendrier ; celles que tu saisis sont mémorisées sur cet appareil.")
            }
            Section {
                Toggle("Joindre la transcription complète", isOn: $includeTranscript)
            }
            Section {
                Text(body(includeTranscript: false)).font(.callout).foregroundStyle(.secondary).lineLimit(12)
            } header: { Text("Aperçu") }
        }
        .formStyle(.grouped)
        .navigationTitle("Envoyer le compte rendu")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Ouvrir dans Mail") { send() }
                    .disabled(!recipients.contains { $0.selected && $0.email.contains("@") })
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        let known = AppSettings.contactEmails
        let calendar = CalendarService.shared.emails(forEventID: meeting.calendarEventID)
        var list: [Recipient] = []
        for name in meeting.attendeeNames where PeopleIndex.isPerson(name) {
            let email = calendar.first { PeopleIndex.matches($0.key, name) }?.value ?? known[name] ?? ""
            list.append(Recipient(name: name, email: email))
        }
        for (name, email) in calendar where !list.contains(where: { $0.email == email }) {
            list.append(Recipient(name: name, email: email))
        }
        recipients = list
    }

    private func body(includeTranscript: Bool) -> String {
        var text = meeting.followUpEmail.isEmpty ? "" : meeting.followUpEmail + "\n\n"
        if text.isEmpty {
            text = "Bonjour,\n\nVoici le compte rendu de « \(meeting.title) » du \(meeting.createdAt.formatted(date: .long, time: .omitted)).\n\n"
            if !meeting.summary.isEmpty { text += "RÉSUMÉ\n\(meeting.summary)\n\n" }
            if !meeting.keyPoints.isEmpty { text += "POINTS CLÉS\n" + meeting.keyPoints.map { "• \($0)" }.joined(separator: "\n") + "\n\n" }
            let tasks = meeting.actionItems.filter { !$0.done }
            if !tasks.isEmpty {
                text += "PROCHAINES ÉTAPES\n" + tasks.map { "• \($0.task)\($0.owner.isEmpty ? "" : " — \($0.owner)")\($0.due.isEmpty ? "" : " (\($0.due))")" }.joined(separator: "\n") + "\n\n"
            }
            text += "Bonne journée,\n\(AppSettings.myName)"
        }
        if includeTranscript { text += "\n\n---\nTRANSCRIPTION\n" + meeting.transcriptText }
        return text
    }

    private func send() {
        var emails = AppSettings.contactEmails
        for r in recipients where r.email.contains("@") && r.name != "Autre" { emails[r.name] = r.email.trimmingCharacters(in: .whitespaces) }
        AppSettings.contactEmails = emails
        let to = recipients.filter { $0.selected && $0.email.contains("@") }.map { $0.email.trimmingCharacters(in: .whitespaces) }
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = to.joined(separator: ",")
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Compte rendu : \(meeting.title)"),
            URLQueryItem(name: "body", value: body(includeTranscript: includeTranscript)),
        ]
        if let url = components.url { openURL(url) }
        dismiss()
    }
}

// MARK: - Réunion de suivi dans le Calendrier (#19)

struct FollowUpSheet: View {
    let meeting: Meeting
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var start = Date()
    @State private var minutes = 30
    @State private var error: String?
    @State private var saved = false

    var body: some View {
        Form {
            Section {
                TextField("Titre", text: $title)
                DatePicker("Date", selection: $start)
                Picker("Durée", selection: $minutes) {
                    ForEach([15, 30, 45, 60, 90], id: \.self) { Text("\($0) min").tag($0) }
                }
            }
            Section("Notes de l'invitation") {
                Text(notes).font(.callout).foregroundStyle(.secondary)
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            if saved { Section { Label("Ajoutée au calendrier, avec un rappel 15 min avant.", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
        }
        .formStyle(.grouped)
        .navigationTitle("Réunion de suivi")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Ajouter au calendrier") {
                    Task {
                        do {
                            try await CalendarService.shared.createEvent(title: title, start: start, minutes: minutes, notes: notes)
                            saved = true
                            error = nil
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .disabled(title.isEmpty || saved)
            }
        }
        .onAppear {
            title = "Suivi : \(meeting.title)"
            // Par défaut : une semaine plus tard, à la même heure.
            start = Calendar.current.date(byAdding: .day, value: 7, to: meeting.createdAt.addingTimeInterval(0)) ?? Date()
            if start < Date() { start = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date() }
        }
    }

    private var notes: String {
        var text = "Participants : \(meeting.attendeeNames.joined(separator: ", "))\n"
        let open = meeting.actionItems.filter { !$0.done }
        if !open.isEmpty {
            text += "\nÀ faire avant :\n" + open.map { "• \($0.task)\($0.owner.isEmpty ? "" : " — \($0.owner)")" }.joined(separator: "\n")
        }
        if !meeting.keyPoints.isEmpty {
            text += "\n\nLa dernière fois :\n" + meeting.keyPoints.prefix(4).map { "• \($0)" }.joined(separator: "\n")
        }
        return text
    }
}

// MARK: - Extrait à partager (#20)

struct ClipSheet: View {
    let meeting: Meeting
    var initialStart: Double = 0
    @Environment(\.dismiss) private var dismiss
    @State private var start: Double = 0
    @State private var length: Double = 30
    @State private var output: URL?
    @State private var working = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Picker("Passage", selection: $start) {
                    ForEach(meeting.segments) { s in
                        Text("\(TimeFormat.clock(s.start)) · \(s.speaker) : \(s.text.prefix(50))").tag(s.start)
                    }
                }
                Picker("Durée", selection: $length) {
                    Text("15 s").tag(15.0); Text("30 s").tag(30.0); Text("60 s").tag(60.0)
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Vidéo carrée avec les sous-titres de la transcription, à partager dans Messages, WhatsApp ou Mail.")
            }
            Section {
                if working {
                    HStack { ProgressView(); Text("Création de l'extrait…") }
                } else if let output {
                    ShareLink(item: output) { Label("Partager l'extrait", systemImage: "square.and.arrow.up") }
                } else {
                    Button { Task { await make() } } label: { Label("Créer l'extrait", systemImage: "film") }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Extrait à partager")
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        .onAppear {
            start = meeting.segments.min { abs($0.start - initialStart) < abs($1.start - initialStart) }?.start ?? 0
        }
        .onChange(of: start) { _, _ in output = nil }
        .onChange(of: length) { _, _ in output = nil }
    }

    private func make() async {
        working = true
        defer { working = false }
        do { output = try await AudioClip.make(from: meeting, start: start, length: length); error = nil }
        catch { self.error = error.localizedDescription }
    }
}

// MARK: - Lien de lecture privé (#21)

enum PrivateLink {
    /// Lien direct vers la note sur ton site privé (protégé par Cloudflare Access + connexion iCloud).
    static func url(for meeting: Meeting) -> URL? {
        let base = AppSettings.siteURL
        guard !base.isEmpty, var components = URLComponents(string: base.hasPrefix("http") ? base : "https://" + base) else { return nil }
        components.fragment = "note=\(meeting.id.uuidString.lowercased())"
        return components.url
    }
}
