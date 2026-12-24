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
                    if context.state.isProcessing {
                        Text("Transcription et résumé…").font(.subheadline).foregroundStyle(.secondary)
                    } else if context.state.isPaused {
                        Text("En pause").font(.title3).foregroundStyle(.secondary)
                    } else {
                        Text(context.state.startDate, style: .timer).font(.title3.monospacedDigit())
                    }
                }
                Spacer()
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
