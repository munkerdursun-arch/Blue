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
        QuickRecordWidget()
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
