import SwiftData
import SwiftUI

/// Carte « Aujourd'hui » en tête de la bibliothèque : prochaine réunion, tâches du jour
/// et enregistrement qui attend encore son résumé. En dessous : « Ta semaine » et « Combiner ».
struct TodayCard: View {
    @Environment(\.modelContext) private var context
    let notes: [Meeting]
    var recorder = RecordingController.shared
    var router = AppRouter.shared
    @State private var summarizing: UUID?
    @State private var briefFor: EKEventInfo?
    @State private var preparing: PreparedMeeting?
    @State private var preparingInvitation = ""
    @State private var scheduleTick = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Aujourd'hui") {
                HStack(spacing: 10) {
                    Text(Date(), format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.subheadline).foregroundStyle(.secondary)
                    BriefingButton()
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                nextMeeting
                todayTasks
                waitingSummary
                if isEmpty {
                    Label("Rien de prévu pour l'instant. Bonne journée !", systemImage: "sun.max")
                        .foregroundStyle(.secondary)
                }
            }
            .card(padding: 14)
            tools
        }
        .sheet(item: $preparing) { prepared in
            PrepareMeetingView(prepared: prepared, invitationText: preparingInvitation)
        }
        .sheet(item: $briefFor) { event in
            SheetContainer(close: "OK", content: BriefView(title: event.title,
                people: event.attendees.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }))
        }
    }

    // MARK: - Contenu

    private var event: EKEventInfo? {
        guard let e = CalendarService.shared.currentEvent() ?? CalendarService.shared.upcomingEvents(hours: 24).first else { return nil }
        return EKEventInfo(title: e.title ?? "Réunion", start: e.startDate,
                           attendees: CalendarService.attendees(of: e), id: e.eventIdentifier ?? "", end: e.endDate)
    }

    private var dueToday: [(note: Meeting, item: ActionItem)] {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        var list: [(Meeting, ActionItem)] = []
        for note in notes.prefix(200) {
            for item in note.actionItems where !item.done {
                if let due = item.dueDate, due < end { list.append((note, item)) }
            }
        }
        return list.sorted { ($0.1.dueDate ?? .distantPast) < ($1.1.dueDate ?? .distantPast) }
    }

    private var waiting: Meeting? {
        notes.prefix(30).first {
            $0.summary.isEmpty && !$0.transcriptText.isEmpty && !MeetingProcessor.isActive($0)
        }
    }

    private var isEmpty: Bool { event == nil && dueToday.isEmpty && waiting == nil }

    @ViewBuilder private var nextMeeting: some View {
        if let event {
            HStack(spacing: 12) {
                IconBadge(symbol: "calendar", color: .blue, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prochaine réunion").font(.caption).foregroundStyle(.secondary)
                    Text(event.title).font(.headline).lineLimit(1)
                    Text(event.start, format: .dateTime.hour().minute()).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if event.start > Date() {
                    let scheduled = ScheduledRecordings.isScheduled(eventID: event.id, start: event.start)
                    Button {
                        if !scheduled { ScheduledRecordings.schedule(event); scheduleTick.toggle() }
                    } label: {
                        Label(scheduled ? "Programmé" : "Programmer", systemImage: scheduled ? "checkmark.circle.fill" : "timer")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(scheduled)
                    .help("Enregistrer automatiquement cette réunion à l'heure prévue")
                    .id(scheduleTick)
                }
                Button { prepare(event) } label: {
                    Label(AgendaStore.prepared(forEvent: event.id, context) == nil ? "Préparer" : "Ordre du jour", systemImage: "list.number")
                }
                    .buttonStyle(SoftButtonStyle())
                    .help("Déposer l'ordre du jour et préparer la réunion")
                Button { briefFor = event } label: { Label("Brief", systemImage: "doc.text.magnifyingglass") }
                    .buttonStyle(SoftButtonStyle())
                    .help("Ce qui s'est dit la dernière fois et ce qui reste à faire")
                Button {
                    Task {
                        recorder.category = .meeting
                        await recorder.start(title: event.title, attendees: event.attendees, calendarEventID: event.id)
                    }
                } label: { Label("Enregistrer", systemImage: "record.circle") }
                    .buttonStyle(SoftButtonStyle())
                    .disabled(recorder.isBusy)
            }
        }
    }

    @ViewBuilder private var todayTasks: some View {
        let tasks = dueToday
        if !tasks.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tâches du jour").font(.caption).foregroundStyle(.secondary)
                ForEach(tasks.prefix(5), id: \.item.id) { entry in
                    Button { complete(entry.item, in: entry.note) } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "circle").foregroundStyle(.green)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.item.task).foregroundStyle(.primary).multilineTextAlignment(.leading)
                                Text(detail(entry.item, entry.note)).font(.caption)
                                    .foregroundStyle((entry.item.dueDate ?? .distantFuture) < Calendar.current.startOfDay(for: Date()) ? .red : .secondary)
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if tasks.count > 5 {
                    Text("+ \(tasks.count - 5) autres dans l'onglet Tâches").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var waitingSummary: some View {
        if let note = waiting {
            HStack(spacing: 12) {
                IconBadge(symbol: "sparkles", color: .orange, size: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Attend son résumé").font(.caption).foregroundStyle(.secondary)
                    Text(note.title.isEmpty ? "Sans titre" : note.title).font(.headline).lineLimit(1)
                }
                Spacer()
                if summarizing == note.id {
                    ProgressView().controlSize(.small)
                } else {
                    Button { Task { await summarize(note) } } label: { Label("Résumer", systemImage: "sparkles") }
                        .buttonStyle(SoftButtonStyle())
                        .disabled(summarizing != nil || Summarizer.unavailableReason != nil)
                }
            }
        }
    }

    private var tools: some View {
        let weekday = Calendar.current.component(.weekday, from: Date())   // 6 = vendredi
        let weekReady = weekday == 6 || weekday == 7 || weekday == 1
        return HStack(spacing: 10) {
            Button { router.showWeekReview = true } label: {
                Label(weekReady ? "Ta semaine est prête" : "Ta semaine", systemImage: "calendar.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
            Button { router.showCombine = true } label: {
                Label("Combiner des notes", systemImage: "square.stack.3d.up.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(SoftButtonStyle())
        }
    }

    // MARK: - Actions

    private func detail(_ item: ActionItem, _ note: Meeting) -> String {
        var parts: [String] = []
        if !item.owner.isEmpty { parts.append(item.owner) }
        if let due = item.dueDate { parts.append(due.formatted(date: .abbreviated, time: .omitted)) }
        parts.append(note.title)
        return parts.joined(separator: " · ")
    }

    private func complete(_ item: ActionItem, in note: Meeting) {
        note.actionItems = note.actionItems.map { i in
            var copy = i
            if copy.id == item.id { copy.done = true }
            return copy
        }
        RemindersService.shared.setCompleted(item.reminderID, done: true)
        try? context.save()
    }

    private func summarize(_ note: Meeting) async {
        summarizing = note.id
        defer { summarizing = nil }
        do {
            try await MeetingProcessor.summarize(note)
            note.errorMessage = ""
            try? context.save()
        } catch {
            note.errorMessage = error.localizedDescription
        }
    }
}

extension TodayCard {
    /// Ouvre (ou crée) la préparation liée à cette réunion du calendrier.
    func prepare(_ event: EKEventInfo) {
        preparingInvitation = CalendarService.shared.notes(forEventID: event.id)
        if let existing = AgendaStore.prepared(forEvent: event.id, context) {
            preparing = existing
            return
        }
        let new = PreparedMeeting(title: event.title)
        new.calendarEventID = event.id
        new.scheduledAt = event.start
        new.participants = event.attendees.split(separator: ",")
            .map { Participant(name: $0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.name.isEmpty }
        context.insert(new)
        preparing = new
    }
}

/// Réunion du calendrier (copie légère, pour ne pas garder d'EKEvent dans la vue).
struct EKEventInfo: Identifiable {
    let title: String
    let start: Date
    let attendees: String
    let id: String
    var end: Date = Date()
    var eventID: String { id }
}
