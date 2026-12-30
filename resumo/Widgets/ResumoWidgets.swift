import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct ResumoWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RecordingLiveActivity()
        RecordControl()
        DictateControl()
        MarkMomentControl()
        StopRecordingControl()
        QuickRecordWidget()
        TasksWidget()
        NextMeetingWidget()
    }
}

// MARK: - Live Activity (écran verrouillé + Dynamic Island)

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivityAttributes.self) { context in
            HStack(spacing: 12) {
                Image(systemName: context.state.isProcessing ? "sparkles" : "waveform")
                    .font(.title2)
                    .foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                    if let point = context.state.point, !context.state.isProcessing {
                        Text("\(context.state.pointLabel ?? "") · \(point)").font(.subheadline).lineLimit(1)
                    }
                    if context.state.isProcessing {
                        Text("Transcription et résumé…").font(.subheadline).foregroundStyle(.secondary)
                    } else if context.state.isPaused {
                        Text("En pause").font(.title3).foregroundStyle(.secondary)
                    } else {
                        Text(context.state.startDate, style: .timer).font(.title3.monospacedDigit())
                    }
                }
                Spacer()
                if context.state.point != nil, context.state.pointLabel != "✓", !context.state.isProcessing {
                    Button(intent: NextAgendaPointIntent()) {
                        Image(systemName: "forward.end.fill")
                            .font(.title3)
                            .padding(10)
                            .background(.white.opacity(0.25), in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Point suivant")
                }
                if !context.state.isProcessing {
                    Button(intent: StopMeetingIntent()) {
                        Image(systemName: "stop.fill")
                            .font(.title3)
                            .padding(10)
                            .background(.red, in: Circle())
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .activityBackgroundTint(Color.black.opacity(0.6))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "waveform").foregroundStyle(.red).font(.title2)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.title).font(.headline).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.isProcessing {
                        Button(intent: StopMeetingIntent()) {
                            Image(systemName: "stop.circle.fill").font(.title).foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.isProcessing {
                        Text("Transcription et résumé…").foregroundStyle(.secondary)
                    } else if let point = context.state.point {
                        HStack {
                            Text("\(context.state.pointLabel ?? "") · \(point)").lineLimit(1)
                            Spacer()
                            if context.state.pointLabel != "✓" {
                                Button(intent: NextAgendaPointIntent()) { Image(systemName: "forward.end.fill") }
                                    .buttonStyle(.plain)
                            }
                        }
                    } else {
                        Text(context.state.startDate, style: .timer).font(.title2.monospacedDigit())
                    }
                }
            } compactLeading: {
                Image(systemName: "waveform").foregroundStyle(.red)
            } compactTrailing: {
                if context.state.isProcessing {
                    Image(systemName: "sparkles")
                } else {
                    Text(context.state.startDate, style: .timer)
                        .monospacedDigit()
                        .frame(maxWidth: 52)
                }
            } minimal: {
                Image(systemName: "waveform").foregroundStyle(.red)
            }
        }
    }
}

// MARK: - Boutons du Centre de contrôle (et de l'écran verrouillé / bouton Action)

struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "resumo.control.record") {
            ControlWidgetButton(action: StartMeetingIntent()) {
                Label("Réunion", systemImage: "waveform.circle.fill")
            }
        }
        .displayName("Enregistrer une réunion")
        .description("Démarre un enregistrement Résumo.")
    }
}

struct DictateControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "resumo.control.dictate") {
            ControlWidgetButton(action: DictateIntent()) {
                Label("Dicter", systemImage: "mic.fill")
            }
        }
        .displayName("Dicter un texte")
        .description("Dictée transcrite sur l'iPhone puis copiée.")
    }
}

struct MarkMomentControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "resumo.control.mark") {
            ControlWidgetButton(action: MarkMomentIntent()) {
                Label("Marquer", systemImage: "flag.fill")
            }
        }
        .displayName("Marquer ce moment")
        .description("Ajoute un repère à l'enregistrement en cours.")
    }
}

struct StopRecordingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "resumo.control.stop") {
            ControlWidgetButton(action: StopMeetingIntent()) {
                Label("Arrêter", systemImage: "stop.circle.fill")
            }
        }
        .displayName("Arrêter l'enregistrement")
        .description("Termine l'enregistrement Résumo en cours.")
    }
}

// MARK: - Widget écran verrouillé / écran d'accueil

struct QuickRecordEntry: TimelineEntry { let date: Date }

struct QuickRecordProvider: TimelineProvider {
    func placeholder(in context: Context) -> QuickRecordEntry { QuickRecordEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (QuickRecordEntry) -> Void) { completion(QuickRecordEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<QuickRecordEntry>) -> Void) {
        completion(Timeline(entries: [QuickRecordEntry(date: .now)], policy: .never))
    }
}

struct QuickRecordWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "resumo.widget.record", provider: QuickRecordProvider()) { _ in
            QuickRecordView()
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "resumo://record"))
        }
        .configurationDisplayName("Enregistrer")
        .description("Un toucher pour enregistrer une réunion.")
        .supportedFamilies([.accessoryCircular, .systemSmall])
    }
}

struct QuickRecordView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "waveform.circle.fill").font(.title)
            }
        default:
            VStack(spacing: 8) {
                Image(systemName: "mic.circle.fill").font(.system(size: 44)).foregroundStyle(.red)
                Text("Enregistrer").font(.headline)
            }
        }
    }
}

// MARK: - Grand widget « Tâches » (cases à cocher)

struct TasksEntry: TimelineEntry {
    let date: Date
    let tasks: [WidgetTask]
}

