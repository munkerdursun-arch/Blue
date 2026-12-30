import SwiftData
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#endif

// MARK: - Retour haptique (iPhone)

enum Haptics {
    static func tap() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }

    static func warning() {
        #if os(iOS)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
}

// MARK: - Édition d'un ordre du jour (#1, #2, #10)

/// Sections d'édition d'un ordre du jour, à placer dans un `Form`.
/// Saisie, collage, import (PDF, texte, Word sur Mac, photo), modèles, préparation par l'IA.
struct AgendaEditorSections: View {
    @Binding var agenda: Agenda
    var title: String = ""
    var people: [String] = []
    /// Description de l'invitation du calendrier, si elle existe.
    var invitationText: String = ""

    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Meeting> { $0.deletedAt == nil }, sort: \Meeting.createdAt, order: .reverse)
    private var notes: [Meeting]
    @Query(filter: #Predicate<PreparedMeeting> { $0.isTemplate }, sort: \PreparedMeeting.title)
    private var templates: [PreparedMeeting]

    @State private var newItem = ""
    @State private var pasted = ""
    @State private var importing = false
    @State private var scanning = false
    @State private var working: String?
    @State private var message: String?
    @State private var naming = false
    @State private var templateName = ""

    var body: some View {
        Section {
            if agenda.isEmpty {
                Text("Aucun point pour l'instant. Ajoute-les ci-dessous, colle un texte ou importe un document.")
                    .foregroundStyle(.secondary)
            }
            ForEach($agenda.items) { $item in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if item.carried {
                            Image(systemName: "arrow.uturn.forward.circle.fill").foregroundStyle(.orange)
                                .help("Repris de la réunion précédente")
                                .accessibilityLabel("Point repris de la réunion précédente")
                        }
                        Text("\((agenda.items.firstIndex { $0.id == item.id } ?? 0) + 1).")
                            .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                        TextField("", text: $item.title, prompt: Text("Point"), axis: .vertical)
                            .labelsHidden()
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        TextField("", value: $item.minutes, format: .number, prompt: Text("0"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 40)
                            #if os(iOS)
                            .keyboardType(.numberPad)
                            #endif
                        Text("min").font(.caption).foregroundStyle(.secondary).fixedSize()
                    }
                    if !item.details.isEmpty {
                        Text(item.details).font(.caption).foregroundStyle(.secondary).lineLimit(4)
                    }
                    if !item.prep.isEmpty {
                        Label(item.prep, systemImage: "lightbulb").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contextMenu {
                    Button(role: .destructive) { agenda.items.removeAll { $0.id == item.id } } label: { Label("Supprimer", systemImage: "trash") }
                }
            }
            .onDelete { agenda.items.remove(atOffsets: $0) }
            .onMove { agenda.items.move(fromOffsets: $0, toOffset: $1) }
            if agenda.items.count > 1 {
                Button(role: .destructive) { agenda.items.removeAll() } label: {
                    Label("Effacer tous les points", systemImage: "trash")
                }
            }
            HStack {
                TextField("", text: $newItem, prompt: Text("Ajouter un point")).labelsHidden().onSubmit(addItem)
                Button(action: addItem) { Image(systemName: "plus.circle.fill") }
                    .buttonStyle(.borderless)
                    .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityLabel("Ajouter le point")
            }
        } header: {
            Text("Ordre du jour")
        } footer: {
            if agenda.plannedMinutes > 0 {
                Text("Durée prévue : \(agenda.plannedMinutes) min. Glisse un point pour le supprimer\(isMac ? " (clic droit sur Mac)" : "").")
            }
        }

        Section {
            TextField("Colle ici l'ordre du jour (un point par ligne)", text: $pasted, axis: .vertical)
                .lineLimit(3...8)
            Button { addParsed(pasted); pasted = "" } label: { Label("Créer les points à partir du texte", systemImage: "list.number") }
                .disabled(pasted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if !invitationText.isEmpty {
                Button { addParsed(invitationText) } label: { Label("Lire l'invitation du calendrier", systemImage: "calendar") }
            }
            Button { importing = true } label: {
                Label(isMac ? "Importer un document (PDF, Word, texte, image)" : "Importer un document (PDF, texte, image)", systemImage: "doc")
            }
            #if os(iOS)
            if DocumentScanner.isSupported {
                Button { scanning = true } label: { Label("Photographier un ordre du jour papier", systemImage: "doc.viewfinder") }
            }
            #endif
        } header: {
            Text("Déposer un ordre du jour")
        } footer: {
            Text("Les puces, les numéros et les durées (« 15 min », « 9h00 - 9h20 ») sont reconnus. Le texte des photos est lu sur l'appareil.")
        }

        Section {
            Button { Task { await prepare() } } label: {
                Label(working == "prep" ? "Préparation…" : "Préparer chaque point avec l'IA", systemImage: "sparkles")
            }
            .disabled(agenda.isEmpty || working != nil || Summarizer.unavailableReason != nil)
            if let reason = Summarizer.unavailableReason {
                Text(reason).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("Préparation")
        } footer: {
            Text("Pour chaque point : ce qui s'est dit les fois précédentes, les tâches encore ouvertes et une question à poser, d'après tes notes.")
        }

        Section {
            if !templates.isEmpty {
                Menu {
                    ForEach(templates) { template in
                        Button(template.title) { agenda = AgendaStore.agenda(from: template, context) }
                    }
                } label: { Label("Partir d'un modèle", systemImage: "doc.on.doc") }
            }
            Button {
                templateName = agenda.series.isEmpty ? title : agenda.series
                naming = true
            } label: { Label("Enregistrer comme modèle récurrent", systemImage: "square.and.arrow.down") }
            .disabled(agenda.isEmpty)
        } header: {
            Text("Modèles")
        } footer: {
            Text("Avec un modèle (ex. « Point hebdo »), les points non traités la dernière fois sont repris automatiquement en tête.")
        }
        .alert("Nom du modèle", isPresented: $naming) {
            TextField("ex. Point hebdo", text: $templateName)
            Button("Enregistrer") { saveTemplate() }
            Button("Annuler", role: .cancel) {}
        }
        .alert("Ordre du jour", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
        .fileImporter(isPresented: $importing, allowedContentTypes: importTypes) { result in
            guard case .success(let url) = result else { return }
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                addParsed(await AgendaImport.text(from: url))
            }
        }
        #if os(iOS)
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { pages in
                Task {
                    var text = ""
                    for page in pages { text += await ImageText.recognize(page) + "\n" }
                    addParsed(text)
                }
            }
            .ignoresSafeArea()
        }
        #endif
    }

    private var isMac: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    private var importTypes: [UTType] {
        var types: [UTType] = [.pdf, .plainText, .rtf, .image]
        if let docx = UTType(filenameExtension: "docx") { types.append(docx) }
        return types
    }

    private func addItem() {
        let clean = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        agenda.items.append(contentsOf: AgendaParser.parse(clean).isEmpty ? [AgendaItem(title: clean)] : AgendaParser.parse(clean))
        newItem = ""
    }

    private func addParsed(_ text: String) {
        let items = AgendaParser.parse(text)
        if items.isEmpty {
            message = "Aucun point trouvé dans ce texte. Écris un point par ligne, ou vérifie que le document contient bien du texte."
        } else {
            agenda.items.append(contentsOf: items)
            message = "\(items.count) point\(items.count > 1 ? "s" : "") ajouté\(items.count > 1 ? "s" : ""). Vérifie-les : tu peux les modifier ou les supprimer."
        }
    }

    private func prepare() async {
        working = "prep"
        defer { working = nil }
        do {
            agenda = try await AgendaAI.prepare(agenda, title: title, people: people, notes: Array(notes.prefix(200)))
        } catch {
            message = "Préparation impossible : \(error.localizedDescription)"
        }
    }

    private func saveTemplate() {
        let name = templateName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        let items = agenda.items.filter { !$0.carried }.map { $0.fresh() }
        if let existing = templates.first(where: { $0.title.caseInsensitiveCompare(name) == .orderedSame }) {
            existing.agenda = Agenda(items: items, series: name)
        } else {
            context.insert(PreparedMeeting(title: name, agenda: Agenda(items: items, series: name), isTemplate: true))
        }
        agenda.series = name
        try? context.save()
        message = "Modèle « \(name) » enregistré."
    }
}

/// Feuille d'édition d'un ordre du jour (depuis l'écran « Nouvel enregistrement »).
struct AgendaEditorSheet: View {
    @Binding var agenda: Agenda
    var title: String
    var people: [String]
    var invitationText: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                AgendaEditorSections(agenda: $agenda, title: title, people: people, invitationText: invitationText)
            }
            .formStyle(.grouped)
            .navigationTitle("Ordre du jour")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 600)
        #endif
    }
}