struct TasksProvider: TimelineProvider {
    func placeholder(in context: Context) -> TasksEntry {
        TasksEntry(date: .now, tasks: [
            WidgetTask(id: "1", noteID: "", task: "Envoyer le devis", owner: "Mélissa", due: "jeudi", dueDate: nil, noteTitle: "Point client"),
            WidgetTask(id: "2", noteID: "", task: "Préparer la démo", owner: "", due: "", dueDate: nil, noteTitle: "Réunion d'équipe"),
        ])
    }
    func getSnapshot(in context: Context, completion: @escaping (TasksEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : TasksEntry(date: .now, tasks: TaskWidgetStore.load()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<TasksEntry>) -> Void) {
        let entry = TasksEntry(date: .now, tasks: TaskWidgetStore.load())
        // Rafraîchi par l'appli à chaque changement ; sinon toutes les heures (retards, « aujourd'hui »).
        completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(3600))))
    }
}

struct TasksWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TaskWidgetStore.kind, provider: TasksProvider()) { entry in
            TasksWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Tâches")
        .description("Tes tâches Résumo, à cocher directement dans le widget.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct TasksWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TasksEntry

    private var limit: Int { family == .systemLarge ? 7 : 3 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Tâches", systemImage: "checklist").font(.headline)
                Spacer()
                if !entry.tasks.isEmpty {
                    Text("\(entry.tasks.count)").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            if entry.tasks.isEmpty {
                Spacer()
                Label("Aucune tâche en attente", systemImage: "checkmark.seal")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ForEach(entry.tasks.prefix(limit)) { task in
                    HStack(alignment: .top, spacing: 8) {
                        Button(intent: CompleteWidgetTaskIntent(taskID: task.id)) {
                            Image(systemName: "circle").font(.title3).foregroundStyle(.green)
                        }
                        .buttonStyle(.plain)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(task.task).font(.subheadline).lineLimit(family == .systemLarge ? 2 : 1)
                            Text(detail(task)).font(.caption2)
                                .foregroundStyle(task.isOverdue ? .red : .secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                }
                Spacer(minLength: 0)
                if entry.tasks.count > limit {
                    Text("+ \(entry.tasks.count - limit) autres").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .widgetURL(URL(string: "resumo://tasks"))
    }

    private func detail(_ task: WidgetTask) -> String {
        var parts: [String] = []
        if !task.owner.isEmpty { parts.append(task.owner) }
        if let date = task.dueDate {
            parts.append(date.formatted(.dateTime.day().month(.abbreviated)))
        } else if !task.due.isEmpty {
            parts.append(task.due)
        }
        parts.append(task.noteTitle)
        return parts.joined(separator: " · ")
    }
}

// MARK: - Widget « Prochaine réunion » (avec son ordre du jour)

struct NextMeetingEntry: TimelineEntry {
    let date: Date
    let meeting: WidgetMeeting?
}

struct NextMeetingProvider: TimelineProvider {
    func placeholder(in context: Context) -> NextMeetingEntry {
        NextMeetingEntry(date: .now, meeting: WidgetMeeting(title: "Point hebdo", start: .now.addingTimeInterval(1800),
                                                            agenda: ["Budget", "Recrutement", "Questions diverses"], preparedID: nil))
    }
    func getSnapshot(in context: Context, completion: @escaping (NextMeetingEntry) -> Void) {
        completion(entry(at: .now, NextMeetingStore.load()) ?? placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<NextMeetingEntry>) -> Void) {
        let meetings = NextMeetingStore.load()
        // Une entrée maintenant, puis une à la fin de chaque réunion (30 min après son début).
        var dates = [Date.now] + meetings.map { $0.start.addingTimeInterval(30 * 60) }.filter { $0 > .now }
        dates = Array(Set(dates)).sorted().prefix(8).map { $0 }
        let entries = dates.compactMap { entry(at: $0, meetings) } + (dates.isEmpty ? [NextMeetingEntry(date: .now, meeting: nil)] : [])
        completion(Timeline(entries: entries.isEmpty ? [NextMeetingEntry(date: .now, meeting: nil)] : entries, policy: .atEnd))
    }
    private func entry(at date: Date, _ meetings: [WidgetMeeting]) -> NextMeetingEntry? {
        NextMeetingEntry(date: date, meeting: meetings.sorted { $0.start < $1.start }.first { $0.start.addingTimeInterval(30 * 60) > date })
    }
}

struct NextMeetingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: NextMeetingStore.kind, provider: NextMeetingProvider()) { entry in
            NextMeetingView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(entry.meeting?.recordURL ?? URL(string: "resumo://record"))
        }
        .configurationDisplayName("Prochaine réunion")
        .description("La prochaine réunion et son ordre du jour. Un toucher lance l'enregistrement.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct NextMeetingView: View {
    let entry: NextMeetingEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let meeting = entry.meeting {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "mic.circle.fill").foregroundStyle(.red)
                    Text(meeting.start, style: .time).font(.caption.weight(.semibold))
                    if family != .accessoryRectangular, meeting.start > entry.date {
                        Text(meeting.start, style: .relative).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Text(meeting.title).font(family == .accessoryRectangular ? .headline : .subheadline.weight(.bold)).lineLimit(2)
                let count = family == .systemMedium ? 4 : (family == .systemSmall ? 2 : 1)
                ForEach(Array(meeting.agenda.prefix(count).enumerated()), id: \.offset) { i, point in
                    Text("\(i + 1). \(point)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                if meeting.agenda.isEmpty, family != .accessoryRectangular {
                    Text("Pas d'ordre du jour").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "calendar").font(.title3)
                Text("Aucune réunion prévue").font(.caption.weight(.semibold))
                Text("Touche pour enregistrer").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