// MARK: - Réunions préparées

/// Liste des réunions préparées à l'avance et des modèles d'ordre du jour.
struct PreparedMeetingsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<PreparedMeeting> { !$0.isTemplate && $0.usedAt == nil }, sort: \PreparedMeeting.createdAt, order: .reverse)
    private var upcoming: [PreparedMeeting]
    @Query(filter: #Predicate<PreparedMeeting> { $0.isTemplate }, sort: \PreparedMeeting.title)
    private var templates: [PreparedMeeting]
    @State private var editing: PreparedMeeting?

    var body: some View {
        List {
            Section {
                if upcoming.isEmpty {
                    Text("Prépare une réunion : son ordre du jour s'affichera pendant l'enregistrement et structurera le compte rendu.")
                        .foregroundStyle(.secondary)
                }
                ForEach(upcoming) { prepared in
                    Button { editing = prepared } label: { row(prepared) }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button(role: .destructive) { delete(prepared) } label: { Label("Supprimer", systemImage: "trash") }
                        }
                }
                .onDelete { $0.map { upcoming[$0] }.forEach(delete) }
            } header: { Text("À venir") }

            if !templates.isEmpty {
                Section {
                    ForEach(templates) { template in
                        Button { editing = template } label: { row(template) }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) { delete(template) } label: { Label("Supprimer le modèle", systemImage: "trash") }
                            }
                    }
                    .onDelete { $0.map { templates[$0] }.forEach(delete) }
                } header: { Text("Modèles récurrents") }
            }
        }
        .navigationTitle("Réunions préparées")
        .toolbar {
            ToolbarItem {
                Button {
                    let new = PreparedMeeting(title: "")
                    context.insert(new)
                    editing = new
                } label: { Label("Préparer une réunion", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { prepared in
            PrepareMeetingView(prepared: prepared)
        }
    }

    private func row(_ prepared: PreparedMeeting) -> some View {
        let agenda = prepared.agenda
        return VStack(alignment: .leading, spacing: 3) {
            Text(prepared.title.isEmpty ? "Sans titre" : prepared.title).font(.headline)
            HStack(spacing: 8) {
                if let date = prepared.scheduledAt {
                    Label(date.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                }
                Label("\(agenda.items.count) point\(agenda.items.count > 1 ? "s" : "")", systemImage: "list.number")
                if agenda.plannedMinutes > 0 { Label("\(agenda.plannedMinutes) min", systemImage: "timer") }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func delete(_ prepared: PreparedMeeting) {
        context.delete(prepared)
        try? context.save()
    }
}

/// Préparation d'une réunion (ou d'un modèle) : titre, date, participants, ordre du jour.
struct PrepareMeetingView: View {
    @Bindable var prepared: PreparedMeeting
    var invitationText: String = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var agenda = Agenda()
    @State private var peopleText = ""
    @State private var hasDate = false
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(prepared.isTemplate ? "Nom du modèle" : "Titre de la réunion", text: $prepared.title)
                    if !prepared.isTemplate {
                        Toggle("Date prévue", isOn: $hasDate)
                        if hasDate { DatePicker("Le", selection: $date) }
                        TextField("Participants (séparés par des virgules)", text: $peopleText, axis: .vertical)
                    }
                }
                AgendaEditorSections(agenda: $agenda, title: prepared.title,
                                     people: people.map(\.name), invitationText: invitationText)
                if !prepared.isTemplate {
                    Section {
                        Button {
                            save()
                            let agenda = agenda, people = people, title = prepared.title, id = prepared.id
                            let eventID = prepared.calendarEventID
                            dismiss()
                            Task {
                                try? await Task.sleep(nanoseconds: 450_000_000)
                                RecordingController.shared.category = .meeting
                                await RecordingController.shared.start(
                                    title: title, attendees: people.map(\.description).joined(separator: ", "),
                                    calendarEventID: eventID, participants: people, agenda: agenda, preparedID: id)
                            }
                        } label: { Label("Démarrer l'enregistrement maintenant", systemImage: "record.circle.fill") }
                        .disabled(RecordingController.shared.isBusy)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(prepared.isTemplate ? "Modèle d'ordre du jour" : "Préparer la réunion")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { save(); dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 640)
        #endif
        .onAppear {
            agenda = prepared.agenda
            peopleText = prepared.participants.map(\.name).joined(separator: ", ")
            hasDate = prepared.scheduledAt != nil
            date = prepared.scheduledAt ?? Date()
        }
    }

    private var people: [Participant] {
        let known = prepared.participants
        return peopleText.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { name in known.first { $0.name == name } ?? Participant(name: name) }
    }

    private func save() {
        if prepared.isTemplate {
            agenda.series = prepared.title
            agenda.items = agenda.items.map { $0.fresh() }
        }
        prepared.agenda = agenda
        prepared.participants = people
        prepared.scheduledAt = hasDate ? date : nil
        // Une préparation vide n'est pas gardée.
        if prepared.title.trimmingCharacters(in: .whitespaces).isEmpty && agenda.isEmpty {
            context.delete(prepared)
        }
        try? context.save()
        // Rappel 15 min avant et widget « Prochaine réunion » à jour.
        WidgetSync.publishNextMeetings(context: context)
        Task { await CalendarService.shared.scheduleReminders() }
    }
}

// MARK: - Pendant l'enregistrement (#3, #4, #5, #6)

/// Carte de l'ordre du jour sur l'écran d'enregistrement : point en cours, minuteur,
/// « Point suivant », liste des points, suggestion de changement de point.
struct RecordingAgendaCard: View {
    @Bindable var controller = RecordingController.shared
    @State private var expanded = false
    @State private var adding = false
    @State private var newPoint = ""
    @State private var warned: Set<Int> = []

    var body: some View {
        let agenda = controller.agenda
        let index = controller.agendaIndex
        VStack(alignment: .leading, spacing: 10) {
            if let suggestion = controller.agendaSuggestion, agenda.items.indices.contains(suggestion) {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                    Text("On dirait que vous parlez de « \(agenda.items[suggestion].title) »")
                        .font(.caption).lineLimit(2)
                    Spacer()
                    Button("Y passer") { controller.goToAgendaItem(suggestion) }
                        .font(.caption.weight(.bold)).buttonStyle(.plain)
                    Button { controller.dismissAgendaSuggestion() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain).accessibilityLabel("Ignorer")
                }
                .padding(8)
                .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
            }

            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    if agenda.items.indices.contains(index) {
                        Text("Point \(index + 1) sur \(agenda.items.count)").font(.caption.weight(.semibold)).opacity(0.7)
                        Text(agenda.items[index].title).font(.headline).lineLimit(2)
                    } else {
                        Text("Ordre du jour terminé").font(.headline)
                        Text("Tous les points ont été abordés.").font(.caption).opacity(0.7)
                    }
                }
                Spacer()
                if agenda.items.indices.contains(index) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let spent = controller.agendaItemElapsed(at: context.date)
                        let planned = Double(agenda.items[index].minutes * 60)
                        let over = planned > 0 && spent > planned
                        Text(planned > 0 ? "\(TimeFormat.clock(spent)) / \(TimeFormat.clock(planned))" : TimeFormat.clock(spent))
                            .font(.callout.monospacedDigit().weight(.semibold))
                            .foregroundStyle(over ? .orange : .white)
                            .accessibilityLabel(over ? "Temps prévu dépassé" : "Temps passé sur ce point")
                    }
                    Button { controller.nextAgendaItem() } label: {
                        Label(index + 1 < agenda.items.count ? "Suivant" : "Terminer", systemImage: "forward.end.fill")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(.white.opacity(0.2), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.rightArrow, modifiers: [.command])
                    .help("Point suivant (⌘→)")
                }
            }
            if agenda.items.indices.contains(index), !agenda.items[index].prep.isEmpty {
                Label(agenda.items[index].prep, systemImage: "lightbulb")
                    .font(.caption).opacity(0.8).lineLimit(expanded ? nil : 2)
            }

            if expanded {
                ForEach(Array(agenda.items.enumerated()), id: \.element.id) { i, item in
                    Button { controller.goToAgendaItem(i) } label: {
                        HStack {
                            Image(systemName: i == index ? "play.circle.fill" : (item.start != nil ? "checkmark.circle" : "circle"))
                            Text(item.title).lineLimit(1)
                            Spacer()
                            if item.minutes > 0 { Text("\(item.minutes) min").font(.caption).opacity(0.7) }
                        }
                        .font(.callout)
                        .opacity(i == index ? 1 : 0.8)
                    }
                    .buttonStyle(.plain)
                }
                Button { adding = true } label: { Label("Ajouter un point imprévu", systemImage: "plus") }
                    .font(.caption).buttonStyle(.plain)
            }
            Button { withAnimation { expanded.toggle() } } label: {
                Label(expanded ? "Masquer l'ordre du jour" : "Voir tout l'ordre du jour", systemImage: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold)).opacity(0.8)
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(.white)
        .padding(12)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .alert("Point imprévu", isPresented: $adding) {
            TextField("Sujet", text: $newPoint)
            Button("Ajouter") { controller.addAgendaItem(newPoint); newPoint = "" }
            Button("Annuler", role: .cancel) { newPoint = "" }
        }
        .task(id: index) {
            // Alerte discrète (vibration) quand le temps prévu du point est dépassé.
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                let items = controller.agenda.items
                guard items.indices.contains(index), items[index].minutes > 0, !warned.contains(index) else { continue }
                if controller.agendaItemElapsed() > Double(items[index].minutes * 60) {
                    warned.insert(index)
                    Haptics.warning()
                }
            }
        }
    }
}

// MARK: - Dans la note (#6, #7, #8, #9)

/// Ordre du jour d'une note : compte rendu par point, temps prévu / réel, réécoute,
/// points non traités à reporter.
struct NoteAgendaSection: View {
    let meeting: Meeting
    /// Lance l'audio à ce moment (secondes).
    var play: (Double) -> Void
    @Environment(\.modelContext) private var context
    @State private var working = false
    @State private var message: String?

    var body: some View {
        let agenda = meeting.agenda
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Ordre du jour", systemImage: "list.number").font(.headline).foregroundStyle(Theme.accent)
                Spacer()
                if agenda.plannedMinutes > 0, agenda.hasMarkers {
                    let spent = agenda.items.compactMap(\.spent).reduce(0, +)
                    Text("Prévu \(agenda.plannedMinutes) min · réel \(Int((spent / 60).rounded())) min")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            ForEach(Array(agenda.items.enumerated()), id: \.element.id) { i, item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(i + 1).").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
                        Text(item.title).font(.headline)
                        Spacer()
                        if item.coverage != .unknown {
                            Text(item.coverage.label)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(color(item.coverage).opacity(0.15), in: Capsule())
                                .foregroundStyle(color(item.coverage))
                        }
                    }
                    HStack(spacing: 10) {
                        if let spent = item.spent {
                            let over = item.minutes > 0 && spent > Double(item.minutes * 60) * 1.1
                            Label(item.minutes > 0 ? "\(minutes(spent)) / \(item.minutes) min" : "\(minutes(spent)) min",
                                  systemImage: "timer")
                                .foregroundStyle(over ? .orange : .secondary)
                        } else if item.minutes > 0 {
                            Label("\(item.minutes) min prévues", systemImage: "timer").foregroundStyle(.secondary)
                        }
                        if let start = item.start {
                            Button { play(start) } label: { Label("Écouter ce point (\(TimeFormat.clock(start)))", systemImage: "play.circle") }
                                .buttonStyle(.borderless)
                        }
                        if item.carried {
                            Label("Repris", systemImage: "arrow.uturn.forward").foregroundStyle(.orange)
                        }
                    }
                    .font(.caption)
                    if !item.report.isEmpty {
                        Text(LocalizedStringKey(item.report)).font(.callout).textSelection(.enabled)
                    }
                }
                if i < agenda.items.count - 1 { Divider() }
            }

            let followUps = agenda.followUps
            if !followUps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("À reprendre", systemImage: "exclamationmark.circle").font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                    ForEach(followUps) { Text("• \($0.title) (\($0.coverage.label.lowercased()))").font(.callout) }
                    Button {
                        if AgendaStore.carryOver(from: meeting, context) != nil {
                            message = "Les \(followUps.count) point\(followUps.count > 1 ? "s" : "") sont ajoutés à une nouvelle réunion préparée (Bibliothèque › Réunions préparées)."
                        }
                    } label: { Label("Reporter sur une prochaine réunion", systemImage: "arrow.uturn.forward") }
                    .buttonStyle(.bordered)
                }
                .padding(10)
                .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            }

            if agenda.items.allSatisfy({ $0.report.isEmpty }) || working {
                Button { Task { await writeReports() } } label: {
                    Label(working ? "Rédaction…" : "Rédiger le compte rendu point par point", systemImage: "sparkles")
                }
                .buttonStyle(.bordered)
                .disabled(working || meeting.segments.isEmpty || Summarizer.unavailableReason != nil)
                if let reason = Summarizer.unavailableReason {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .card()
        .alert("Ordre du jour", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) { message = nil }
        } message: { Text(message ?? "") }
    }

    private func minutes(_ seconds: Double) -> Int { max(1, Int((seconds / 60).rounded())) }

    private func color(_ coverage: AgendaCoverage) -> Color {
        switch coverage {
        case .covered: return .green
        case .partial: return .orange
        case .missed: return .red
        case .unknown: return .secondary
        }
    }

    private func writeReports() async {
        working = true
        defer { working = false }
        do {
            try await AgendaAI.writeReports(meeting)
            try? context.save()
        } catch {
            message = "Compte rendu impossible : \(error.localizedDescription)"
        }
    }
}
